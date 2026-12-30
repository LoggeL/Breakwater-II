// Surface sampling and filtering shared by the hardware tracing backends.
#ifdef __METAL_VERSION__
#define RT10 inline
namespace beam10{
using V=float3;
using U=uint;
RT10 V xyz(float4 p){return p.xyz;}
RT10 float4 join(V p,float w){return float4(p,w);}
RT10 float mn(float a,float b){return min(a,b);}
RT10 float mx(float a,float b){return max(a,b);}
RT10 V unit0(V v){return norm10(v);}
RT10 V clip0(V v,float a,float b){return clamp(v,a,b);}
RT10 float cs(float v){return cos(v);}
RT10 float sn(float v){return sin(v);}
RT10 float rt(float v){return sqrt(v);}
RT10 float pw(float v){return exp(v);}
RT10 float sqr(float v){return v*v;}
RT10 float sat0(float v){return saturate(v);}
RT10 float sm(float a,float b,float v){return smoothstep(a,b,v);}
RT10 V lerp(V a,V b,float t){return mix(a,b,t);}
RT10 float delta0(float a){return abs(a);}
RT10 float frac0(float a){return fract(a);}
RT10 float luma(V v){return lum10(v);}
#else
#define RT10 __device__ __forceinline__
namespace bw {namespace beam10{
using V=v3;
using U=unsigned;
RT10 V xyz(float4 p){return from4(p);}
RT10 float4 join(V p,float w){return with4(p,w);}
RT10 float mn(float a,float b){return fminf(a,b);}
RT10 float mx(float a,float b){return fmaxf(a,b);}
RT10 V unit0(V v){return unit(v);}
RT10 V clip0(V v,float a,float b){return clamp3(v,a,b);}
RT10 float cs(float v){return cosf(v);}
RT10 float sn(float v){return sinf(v);}
RT10 float rt(float v){return sqrtf(v);}
RT10 float pw(float v){return expf(v);}
RT10 float sqr(float v){return v*v;}
RT10 float sat0(float v){return sat(v);}
RT10 float sm(float a,float b,float v){return smooth(a,b,v);}
RT10 V lerp(V a,V b,float t){return mix(a,b,t);}
RT10 float delta0(float a){return fabsf(a);}
RT10 float frac0(float a){return a-floorf(a);}
RT10 float luma(V v){return lum(v);}
#endif
RT10 float scramble(U v){
    v^=v>>16;v*=0x43b0d7e5u;v^=v>>15;v*=0x95bd1d9bu;v^=v>>15;
    return float(v>>8)*(1.f/16777216.f);
}
RT10 V tangent(V n){return unit0(cross(n,delta0(n.z)>.953f?V(0,1,0):V(0,0,1)));}
RT10 V disk(V x,V y,float r,float a){return (x*cs(a)+y*sn(a))*r;}
RT10 float normOf(V v){return rt(mx(0.f,dot(v,v)));}
// Visible normal sampling in the stretched hemisphere. Components are
// spread by the local mapped microfacet roughness, squared.
RT10 V specRay(V N,V T,V B,V eye,float rough,float u,float angle){
    float a=mx(.019f,.81f*rough*rough);
    V v=unit0(V(dot(eye,T)*a,dot(eye,B)*a,mx(.0075f,dot(eye,N))));
    float rr=v.x*v.x+v.y*v.y;
    V phase=rr>1.e-7f?V(-v.y,v.x,0.f)/rt(rr):V(1,0,0);
    V polar=cross(v,phase);
    float r=rt(u),x=r*cs(angle),y=r*sn(angle);
    float s=.5f+.5f*v.z;
    y=s*y+(1.f-s)*rt(mx(0.f,1.f-x*x));
    V h=phase*x+polar*y+v*rt(mx(.000001f,1.f-x*x-y*y));
    h=unit0((T*h.x+B*h.y)*a+N*mx(.002f,h.z));
    V next=h*(2.f*dot(h,eye))-eye;
    float j=dot(N,next);
    return unit0(next+N*mx(0.f,.015f-2.f*j));
}
struct Bulb{V center;float radius,weight;};
RT10 Bulb choose(Bulb prior,V p,V n,V center,float r,float gain){
    V delta=center-p;float d2=dot(delta,delta);
    if(d2<.24f||d2>r*r*195.f||dot(delta,n)<-r)return prior;
    float measure=gain*r*r/(r*r+d2);
    return measure>prior.weight?Bulb{center,r,measure}:prior;
}
RT10 BeamsR10 directions(PrimaryR10 g,V hit,V eye,V sun,Bulb chosen,brass10::Room10 fixture,float pixelSize,U pixelID,U k){
    V N=xyz(g.normalRough);
    float rough=g.normalRough.w;
    V u=tangent(N),v=cross(N,u);
    V view=unit0(eye-hit);
    // Rotate a low-discrepancy sequence once per sensor coordinate.
    // Time only enters through actual aperture poses and active lamps.
    U h=pixelID*1099397u;
    float sx=frac0(scramble(h+73u)+float(k)*.7548776662f);
    float sy=frac0(scramble(h+854777u)+float(k)*.5698402910f);
    float tx=frac0(scramble(h+15373u)+float(k)*.5698402910f);
    float ty=frac0(scramble(h+5531u)+float(k)*.7548776662f);
    float x=frac0(scramble(h+283u)+float(k)*.6180339887f);
    float y=frac0(scramble(h+911u)+float(k)*.4142135624f);
    float tau=6.283185307f;
    float bias=mn(.126f,mx(.0032f,.09f*pixelSize));
    V start=hit+N*bias+view*(bias*.31f);
    V spec=specRay(N,u,v,view,rough,sx,sy*tau);
    V soft=disk(u,v,rt(tx),ty*tau)+N*rt(1.f-tx);
    V axis=sun;
    float radius=.0074f,reach=4600.f;
    float tag=0.f;
    if(chosen.weight>.006f){
        V d=chosen.center-hit;
        float len=normOf(d);
        axis=d/len;
        radius=mn(.69f,.72f*chosen.radius/len);
        reach=mx(.018f,len-.46f*chosen.radius);
        tag=chosen.weight;
    }
    V t=tangent(axis);
    V lightDir=unit0(axis+disk(t,cross(axis,t),radius*rt(x),y*tau));
    if(dot(lightDir,N)<-.09f)reach=0.f;
    V toward=fixture.source+hit-start;
    float dist=normOf(toward);
    float4 rect=join(V(0.f),0.f);
    if(fixture.weight>.001f&&dist>.018f)rect=join(toward/dist,dist-.008f);
    return BeamsR10{join(start,tag),join(spec,2090.f),join(soft,73.f),join(lightDir,reach),rect};
}
// Return one correction to light already present below the participating media.
RT10 V evaluate(PrimaryR10 a,BeamsR10 beam,V toEye,V gloss,V indirect,
                 float t0,float t1,float blocked,float fixtureShadow,V ambient,V sunColor){
    float rough=a.normalRough.w;
    V n=xyz(a.normalRough),albedo=clip0(xyz(a.albedoMetal),0.f,.92f);
    float metal=a.albedoMetal.w;
    V selfLight=xyz(a.emission);
    V plated=clip0(xyz(a.base)-selfLight,0.f,5.1f);
    V received=clip0(xyz(a.irradiance)-xyz(a.panels),0.f,11.f);
    float floorFraction=a.irradiance.w;
    float nv=sat0(dot(toEye,n));
    float pv=sqr(sqr(1.f-nv))*(1.f-nv);
    V spec0=lerp(V(.044f),albedo,metal);
    V fre=lerp(spec0,V(mx(.14f,1.f-rough)),pv);
    float hitFade=1.f-sm(670.f,1730.f,t0);
    float nearby=(t1>0.f)?1.f/(1.f+sqr(t1*.144f)):0.f;
    float occ=nearby*(.185f+.082f*rough);
    float hemi=.76f-.33f*metal;
    float lobe=(.85f-.41f*rough)*(.66f+.34f*nv);
    float reflected=(1.f-.945f*floorFraction)*lobe;
    V sky=ambient*(.69f+.185f*(1.f-rough));
    V first=clip0(gloss,0.f,11.4f);
    V ambientDifference=(first-sky*(hitFade*.57f));
    if(t0<=0.f)ambientDifference=first;
    V sheen=fre*ambientDifference*reflected;
    V gi=albedo*clip0(indirect,0.f,4.35f)*(.73f*hemi)*(.64f+.36f*nearby);
    V dim=clip0(plated-received-xyz(a.panels),0.f,2.1f);
    V ao=dim*occ;
    V loss=beam.origin.w>0.f?received*.486f:clip0(dim,0.f,1.64f)*(.179f*sat0(dot(n,sunColor)));
    V under=xyz(a.panels)*(.836f-.384f*floorFraction);
    V f=(gi+sheen-ao-loss*blocked-under*fixtureShadow);
    return clip0(f,-2.5f,5.8f);
}
// Secondary rays hitting the carrier must see the same circuit shutdown
// and residual red glow as the main camera, including below the waterline.
RT10 float4 circuit(U body,U mat,float f,float x,float altitude){
    if(body>=5u||f<1798.f)return join(V(1.f),0.f);
    float t=f-(1804.f+.0617f*(delta0(x+201.f)-mx(0.f,x-329.f)*.51f));
    float off=1.f-sm(-1.7f,3.8f,t);
    off*=1.f-.78f*sm(-5.4f,-3.3f,t)*(1.f-sm(-3.2f,-1.7f,t));
    if((body==3u||body==4u)&&mat>=62u&&mat<=64u){
        float after=f-(body==3u?1831.f:1833.f);
        float current=1.f-sm(-2.2f,4.6f,after);
        float heat=(1.f-current)*.238f*pw(-mx(0.f,after)*.054f);
        return join((V(current)+V(1.f,.31f,.067f)*heat)*sm(-2.f,4.f,altitude),.88f*(1.f-current));
    }
    return join(V(off),0.f);
}
// A conservative world-space capsule bound, independent of the primary
// camera tile. The secondary ray need not pass through the camera frustum.
RT10 bool shaft(V eye,V dir,float limit,V motor,V axis,float radius,float length){
    V d=motor+.5f*length*axis-eye;
    float t=mn(limit,mx(0.f,dot(d,dir)));
    V dr=d-t*dir;
    float h=.5f*length+3.1f*radius;
    return dot(dr,dr)<h*h;
}
// An ocean hit owns its own optical path. The analytic surface still
// provides atmospheric extinction, foam, deep colour, the sky map and the
// sun. Replace only the occluded part of the reflected environment.
// panels.w is zero on every triangle, positive depth in metres on water.
RT10 PrimaryR10 nearSea(V rgb,float range,float4 environment,float4 ray) {
    float4 nil=join(V(0.f),0.f);
    float gate=ray.w*(1.f-sm(12800.f,24200.f,range));
    float4 n=join(xyz(ray),.0f);
    return PrimaryR10{n,nil,join(rgb,gate>.0001f?range:0.f),join(xyz(environment),0.f),
                      join(V(0.f),gate),join(V(0.f),range)};
}
RT10 BeamsR10 oceanBeam(V p,float4 mirror,U idx,U seed,float footprint) {
    V a=xyz(mirror);
    // Ripple slope below the wave texture footprint. Use a rotated disk
    // per shutter subsample, never a screen-space copy of the ship.
    float radius=.011f+.021f*sm(.8f,9.f,footprint);
    float r=radius*rt(frac0(scramble(idx^174943u)+float(seed)*.75487766f));
    float q=6.283185307f*frac0(scramble(idx^62319u)+float(seed)*.56984029f);
    V u=unit0(cross(a,delta0(a.z)>.92f?V(0.f,1.f,0.f):V(0.f,0.f,1.f)));
    V dir=unit0(a+r*(u*cs(q)+cross(a,u)*sn(q)));
    float4 nil=join(V(0.f),0.f);
    return BeamsR10{join(p+.039f*dir,0.f),join(dir,dir.z>.012f?17920.f:0.f),nil,nil,nil};
}
RT10 V silver(PrimaryR10 q,V radiance,float pathLength) {
    V diff=radiance-xyz(q.irradiance);
    float gain=q.emission.w*pw(-.000068f*pathLength);
    // A hit at the ray limit fades into exactly the open sea background.
    gain*=1.f-sm(12000.f,17920.f,pathLength);
    return diff*gain;
}
RT10 float affinity(PrimaryR10 a,PrimaryR10 b){
    if((a.panels.w>0.f)!=(b.panels.w>0.f))return 0.f;
    if(a.panels.w>0.f){
        float overlap=sm(.963f,.9998f,dot(xyz(a.normalRough),xyz(b.normalRough)));
        float closeness=delta0(a.panels.w-b.panels.w)/(.92f+.039f*mn(a.panels.w,b.panels.w));
        return .72f*overlap/(1.f+sqr(closeness));
    }
    if(b.base.w<=0.f)return 0.f;
    float distance=delta0(a.base.w-b.base.w);
    float nz=sm(.72f,.998f,dot(xyz(a.normalRough),xyz(b.normalRough)));
    V h=xyz(a.albedoMetal)-xyz(b.albedoMetal);
    float t=.018f+.016f*mn(a.base.w,b.base.w);
    return nz/((1.f+3.1f*dot(h,h))*(1.f+sqr(distance/t)));
}
} // namespace beam10
#ifndef __METAL_VERSION__
} // namespace bw
#endif
#undef RT10

