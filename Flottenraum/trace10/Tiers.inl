// Hardware instances. The same layout is used on the Windows renderer.
struct Tier10 {
    MTLPrimitiveAccelerationStructureDescriptor *desc=nil;
    id<MTLAccelerationStructure> tree=nil;
    raygroup10::Epoch shape;
    bool ready=false;
};
raygroup10::Plan rayLayout;
std::vector<Tier10> sections10;
id<MTLBuffer> instanceTable10,sourceStart10,residualIndices10;
MTLInstanceAccelerationStructureDescriptor *topDesc10;
bool tierChange10=false;
size_t tierGroup10=0,groupRebuild10=0,groupRefit10=0;
void deriveTiers10(){
    const unsigned total=unsigned(cfg.nt+tailTriangles);
    auto src=(const uint32_t*)index.contents;
    auto iv=(uint32_t*)traceIndices.contents;
    auto faces=(uint32_t*)traceSources.contents;
    auto owners=(const uint32_t*)root.contents;
    rayLayout.layout(total,cfg.nt,uint32_t(verts.length/sizeof(Vertex10)),cfg.nb,owners,
        {shell.layout.y,shell.layout.x},{bracket.layout.y,bracket.layout.x},
        {plinth.first,uint32_t(plinth.base.size())},{glancing.first,uint32_t(glancing.full.size())},parts,retire,xpbd,
        [&](unsigned i){return raygroup10::Face{src[3*i],src[3*i+1],src[3*i+2],i};},
        [&](unsigned out,raygroup10::Face f){faces[out]=f.source;std::memcpy(iv+3*out,&f,12);});
    const auto &layout=rayLayout.sections;
    const unsigned left=layout[0].count;
    sections10.resize(layout.size());
    sourceStart10=buffer(4*layout.size());
    for(size_t j=0;j<layout.size();j++)((uint32_t*)sourceStart10.contents)[j]=layout[j].first;
    auto& vertices=rayLayout.vertices;
    traceWorld=[d newBufferWithLength:12*vertices.size() options:MTLResourceStorageModePrivate];
    ensure(traceWorld!=nil,"Cannot allocate world positions");
    residualIndices10=buffer(4*vertices.size(),vertices.data());
    vertices.clear();vertices.shrink_to_fit();
    size_t scratchBytes=0,treeBytes=0;
    NSMutableArray<id<MTLAccelerationStructure>> *bottom=[NSMutableArray array];
    auto size=[&](MTLAccelerationStructureDescriptor *desc){
        auto mem=[d accelerationStructureSizesWithDescriptor:desc];
        treeBytes+=mem.accelerationStructureSize;
        scratchBytes=std::max(scratchBytes,size_t(std::max(mem.buildScratchBufferSize,mem.refitScratchBufferSize)));
        auto tree=[d newAccelerationStructureWithSize:mem.accelerationStructureSize];
        ensure(tree!=nil,"Cannot allocate ray data for an actor");
        return tree;
    };
    for(size_t j=0;j<sections10.size();j++){
        Tier10 &t=sections10[j];
        const auto& g=layout[j];
        auto shape=[MTLAccelerationStructureTriangleGeometryDescriptor descriptor];
        shape.vertexBuffer=j?verts:traceWorld;
        shape.vertexStride=j?sizeof(Vertex10):12;
        shape.indexType=MTLIndexTypeUInt32;shape.indexBuffer=traceIndices;
        shape.indexBufferOffset=12*g.first;
        shape.triangleCount=g.count;shape.opaque=YES;
        t.desc=[MTLPrimitiveAccelerationStructureDescriptor descriptor];
        t.desc.usage=MTLAccelerationStructureUsagePreferFastBuild | MTLAccelerationStructureUsageRefit;
        t.desc.geometryDescriptors=@[shape];
        t.tree=size(t.desc);
        [bottom addObject:t.tree];
    }
    topDesc10=[MTLInstanceAccelerationStructureDescriptor descriptor];
    topDesc10.usage=MTLAccelerationStructureUsagePreferFastBuild;
    tierGroup10=((sizeof(MTLAccelerationStructureInstanceDescriptor)*sections10.size()+255)/256)*256;
    instanceTable10=buffer(tierGroup10*opt.samples);
    topDesc10.instanceCount=sections10.size();
    topDesc10.instanceDescriptorBuffer=instanceTable10;
    topDesc10.instancedAccelerationStructures=bottom;
    traceTree=size(topDesc10);
    buildTraceScratch=[d newBufferWithLength:scratchBytes options:MTLResourceStorageModePrivate];
    ensure(buildTraceScratch!=nil,"Unable to allocate shared ray scratch");
    std::cout<<"RAY_TRACING Metal instances "<<sections10.size()<<" local "<<(total-left)<<" residual "<<left
             <<" tree_MiB "<<treeBytes/1048576.<<" scratch_MiB "<<scratchBytes/1048576.<<"\n";
}
void gatherTiers10(){
    auto src=(const uint32_t*)index.contents;
    auto iv=(uint32_t*)traceIndices.contents;
    auto faces=(uint32_t*)traceSources.contents;
    uint32_t n=0,bin=uint32_t(rayLayout.lastChunk);
    const auto& loose=rayLayout.loose;
    for(size_t i=0;i<loose.size();i++){
        const auto life=rayLayout.periods[i];
        if(bin<life.begin||bin>life.end)continue;
        const auto& f=loose[i];
        const unsigned *p=src+f.source*3;
        if(p[0]==p[1]||p[1]==p[2]||p[2]==p[0])continue;
        faces[n]=f.source;std::memcpy(iv+3*n,&f,12);
        ++n;
    }
    const auto capacity=rayLayout.sections[0].count;
    ensure(n&&n<=capacity,"No active residual ray geometry");
    auto &spill=sections10[0];
    auto shape=(MTLAccelerationStructureTriangleGeometryDescriptor*)spill.desc.geometryDescriptors.firstObject;
    shape.triangleCount=n;
    spill.desc.geometryDescriptors=@[shape];
    tierChange10=true;tracePrims=n;
    if(std::getenv("BW10_EVENTS"))std::cerr<<"ACTIVE_RESIDUAL "<<n<<"/"<<capacity<<"\n";
}
void encodeTiers10(id<MTLCommandBuffer> cb,Uniform10 u,int k){
    auto matrix=(MTLAccelerationStructureInstanceDescriptor*)((uint8_t*)instanceTable10.contents+tierGroup10*k);
    auto at=((const Pose10*)pose.contents)+k*bodies();
    const Pose10 identity={float4{1,0,0,0},float4{0,1,0,0},float4{0,0,1,0}};
    id<MTLAccelerationStructureCommandEncoder> build=[cb accelerationStructureCommandEncoder];
    bool reuse=!tierChange10&&(k>0||(reuseCount<5&&int(u.plan.x)==traceTick+1));
    for(size_t j=0;j<sections10.size();j++){
        auto &t=sections10[j];
        const auto& g=rayLayout.sections[j];
        Pose10 v=j?at[g.body]:identity;
        // The animation represents a hidden actor by a zero basis. The
        // acceleration structure requires an invertible transform even if masked.
        const bool active=std::abs(simd_dot(v.a.xyz,simd_cross(v.b.xyz,v.c.xyz)))>1.e-10f;
        bool visible=active;
        if(g.skin>=0){
            const auto &skin=xpbd.domains[size_t(g.skin)];
            visible&=u.plan.x-1>=skin.h[9]&&u.plan.x-1<skin.h[10];
        }
        if(!visible)v=identity;
        float rows[12]={v.a.x,v.b.x,v.c.x,v.a.y,v.b.y,v.c.y,v.a.z,v.b.z,v.c.z,v.a.w,v.b.w,v.c.w};
        auto &m=matrix[j];m={};
        static_assert(sizeof(rows)==sizeof(m.transformationMatrix),"Unexpected instance layout");
        std::memcpy(&m.transformationMatrix,rows,sizeof(rows));
        m.mask=visible?255u:0u;
        m.accelerationStructureIndex=unsigned(j);
        m.options=MTLAccelerationStructureInstanceOptionOpaque|MTLAccelerationStructureInstanceOptionDisableTriangleCulling;
        if(j){
            const bool dirty=t.shape.changed(g,shell.cached,bracket.cached,plinth.key,xpbd.domains);
            if(t.ready&&!dirty)continue;
        }
        if(t.ready&&(j||reuse)){
            [build refitAccelerationStructure:t.tree descriptor:t.desc destination:nil scratchBuffer:buildTraceScratch scratchBufferOffset:0];
            if(j)groupRefit10++;else traceRefits++;
        }else{
            [build buildAccelerationStructure:t.tree descriptor:t.desc scratchBuffer:buildTraceScratch scratchBufferOffset:0];
            if(j)groupRebuild10++;
            else{traceBuilds++;reuseCount=0;}
        }
        t.ready=true;

    }
    [build endEncoding];
    auto top=[cb accelerationStructureCommandEncoder];
    topDesc10.instanceDescriptorBufferOffset=tierGroup10*k;
    [top buildAccelerationStructure:traceTree descriptor:topDesc10 scratchBuffer:buildTraceScratch scratchBufferOffset:0];
    [top endEncoding];
    tierChange10=false;
}

