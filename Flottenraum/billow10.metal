#ifndef BREAKWATER10_BILLOW
#define BREAKWATER10_BILLOW
#include <metal_stdlib>
using namespace metal;

// p is relative to the wound, measured in event radii. x points downrange
// (horizontal for vertical vents). z is the local vertical.
inline float3 billowMin(uint mode){return mode ? float3(-1.85f,-1.85f,-.75f) : float3(-1.25f,-1.85f,-1.4f);}
inline float3 billowMax(uint mode){return mode ? float3(1.85f,1.85f,4.45f) : float3(3.95f,1.85f,2.9f);}

namespace bwBillow10 {
constant uint N=64, ages=95;
constant float3 atlasSize=float3(512.f,256.f,384.f);
constexpr sampler tri(coord::normalized, address::clamp_to_edge, filter::linear);
struct Clock { uint mode,frame;float t,dt; };
inline uint3 offset(uint index){return uint3(index&7u,(index>>3)&3u,index>>5)*N;}
inline float3 extent(uint mode){return billowMax(mode)-billowMin(mode);}
inline float3 norm(float3 a){return a*rsqrt(1.e-10f+dot(a,a));}
inline uint scramble(uint x){x^=x>>16; x*=0x35a2d97bu; x^=x>>15; x*=0xe9a4569du; return x^(x>>16);}
inline float rand01(uint x){return float(scramble(x)>>8)*(1.f/16777216.f);}
inline uint3 clampCell(int3 i){return uint3(clamp(i,int3(0),int3(63)));}
inline float4 tap(texture3d<float> t,int3 i){return t.read(clampCell(i));}
inline float4 adv(texture3d<float> t,float3 uv){return t.sample(tri,uv,level(0.f));}

// Short, overlapping ribbons of burning material seed velocity and tracers.
// start.w is the release time, path.w the time spent emitting. Shape gives
// width, soot, heat and initial dilatation. No source persists as geometry.
struct Source {float4 start,path,shape;};
constant Source tracks[]={
    {{-.14f, .02f, .01f, .000f},{ .53f, .05f, .09f,.120f},{.288f,1.00f,1.f,1.f}},
    {{ .08f,-.04f, .01f, .000f},{2.18f,-.22f, .18f,.143f},{.185f,.95f,.83f,.83f}},
    {{ .02f, .04f, .06f, .008f},{1.49f, .42f, .52f,.122f},{.189f,.98f,.42f,.91f}},
    {{ .10f, .05f,-.04f, .002f},{2.57f, .17f,-.47f,.164f},{.112f,.83f,.21f,.32f}},
    {{ .16f,-.03f, .04f, .012f},{1.19f,-.55f,-.46f,.114f},{.145f,.88f,.39f,.42f}},
    {{ .04f, .03f,-.02f, .018f},{1.46f,-.22f, .85f,.145f},{.142f,.81f,.23f,.51f}},
    {{ .15f, .16f, .10f, .026f},{ .57f, .56f, .15f,.093f},{.152f,.86f,.11f,.52f}},
    {{ .02f,-.12f, .12f, .039f},{-.38f,-.32f, .34f,.086f},{.155f,.94f,.23f,.44f}},
    {{ .06f,-.02f,-.07f, .066f},{ .89f,-.16f,-.16f,.131f},{.220f,.98f,.97f,.78f}},
    {{-.09f, .04f, .04f, .121f},{ .31f, .12f, .21f,.110f},{.136f,.95f,.83f,.51f}},
    {{ .12f,-.04f, .16f, .005f},{2.64f,-.03f, .71f,.146f},{.093f,.93f,.05f,.19f}},
    {{-.04f,-.05f,-.03f, .023f},{1.68f,-.64f,1.13f,.106f},{.081f,.87f,.11f,.17f}},
    {{ .04f, .04f,-.04f, .018f},{1.22f, .61f,-.82f,.101f},{.092f,.95f,.06f,.18f}},
    {{ .12f, .07f, .03f, .047f},{1.61f, .34f, .69f,.173f},{.234f,.96f,.09f,.48f}},
    // Gun and drive vents: split at the lip, catch again on one side,
    // lose heat in the rising wake while black soot keeps moving.
    {{-.07f, .02f, .02f, .000f},{ .07f, .08f, .43f,.154f},{.317f,1.f,1.f,1.f}},
    {{-.04f, .04f, .14f, .001f},{-.39f,-.12f,1.51f,.137f},{.207f,.99f,.38f,.91f}},
    {{ .13f, .03f, .09f, .010f},{ .40f, .48f,1.52f,.105f},{.171f,.98f,.61f,.64f}},
    {{ .06f,-.04f, .03f, .008f},{ .15f,-.35f,1.93f,.137f},{.144f,.95f,.22f,.41f}},
    {{ .11f,-.05f, .04f, .019f},{ .62f,-.33f, .83f,.128f},{.169f,.95f,.43f,.58f}},
    {{-.07f, .06f, .01f, .018f},{-.72f, .15f, .58f,.097f},{.121f,.89f,.17f,.51f}},
    {{-.12f,-.04f, .03f, .065f},{-.28f,-.32f, .63f,.117f},{.196f,1.f,.95f,.77f}},
    {{ .07f, .10f, .07f, .096f},{ .21f, .14f, .59f,.125f},{.249f,.96f,.99f,.88f}},
    {{-.17f, .09f,-.04f, .163f},{-.04f, .06f, .47f,.122f},{.203f,.98f,.88f,.49f}},
    {{-.01f,-.06f, .05f, .211f},{ .08f,-.19f, .35f,.120f},{.149f,.99f,.78f,.41f}},
    {{-.03f,-.08f, .02f, .018f},{-.71f,-.42f,2.01f,.154f},{.087f,.86f,.07f,.21f}},
    {{ .05f, .03f, .04f, .006f},{ .22f, .13f,2.21f,.164f},{.103f,.83f,.06f,.25f}},
    {{ .04f,-.03f,-.05f, .034f},{ .76f,-.11f,1.37f,.168f},{.116f,.91f,.11f,.31f}},
    {{-.06f, .07f, .17f, .043f},{-.29f,-.14f,1.63f,.172f},{.249f,.92f,.12f,.48f}}
};
inline void feed(thread float4 &v,thread float4 &a,float3 p,float3 stir,constant Clock &c){
    for(uint i=c.mode*14u;i<c.mode*14u+14u;i++){
        Source src=tracks[i];
        float f=(c.t-src.start.w)/src.path.w;
        if(f<0.f||f>=1.f)continue;
        float3 d=p-src.start.xyz-src.path.xyz*(f*(1.71f-.71f*f));
        float w=src.shape.x*(.81f+.38f*f);
        float r2=dot(d,d)/(w*w);
        if(r2>3.9f)continue;
        float grain=dot(stir,float3(.39f,-.25f,.31f));
        float q=exp(-r2*(1.02f+.46f*grain))*(1.f-smoothstep(.70f,1.f,f));
        float add=saturate(c.dt*176.f*q);
        a.xy=mix(a.xy,max(a.xy,src.shape.yz),add);
        a.z=max(a.z,add);
        // Carry signed soot loading with the gas, independent of heat.
        // Lean tongues of flame and darker fuel-rich folds exchange heat
        // while following the same velocity and expansion field.
        float segregation=.39f-.61f*src.shape.z+1.18f*grain+.39f*dot(d,stir.yzx)/w;
        a.w=mix(a.w,clamp(segregation,-1.f,1.f),add);
        float3 travel=src.path.xyz*((1.71f-1.42f*f)*.45f/src.path.w);
        float3 u=travel+src.shape.w*(d*17.6f+stir*2.35f);
        v.xyz=mix(v.xyz,u,add);
        v.w=max(v.w,src.shape.w*q*41.f);
    }
}
inline float4 micro(texture3d<float> t,float3 p){
    float3 q=fract(p/32.f)*32.f+float3(offset(190u))+1.f;
    return t.sample(tri,q/atlasSize,level(0.f))*2.f-1.f;
}
// The interior explosion has a narrower axial vent than an open jet.
inline float3 columnSize(float age){
    float open=smoothstep(.034f,.402f,age);
    float mature=smoothstep(.361f,.906f,age);
    return float3(.209f,.286f,.342f)+float3(.135f,.16f,.254f)*open+float3(.327f,.281f,.132f)*mature;
}
inline float3 columnPivot(float age){
    float carry=smoothstep(.443f,.994f,age);
    return float3(.028f+.253f*carry,.068f+.059f*carry,.174f*smoothstep(.035f,.46f,age)+.071f*carry);
}
inline float3 thrust(float3 q){
    return float3(q.x,q.y-.238f*q.x,q.z);
}
inline float4 material(texture3d<float> t,float3 p,float age,uint mode,uint seed){
    if(age<0.f||age>1.f)return float4(0.f,0.f,1.f,0.f);
    float3 lo=billowMin(mode),hi=billowMax(mode);
    if(any(p<lo)||any(p>hi))return float4(0.f,0.f,1.f,0.f);
    uint h=scramble(0xf166c7c9u+seed*0x918eb4a3u);
    float3 phase=float3(h&1023u,(h>>10)&1023u,(h>>20)&1023u)*(1.f/32.f);
    if(h&0x80000000u)p.y=-p.y;
    if(mode){
        float2 cs=normalize(float2(h&1023u,(h>>10)&1023u)-511.5f);
        p.xy=float2(cs.x*p.x-cs.y*p.y,cs.y*p.x+cs.x*p.y);
    }else{
        p.y+=(phase.y*.0042f-.0672f)*p.x;
    }
    // Fold detail in material coordinates. The largest eddies carry finer
    // sheets across the front. All intervals are continuous in event time.
    float rise=1.f-exp(-6.3f*age);
    float3 move=mode?float3(.26f*age,0,.49f*rise+1.91f*age):float3(.67f*rise+.88f*age,0,.91f*age);
    float3 u=p-move;
    float4 roll=micro(t,u*2.69f+phase);
    float4 fold=micro(t,u.zxy*6.41f+phase.yzx+.82f*roll.xyz);
    float3 slip=u+.087f*roll.yzx+.048f*fold.xyz;
    float4 veil=micro(t,slip.yzx*14.91f+phase.zxy);
    float4 grain=micro(t,slip*39.4f+phase.yzx+.72f*veil.xyz);
    float amount=.071f+.145f*rise;
    p+=amount*(roll.xyz+.63f*fold.xyz+.35f*veil.xyz+.224f*grain.xyz);
    float3 uv=(p-lo)/(hi-lo);
    float3 cell=clamp(uv*64.f,.5f,63.5f);
    float frame=age*float(ages-1u);
    uint at=min(uint(frame),ages-2u), idx=at+mode*ages;
    float4 f=mix(adv(t,(float3(offset(idx))+cell)/atlasSize),
                 adv(t,(float3(offset(idx+1))+cell)/atlasSize),frame-float(at));
    float tooth=.56f*roll.w+.53f*fold.x+.64f*veil.w+.51f*grain.y;
    float carbon=.77f+.47f*roll.y+.69f*fold.w+.68f*veil.x+.69f*grain.w;
    float cover=smoothstep(.02f,.25f,f.x);
    float rich=f.w-.5f;
    // Burn in irregular filaments at the boundaries of gas and air.
    // Fuel-rich folds remain opaque as the adjacent gas lights up.
    float fuel=rich-.22f*roll.x+.24f*fold.y+.143f*veil.z+.126f*grain.x;
    float foldDark=smoothstep(.022f,.228f,fuel);
    float starved=1.f-smoothstep(-.479f,-.163f,fuel);
    float growth=.071f+.91f*smoothstep(.031f,.149f,age);
    float reaction=1.f-growth*(.62f*foldDark+.33f*starved);
    float chemistry=f.y+smoothstep(.015f,.58f,f.y)*(.58f*tooth-.84f*rich);
    carbon+=.945f*rich+growth*(.372f*foldDark-.078f);
    f.x=saturate(f.x*f.x*(carbon+.22f*cover));
    f.y=saturate(chemistry*reaction)*smoothstep(.015f,.277f,f.y);
    f.z=saturate(f.z*(.945f+.19f*tooth+.37f*grain.w-.19f*foldDark));
    return f;
}
// Lingering smoke and inline event shading share the same world pose.
inline float4 look(texture3d<float> t,float3 p,float age,uint mode,uint seed){
    if(!mode&&seed==13u)p=thrust(p-columnPivot(age))/columnSize(age);
    return material(t,p,age,mode,seed);
}
} // namespace bwBillow10
inline float4 billowSample(texture3d<float> t,float3 p,float part,uint mode,uint seed){
    return bwBillow10::look(t,p,part,mode,seed);
}

kernel void billow10Start(texture3d<float,access::write> velocity [[texture(0)]],
                          texture3d<float,access::write> gas [[texture(1)]],
                          texture3d<float,access::write> pressure [[texture(2)]],
                          texture3d<float,access::write> atlas [[texture(3)]],
                          constant bwBillow10::Clock &c [[buffer(0)]],uint3 gid [[thread_position_in_grid]]){
    using namespace bwBillow10;
    velocity.write(float4(0),gid);gas.write(float4(0),gid);pressure.write(float4(0),gid);
    if(!c.mode&&all(gid<34u)){
        uint3 k=(gid-1u)&31u;
        uint key=k.x+32u*(k.y+32u*k.z);
        atlas.write(float4(rand01(key),rand01(key+37223u),rand01(key+598472u),rand01(key+8244164u)),gid+offset(190u));
    }
}

// Midpoint characteristic tracing for the velocity, smoke, temperature and
// residual buoyancy. Fourth channels carry source divergence and soot loading.
kernel void billow10Advect(texture3d<float> v0 [[texture(0)]],texture3d<float> s0 [[texture(1)]],
                           texture3d<float,access::write> v1 [[texture(2)]],
                           texture3d<float,access::write> s1 [[texture(3)]],
                           constant bwBillow10::Clock &c [[buffer(0)]],uint3 gid [[thread_position_in_grid]]){
    using namespace bwBillow10;
    float3 uv=(float3(gid)+.5f)/float(N);
    float3 span=extent(c.mode),p=uv*span+billowMin(c.mode);
    float3 mid=adv(v0,uv-v0.read(gid).xyz*(.5f*c.dt)/span).xyz;
    float3 prev=uv-mid*(c.dt/span);
    float4 v=adv(v0,prev),a=adv(s0,prev);
    v.w=0.f;a.w*=exp(-1.28f*c.dt);
    float3 k=p*float3(6.18f,6.51f,5.91f)+c.t*float3(-3.8f,1.91f,-4.63f);
    float3 stir=sin(k.yzx+1.27f*cos(k.zxy))+.47f*cos(2.16f*k.zxy+2.3f*c.t);
    float hot=a.y;
    float wake=smoothstep(.003f,.42f,a.x);
    float lift=(c.mode?10.4f:7.72f)*hot+(c.mode?6.01f:2.96f)*a.z+1.37f*wake;
    float3 wind=c.mode?float3(.69f,-.21f,lift+1.89f):float3(1.67f,.13f,lift+.53f);
    v.xyz+=(wind+stir*(2.92f*wake+2.17f*hot))*c.dt;
    v.xyz*=exp(-c.dt*(1.17f+(c.mode?3.3f:4.7f)*exp(-c.t*5.1f)));
    a.x*=exp(-c.dt*(.39f+.55f*(1.f-wake)+.56f*c.t));
    a.y=max(0.f,a.y*exp(-c.dt*(3.92f+13.3f*smoothstep(.068f,.33f,c.t)+3.27f*(1.f-wake)))-c.dt*(.13f+.59f*c.t));
    a.z=max(hot*.82f,a.z*exp(-c.dt*.85f));
    if(c.t<.343f)feed(v,a,p,stir,c);
    v1.write(v,gid);
    s1.write(a,gid);
}
kernel void billow10Curl(texture3d<float> v [[texture(0)]], texture3d<float,access::write> flow [[texture(1)]],
                         constant bwBillow10::Clock &c [[buffer(0)]],uint3 gid [[thread_position_in_grid]]){
    using namespace bwBillow10;
    int3 i=int3(gid),x=int3(1,0,0),y=x.zxy,z=x.yzx;
    float3 r=float(N)*.5f/extent(c.mode);
    float3 u=(tap(v,i+x)-tap(v,i-x)).xyz*r.x;
    float3 w=(tap(v,i+y)-tap(v,i-y)).xyz*r.y;
    float3 b=(tap(v,i+z)-tap(v,i-z)).xyz*r.z;
    float3 omega=float3(w.z-b.y,b.x-u.z,u.y-w.x);
    float div=u.x+w.y+b.z-v.read(gid).w;
    flow.write(float4(omega,div),gid);
}
kernel void billow10Relax(texture3d<float> p [[texture(0)]],texture3d<float> flow [[texture(1)]],
                          texture3d<float,access::write> dest [[texture(2)]],
                          constant bwBillow10::Clock &c [[buffer(0)]],uint3 gid [[thread_position_in_grid]]){
    using namespace bwBillow10;
    int3 i=int3(gid),x=int3(1,0,0),y=x.zxy,z=x.yzx;
    float3 r=float(N)/extent(c.mode);
    float3 k=r*r;
    float3 s=float3(tap(p,i+x).x+tap(p,i-x).x,tap(p,i+y).x+tap(p,i-y).x,tap(p,i+z).x+tap(p,i-z).x);
    float projected=(dot(k,s)-flow.read(gid).w)/dot(k,float3(2));
    dest.write(float4(projected*.976f),gid);
}

kernel void billow10Project(texture3d<float> v [[texture(0)]],texture3d<float> gas [[texture(1)]],
                            texture3d<float> p [[texture(2)]],texture3d<float> curl [[texture(3)]],
                            texture3d<float,access::read_write> v0 [[texture(4)]],
                            texture3d<float,access::read_write> s0 [[texture(5)]],
                            constant bwBillow10::Clock &c [[buffer(0)]],uint3 gid [[thread_position_in_grid]]){
    using namespace bwBillow10;
    int3 i=int3(gid),x=int3(1,0,0),y=x.zxy,z=x.yzx;
    float3 span=extent(c.mode);
    float3 r=float(N)*.5f/span;
    float3 grad=float3(tap(p,i+x).x-tap(p,i-x).x,tap(p,i+y).x-tap(p,i-y).x,tap(p,i+z).x-tap(p,i-z).x)*r;
    float3 n=float3(length(tap(curl,i+x).xyz)-length(tap(curl,i-x).xyz),
                    length(tap(curl,i+y).xyz)-length(tap(curl,i-y).xyz),
                    length(tap(curl,i+z).xyz)-length(tap(curl,i-z).xyz))*r;
    float3 omega=curl.read(gid).xyz;
    float3 force=cross(norm(n),omega);
    float3 vel=v.read(gid).xyz-grad+force*(c.dt*(.68f+.36f*exp(-3.f*c.t)));
    // Limited reverse-trace correction keeps the smoke from numerically
    // diffusing into a uniform cloud. Suppress it in newly emitted gas.
    float3 uv=(float3(gid)+.5f)/float(N);
    float4 a=gas.read(gid);
    float4 reverse=adv(gas,uv+v0.read(gid).xyz*(c.dt/span));
    float fresh=saturate(v.read(gid).w*.061f);
    float4 adjust=(s0.read(gid)-reverse)*(.414f*(1.f-fresh));
    float3 err=adjust.xyz;
    float loading=clamp(a.w+clamp(adjust.w,-.067f,.067f),-1.f,1.f);
    float3 cap=min(.35f*a.xyz,float3(.057f));
    float3 q=saturate(a.xyz+clamp(err,-cap,cap));
    float3 edge=min(float3(gid),63.f-float3(gid));
    float fade=smoothstep(0.f,3.2f,min(edge.x,min(edge.y,edge.z)));
    s0.write(float4(q*fade,loading*fade),gid);
    v0.write(float4(clamp(vel,-28.f,28.f),length(omega)),gid);
}

// Integrate the vertical optical path at each lateral cell. Store sqrt(soot)
// so thin, pale filaments survive an 8 bit unorm cache.
kernel void billow10Expose(texture3d<float> v [[texture(0)]],texture3d<float> gas [[texture(1)]],
                           texture3d<float,access::write> atlas [[texture(2)]],
                           constant bwBillow10::Clock &c [[buffer(0)]],uint2 xy [[thread_position_in_grid]]){
    using namespace bwBillow10;
    float path=0.f,step=extent(c.mode).z*4.82f/float(N);
    uint3 at=offset(c.frame+c.mode*ages);
    for(int z=63;z>=0;--z){
        uint3 i=uint3(xy,z);
        float4 q=gas.read(i);
        float w=v.read(i).w;
        float tracer=saturate(.411f+.433f*q.w+.16f*w/(w+5.25f));
        float soot=q.x*(.41f+1.08f*tracer);
        float light=exp(-path-.5f*step*soot);
        atlas.write(float4(sqrt(q.x),q.y*smoothstep(.03f,.54f,q.y),light,tracer),at+i);
        path+=step*soot;
    }
}
#endif
