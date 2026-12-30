id<MTLTexture> mist;
id<MTLRenderPipelineState> scatter;
id<MTLComputePipelineState> combine;
id<MTLBuffer> entries,ridges,memory;
std::vector<float> wetTimes;
bool sternWash=false;
void atmosphere(){
    if(!fleet || waveTime.empty())return;
    auto td=opt.home/"tidetest";
    auto file=td/"secondary10.f32";
    if(parts.size()==5688 && fs::is_regular_file(file)){
        auto extra=bytes(file);
        ensure(extra.length%48==0&&extra.length<=48*100000,"Invalid secondary surface table");
        entries=buffer(10309*48+extra.length);
        auto slots=static_cast<float*>(entries.contents);
        std::memcpy(slots,bytes(td/"entry10.f32",10309*48).bytes,10309*48);
        slots+=10309*12;
        std::memcpy(slots,extra.bytes,extra.length);
        for(size_t i=0;i<extra.length/48;i++){
            float t=slots[i*12];
            ensure(std::isfinite(t)&&(i==0||t>=wetTimes.back()),"Unsorted secondary surface table");
            wetTimes.push_back(t);
        }
    }else entries=fileBuffer(td/"entry10.f32",10309*48);
    auto wash=td/"stern10.f32";
    sternWash=fs::is_regular_file(wash);
    if(sternWash){
        const size_t head=224u*128u*32u,extra=288u*64u*32u;
        ridges=buffer(head+extra);
        std::memcpy(ridges.contents,bytes(td/"runup10.f32",head).bytes,head);
        std::memcpy((char*)ridges.contents+head,bytes(wash,extra).bytes,extra);
    }else ridges=fileBuffer(td/"runup10.f32",224*128*32);
    memory=buffer(cfg.nf*5*sizeof(Pose10));
    auto history=(Pose10*)memory.contents;
    sampleHistory10(opt.home/"meshtest/tracks",poses.data(),history,cfg.nf,cfg.nb);
    MTLRenderPipelineDescriptor *rp=[MTLRenderPipelineDescriptor new];
    rp.vertexFunction=[lib newFunctionWithName:@"veil10"];rp.fragmentFunction=[lib newFunctionWithName:@"spray10"];
    auto att=rp.colorAttachments[0];att.pixelFormat=MTLPixelFormatRGBA16Float;
    att.blendingEnabled=YES;att.sourceRGBBlendFactor=MTLBlendFactorOne;att.destinationRGBBlendFactor=MTLBlendFactorOne;
    att.sourceAlphaBlendFactor=MTLBlendFactorOne;att.destinationAlphaBlendFactor=MTLBlendFactorOne;
    scatter=programs->pass(@"droplets",rp);
    combine=programs->kernel(@"fog10");
    mist=plane(W(),H(),MTLPixelFormatRGBA16Float,MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead);
}
void spray(id<MTLCommandBuffer> cb,const Uniform10 &u){
    if(!fleet||waveTime.empty())return;
    bool underwater=u.camera.eye_near.z<-.2f;
    if(!underwater&&u.stamp.z>49.5f)return;
    auto first=std::lower_bound(wetTimes.begin(),wetTimes.end(),u.stamp.z-4.8f);
    auto last=std::upper_bound(first,wetTimes.end(),u.stamp.z);
    if(u.stamp.z<-.6f&&(underwater||first==last))return;
    auto p=[MTLRenderPassDescriptor renderPassDescriptor];
    p.colorAttachments[0].texture=mist;p.colorAttachments[0].loadAction=MTLLoadActionClear;
    p.colorAttachments[0].storeAction=MTLStoreActionStore;p.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0);
    auto e=[cb renderCommandEncoderWithDescriptor:p];
    auto sprayUniform=u;
    sprayUniform.plan.w=sternWash?2u:1u;
    [e setRenderPipelineState:scatter];[e setVertexBytes:&sprayUniform length:sizeof(u) atIndex:0];
    [e setVertexBuffer:entries offset:0 atIndex:1];[e setVertexBuffer:ridges offset:0 atIndex:2];[e setVertexBuffer:memory offset:0 atIndex:3];
    [e setFragmentBytes:&u length:sizeof(u) atIndex:0];[e setFragmentTexture:hdr atIndex:0];[e setVertexTexture:wave atIndex:0];
    if(u.stamp.z>=-.6f)
        [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4 instanceCount:(underwater?5600:41236+127*92)];
    if(!underwater&&first!=last)
        [e drawPrimitives:MTLPrimitiveTypeTriangleStrip vertexStart:0 vertexCount:4
             instanceCount:16*(last-first) baseInstance:52920+16*(first-wetTimes.begin())];
    [e endEncoding];
    auto g=[cb computeCommandEncoder];[g setTexture:hdr atIndex:0];[g setTexture:mist atIndex:1];run(g,combine,W(),H());
}
