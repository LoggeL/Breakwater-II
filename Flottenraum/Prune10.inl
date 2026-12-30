// Conservative draw subdivision for the opaque Metal passes only.
// Runs refer to the unmodified index buffer, in its original face order.
// Disabled paths keep the existing one-draw pipelines and shader signatures.
struct PruneBlock10 {
    float3 mid,half;
    uint32_t first,count;
    int32_t body;
    int32_t skin;
    float expansion,start;
};
std::vector<PruneBlock10> drawBlocks10;
bool pruneEnabled10=false;

static NSString* rangeFragments10(){
    return @R"MSL(
fragment uint coverRange10(uint face [[primitive_id]],constant uint& first [[buffer(0)]]){
    return first+face+1u;
}
fragment uint deckVisibleRange10(DeckProjection10 o [[stage_in]],uint face [[primitive_id]],
                                  constant uint& first [[buffer(0)]]){
    if(o.height<0.f)discard_fragment();
    return first+face+1u;
}
)MSL";
}

void preparePrune10(){
    if(!pruneEnabled10)return;
    const auto* ids=(const uint32_t*)root.contents;
    const auto* faces=(const uint4*)tri.contents;
    const auto* v=(const Vertex10*)verts.contents;
    const auto* delta=bend?(const float4*)bend.contents:nullptr;
    // The deformation kernel mixes adjacent displacement keys. Bound all
    // actuator slots and all times, including rest, even on reverse seeks.
    auto reach=[](const Crush& fx){
        if(!fx.enabled)return float2{0.f,0.f};
        const auto* d=(const __fp16*)fx.deltas.contents;
        float a=0.f;
        size_t first=size_t(fx.cols)*3;
        for(size_t j=0;j<first;++j)a=std::max(a,std::abs(float(d[j])));
        float rest=a;
        for(size_t j=first;j<first*fx.steps;++j)a=std::max(a,std::abs(float(d[j])));
        return float2{rest+.01f,a+.01f};
    };
    float2 slackA=reach(shell),slackB=reach(bracket);
    const uint32_t nv=unsigned(cfg.nv);
    uint32_t stop=uint32_t(cfg.nt+tailTriangles)-xpbd.nt;
    auto owner=[&](uint32_t j)->int32_t{
        const auto f=faces[j];
        // Static XPBD replacements zero out the old triangles in both
        // buffers. Keep the separately restored gouge range conservative.
        if(f.x==f.y&&f.x==f.z&&(j<glancing.first||j>=glancing.first+glancing.full.size()))return -2;
        const auto id=ids[f.x];
        return (id==ids[f.y]&&id==ids[f.z])?int32_t(id):-1;
    };
    for(uint32_t first=0;first<stop;){
        int32_t id=owner(first);
        float3 lo=v[faces[first].x].p_nx.xyz,hi=lo;
        uint32_t minID=~0u,maxID=0;
        uint32_t j=first;
        for(;j<std::min(first+1536u,stop);++j){
            const auto t=faces[j];
            if(owner(j)!=id)break;
            minID=std::min(minID,std::min(t.x,std::min(t.y,t.z)));
            maxID=std::max(maxID,std::max(t.x,std::max(t.y,t.z)));
            for(uint32_t h:{t.x,t.y,t.z}){
                float3 p=v[h].p_nx.xyz;
                lo=simd_min(lo,p);hi=simd_max(hi,p);
                // distortion10 interpolates between the rest and bent shape.
                if(delta&&h>=nv){
                    float3 q=p+delta[h-nv].xyz;
                    lo=simd_min(lo,q);hi=simd_max(hi,q);
                }
            }
        }
        auto touches=[&](uint32_t start,uint32_t n){
            return n && maxID>=start && minID<start+n;
        };
        // All layers stay on their first key until the first contact.
        // On backwards seeks the deformation kernel also returns to key 0.
        float2 slack{};
        float start=1.e9f;
        if(touches(shell.layout.y,shell.layout.x)){slack=slackA;start=shell.first;}
        if(touches(bracket.layout.y,bracket.layout.x)){
            slack=simd_max(slack,slackB);start=std::min(start,bracket.first);
        }
        if(touches(plinth.first,uint32_t(plinth.base.size())))id=-1;
        if(id!=-2)drawBlocks10.push_back({(lo+hi)*.5f,(hi-lo)*.5f+slack.x,first,j-first,id,-1,
                                          slack.y-slack.x,start});
        first=j;
    }
    // Some cage weights are negative. Bound their absolute sum and their
    // error from a unit sum, not just the unweighted node box.
    for(size_t k=0;k<skins.size();++k){
        const auto& d=xpbd.domains[k];
        const float* w=(const float*)skins[k].weights.contents;
        float l1=0.f,err=0.f;
        for(uint32_t i=0;i<d.h[4];++i){
            float s=0.f,r=0.f;
            for(int j=0;j<8;++j){float a=*w++;s+=a;r+=std::abs(a);}
            l1=std::max(l1,r);err=std::max(err,std::abs(s-1.f));
        }
        drawBlocks10.push_back({float3{l1,err,0},float3{},d.face,d.nt(),int(d.body()),int(k),0.f,0.f});
    }
}
struct RasterFrustum10 {
    float3 eye,n[6],absN[6];
    float d[6]{};
    int count=0;
    void plane(float3 a,float b=0){
        n[count]=a;absN[count]=simd_abs(a);d[count]=b;++count;
    }
    RasterFrustum10(const Uniform10 &u,bool light){
        const auto& cam=light?u.shadow:u.camera;
        eye=cam.eye_near.xyz;
        float3 x=cam.r_focal.xyz,y=cam.u_x.xyz,z=cam.d_y.xyz;
        const float f=cam.r_focal.w;
        if(light){
            float half=static_cast<float>(u.dim.z)*.5f/f;
            plane(z);plane(-z,48000.f);plane(x,half);plane(-x,half);plane(y,half);plane(-y,half);
        }else{
            // The perspective depth is reversed and has no finite far plane.
            // Retain a pixel of border and allow near-plane intersections.
            plane(z);
            plane(x+z*((cam.u_x.w+1.f)/f));
            plane(-x+z*((float(u.dim.x)-cam.u_x.w+1.f)/f));
            plane(-y+z*((cam.d_y.w+1.f)/f));
            plane(y+z*((float(u.dim.y)-cam.d_y.w+1.f)/f));
        }
    }
    bool sees(const Pose10& a,float3 mid,float3 half)const{
        float3 c={simd_dot(a.a.xyz,mid)+a.a.w,simd_dot(a.b.xyz,mid)+a.b.w,simd_dot(a.c.xyz,mid)+a.c.w};
        float3 high=simd_abs(mid)+half;
        float3 r={simd_dot(simd_abs(a.a.xyz),high),simd_dot(simd_abs(a.b.xyz),high),simd_dot(simd_abs(a.c.xyz),high)};
        float3 q=c-eye;
        // Outward tolerance covers half-to-float interpolation and the
        // difference between CPU and GPU instruction contraction.
        float3 pad=.5f+1.e-5f*(simd_abs(float3{a.a.w,a.b.w,a.c.w})+simd_abs(eye)+r);
        for(int i=0;i<count;++i){
            // Evaluate the support of the oriented block, including any
            // scale or shear in the shutter-interpolated transform.
            float3 local=a.a.xyz*n[i].x+a.b.xyz*n[i].y+a.c.xyz*n[i].z;
            float radius=simd_dot(half,simd_abs(local))+simd_dot(pad,absN[i]);
            if(simd_dot(q,n[i])+d[i]+radius<0.f)return false;
        }
        return true;
    }
};
bool rasterBlock10(const RasterFrustum10& view,const PruneBlock10& b,const Pose10* at,uint32_t frame)const{
    if(b.body<0)return true;
    const auto& a=at[b.body];
    // Hidden shards are collapsed to a single point by the original pose.
    if(a.a.x==0.f&&a.a.y==0.f&&a.a.z==0.f&&a.b.x==0.f&&a.b.y==0.f&&a.b.z==0.f&&
       a.c.x==0.f&&a.c.y==0.f&&a.c.z==0.f)return false;
    if(b.skin<0)return view.sees(a,b.mid,b.half+(float(frame)>b.start?b.expansion:0.f));
    const auto& d=xpbd.domains[b.skin];
    if(frame<d.h[9]||frame>=d.h[10])return false; // xpbd.mask has zeroed these indices
    if(d.previous<0.f)return true;
    const float* table=(const float*)skins[b.skin].box.contents;
    const uint32_t key=uint32_t(d.previous);
    if(key>=d.h[6])return true;
    const float *p=table+6u*key;
    float3 lo={p[0],p[1],p[2]},hi=lo;
    auto grow=[&](const float* row){
        float3 a0={row[0],row[1],row[2]};
        float3 a1=a0+float3{row[3],row[4],row[5]}*65535.f;
        lo=simd_min(lo,simd_min(a0,a1));hi=simd_max(hi,simd_max(a0,a1));
    };
    grow(p);
    if(key+1<d.h[6])grow(p+6);
    float3 mid=(lo+hi)*.5f;
    float3 half=(hi-lo)*(.5f*b.mid.x)+simd_abs(mid)*(b.mid.y+1.e-5f*b.mid.x);
    return view.sees(a,mid,half);
}
void visibleDraw10(id<MTLRenderCommandEncoder> e,const Uniform10& u,int sample,bool light){
    if(!pruneEnabled10){
        [e drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:(cfg.nt+tailTriangles)*3 indexType:MTLIndexTypeUInt32 indexBuffer:index indexBufferOffset:0];
        return;
    }
    const auto* at=(const Pose10*)pose.contents+sample*bodies();
    RasterFrustum10 frustum(u,light);
    uint32_t first=0,stop=0;
    auto submit=[&](){
        if(first==stop)return;
        if(!light)[e setFragmentBytes:&first length:sizeof(first) atIndex:0];
        [e drawIndexedPrimitives:MTLPrimitiveTypeTriangle indexCount:NSUInteger(stop-first)*3
          indexType:MTLIndexTypeUInt32 indexBuffer:index indexBufferOffset:NSUInteger(first)*12];
    };
    for(const auto& b:drawBlocks10){
        if(!rasterBlock10(frustum,b,at,u.plan.x-1))continue;
        // Keeping a small invisible gap costs less than another draw call.
        if(first==stop||b.first-stop>1024u){submit();first=b.first;}
        stop=b.first+b.count;
    }
    submit();
}
