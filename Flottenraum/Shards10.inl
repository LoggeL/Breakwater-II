debris10::Track sparks;
id<MTLBuffer> emptySparks;
id<MTLBuffer> flying10(const Uniform10 &u,int k,bool mirrored){
    const int f=int(u.plan.x)-1;
    if(!fleet||!sparks.active(f)||u.camera.eye_near.z<-.1f)return emptySparks;
    const auto &cc=cams[opt.camera];
    auto p=[](float4 q){return debris10::V{q.x,q.y,q.z};};
    const auto &m=u.camera;
    debris10::Camera c{};
    c.eye=p(m.eye_near);c.right=p(m.r_focal);c.up=p(m.u_x);c.gaze=p(m.d_y);
    c.f=m.r_focal.w;c.x=m.u_x.w;c.y=m.d_y.w;
    c.reflected=mirrored;
    if(mirrored){
        const auto& a=*((Pose10*)pose.contents+k*bodies());
        c.deckN={a.a.z,a.b.z,a.c.z};
        c.clipCentre=debris10::dot3(c.deckN,debris10::V{a.a.w,a.b.w,a.c.w})-22.978f;
    }
    const int lo=f>0&&cc[f].v[15]>=0?f-1:f;
    const int hi=f+1<N()&&cc[f+1].v[15]>=0?f+1:f;
    c.derivatives(cc[lo].v,cc[hi].v,1.f/float(std::max(1,hi-lo)),c.f/cc[f].v[12]);
    float tick=(clocks[hi].x-clocks[lo].x)/float(std::max(1,hi-lo));
    sparks.raster(c,u.dim.x,u.dim.y,f,u.stamp.z-clocks[f].x,tick,fabsf(cc[f].v[15])*opt.shutter,opt.samples);
    if(sparks.packed.size()<=1)return emptySparks;
    return buffer(sparks.packed.size()*4,sparks.packed.data());
}
