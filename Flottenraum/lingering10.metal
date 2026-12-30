#ifndef BREAKWATER10_TRAILING
#define BREAKWATER10_TRAILING
// Reuse the preintegrated gas and small eddy table. Every reconstruction
// is a pure function of the pose history, camera and story clock.
namespace bwTail10 {
inline bool slab(float3 p,float3 w,float3 lo,float3 hi,float limit,thread float2 &interval){
    float3 inv=1.f/copysign(max(abs(w),1.e-7f),w);
    float3 a=(lo-p)*inv,b=(hi-p)*inv;
    float3 m=min(a,b),M=max(a,b);
    interval=float2(max(0.f,max(m.x,max(m.y,m.z))),min(limit,min(M.x,min(M.y,M.z))));
    return interval.y>interval.x;
}
inline float3 project(float3 v,float3 x,float3 y,float3 z){
    return float3(dot(v,x),dot(v,y),dot(v,z));
}
inline float3 residue(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,
                      float3 bg,uint2 xy,texture3d<float> atlas){
    float radius=e.a.w;
    float3 f=e.b.xyz,r=norm10(cross(float3(0,0,1),f)),h=cross(f,r);
    float3 p=project((eye-e.a.xyz)/radius,f,r,h),w=project(ray,f,r,h);
    float t=e.b.w;
    float slip=e.rgbGain.x;
    float shear=1.f-exp(-.61f*slip),sweep=.53f*shear;
    // Hot upper wisps roll upwind as the cooler ash beneath them settles.
    p.z=p.z*(1.f-.24f*shear)+.423f*shear;
    w.z*=1.f-.24f*shear;
    p.y-=sweep*p.z;w.y-=sweep*w.z;
    p.x-=shear*.29f*p.z;w.x-=shear*.29f*w.z;
    float2 hit;
    if(!slab(p,w,billowMin(0u)-.27f*shear,billowMax(0u)+.27f*shear,limit/radius,hit))return bg;
    // At great distance the volume is only a few dozen pixels across.
    float px=u.camera.r_focal.w/max(1.f,(hit.x+hit.y)*.5f);
    float fidelity=smoothstep(42.f,276.f,px);
    uint maxSteps=uint(mix(12.f,u.plan.y>2?36.f:27.f,fidelity));
    uint steps=clamp(uint((hit.y-hit.x)*mix(4.f,10.f,fidelity)+1.f),5u,maxSteps);
    float ds=(hit.y-hit.x)/float(steps);
    float jitter=.053f+.894f*rnd10(xy.x+xy.y*u.dim.x+398921u*uint(u.randoms.z));
    float3 q=p+w*(hit.x+jitter*ds),color=0;
    float tr=1.f;
    float age=e.info.w;
    float decay=e.rgbGain.w;
    float shift=1.f-exp(-.61f*t);
    for(uint i=0;i<steps;i++,q+=w*ds){
        // Large-scale entrainment carries older material farther across the
        // wake. Vary the distorted parcel position, never the atlas identity.
        float3 adv=q+float3(-.25f*t,.13f*t,-.21f*t);
        float4 curl=bwBillow10::micro(atlas,adv*2.39f);
        float3 v=q+shift*(.251f*curl.xyz+.104f*curl.yzx);
        float4 cloud=billowSample(atlas,v,age,0u,13u);
        if(cloud.x<.00075f)continue;
        float den=cloud.x*decay*(1.f+.56f*shift*curl.w);
        float absorb=1.f-exp(-7.38f*den*ds);
        float top=cloud.z*(.67f+.33f*cloud.w);
        float3 smoke=mix(float3(.003,.0036,.0048),float3(.118,.132,.155),top);
        color+=tr*absorb*smoke;
        tr*=1.f-absorb;
        if(tr<.005f)break;
    }
    return bg*tr+color;
}
inline float3 wisp(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,
                   float3 bg,uint2 xy,texture3d<float> atlas){
    float3 o=eye-e.a.xyz;
    float span=length(e.b.xyz);
    float3 axis=e.b.xyz/span,side=norm10(cross(float3(0,0,1),axis)),up=cross(axis,side);
    float3 p=project(o,side,up,axis),w=project(ray,side,up,axis);
    float2 arc=float2(dot(e.rgbGain.xyz,side),dot(e.rgbGain.xyz,up));
    float r0=e.a.w,r1=e.info.w;
    float2 pad=float2(1.71f*r1);
    float2 hit;
    if(!slab(p,w,float3(min(arc,0.f)-pad,-.67f*r0),float3(max(arc,0.f)+pad,span),limit,hit))return bg;
    float px=r0*u.camera.r_focal.w/max(1.f,(hit.x+hit.y)*.5f);
    if(px<.27f)return bg;
    float detail=smoothstep(1.5f,19.f,px);
    uint maxSteps=uint(mix(8.f,u.plan.y>2?25.f:19.f,detail));
    uint steps=clamp(uint((hit.y-hit.x)*1.79f/r0+1.f),5u,maxSteps);
    float ds=(hit.y-hit.x)/float(steps);
    float jitter=.083f+.823f*rnd10(xy.y*u.dim.x+xy.x+398921u*uint(u.randoms.z)+1933u);
    float3 q=p+w*(hit.x+jitter*ds);
    float tr=1.f;
    float3 color=0;
    float age=e.b.w,seed=e.info.x;
    float duration=e.info.y;
    for(uint k=0;k<steps;k++,q+=w*ds){
        float s=saturate(q.z/span);
        float2 local=q.xy-arc*(4.f*s*(1.f-s));
        float r=mix(r0,r1,s*(1.29f-.29f*s));
        if(dot(local,local)>2.98f*r*r)continue;
        float2 uv=local/r;
        float time=age-duration*(.68f*s+.32f*sqrt(s));
        float turn=seed*3.13f+time*4.63f;
        uv+=float2(.37f*sin(turn)+.28f*cos(turn*2.03f),.36f*cos(turn*1.63f))*smoothstep(0.f,.42f,s);
        float3 parcel=float3(uv*1.21f,-time*5.11f)+seed*float3(7.43f,19.1f,11.13f);
        float4 large=bwBillow10::micro(atlas,parcel);
        float4 mid=bwBillow10::micro(atlas,parcel.zxy*2.65f+large.xyz*1.04f);
        float4 grit=bwBillow10::micro(atlas,parcel.yzx*6.37f+mid.xyz*.89f);
        uv+=(.49f+.37f*s)*large.xy+.23f*mid.xy+.095f*grit.yz;
        float radial=dot(uv,uv);
        float rag=.52f*large.z+.33f*mid.z+.26f*grit.x;
        float coverage=saturate((.71f+rag-radial)*1.43f);
        float taper=smoothstep(-.66f,.42f,q.z/r0)*(1.f-smoothstep(.55f,1.f,s));
        float soot=coverage*taper*(1.f-.56f*s)*(.78f+.45f*large.w+.31f*mid.w+.20f*grit.w);
        float alpha=1.f-exp(-max(0.f,soot)*1.49f*e.rgbGain.a*ds/r);
        float top=saturate(.34f+.41f*uv.y+.19f*grit.x+.26f*s);
        float3 pigment=mix(float3(.006,.007,.009),float3(.132,.149,.174),top*top);
        color+=tr*alpha*pigment;
        tr*=1.f-alpha;
        if(tr<.008f)break;
    }
    return bg*tr+color;
}
}
inline float3 lingering10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,
                          float3 bg,uint2 xy,texture3d<float> atlas){
    if(e.info.z<10.5f)return bwTail10::residue(u,eye,ray,limit,e,bg,xy,atlas);
    return bwTail10::wisp(u,eye,ray,limit,e,bg,xy,atlas);
}
#endif
