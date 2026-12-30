#pragma once
#include "common10.cuh"

// History atlas shared by all shots. Spatial axes measure event radii and
// time is normalized to the screen duration of the effect. Each 64^3 tile
// stores sqrt(density), heat, top lighting, and soot loading with curl detail.
namespace bw {
namespace billow {
constexpr unsigned side=64, plane=side*side, cells=plane*side;
constexpr unsigned ages=95, substeps=2;
struct Clock {unsigned mode,frame;float t,dt;};
DEVICE v3 lower(unsigned mode){return mode?v3(-1.85f,-1.85f,-.75f):v3(-1.25f,-1.85f,-1.4f);}
DEVICE v3 upper(unsigned mode){return mode?v3(1.85f,1.85f,4.45f):v3(3.95f,1.85f,2.9f);}
DEVICE v3 extent(unsigned mode){return upper(mode)-lower(mode);}
DEVICE v3 reciprocal(v3 a){return v3(1.f/a.x,1.f/a.y,1.f/a.z);}
DEVICE v3 yzx(v3 p){return v3(p.y,p.z,p.x);}
DEVICE v3 zxy(v3 p){return v3(p.z,p.x,p.y);}
DEVICE float magnitude(v3 a){return sqrtf(dot(a,a));}
DEVICE unsigned hash(unsigned x){
    x^=x>>16; x*=0x35a2d97bu; x^=x>>15; x*=0xe9a4569du; return x^(x>>16);
}
DEVICE float random(unsigned x){return float(hash(x)>>8)*(1.f/16777216.f);}
DEVICE v3 offset(unsigned index){
    return v3(float((index&7u)*64u),float(((index>>3)&3u)*64u),float((index>>5)*64u));
}
DEVICE float4 tap(cudaTextureObject_t t,v3 uv){return tex3D<float4>(t,uv.x,uv.y,uv.z);}
DEVICE float wrap32(float a){return a-32.f*floorf(a*(1.f/32.f));}
DEVICE float4 micro(cudaTextureObject_t t,v3 p){
    // One wrap texel on all six faces lets hardware interpolate the seam.
    v3 q=v3(wrap32(p.x),wrap32(p.y),wrap32(p.z))+offset(190u)+v3(1.f);
    float4 a=tap(t,q);
    return make_float4(2.f*a.x-1.f,2.f*a.y-1.f,2.f*a.z-1.f,2.f*a.w-1.f);
}
// The interior explosion has a narrower axial vent than an open jet.
DEVICE v3 columnSize(float age){
    float open=smooth(.034f,.402f,age);
    float mature=smooth(.361f,.906f,age);
    return v3(.209f,.286f,.342f)+v3(.135f,.16f,.254f)*open+v3(.327f,.281f,.132f)*mature;
}
DEVICE v3 columnPivot(float age){
    float carry=smooth(.443f,.994f,age);
    return v3(.028f+.253f*carry,.068f+.059f*carry,.174f*smooth(.035f,.46f,age)+.071f*carry);
}
DEVICE v3 thrust(v3 q){
    return v3(q.x,q.y-.238f*q.x,q.z);
}
DEVICE float4 material(cudaTextureObject_t t,v3 p,float age,unsigned mode,unsigned seed){
    const float4 empty=make_float4(0.f,0.f,1.f,0.f);
    if(age<0.f||age>1.f)return empty;
    v3 lo=lower(mode),hi=upper(mode);
    if(p.x<lo.x||p.y<lo.y||p.z<lo.z||p.x>hi.x||p.y>hi.y||p.z>hi.z)return empty;
    unsigned h=hash(0xf166c7c9u+seed*0x918eb4a3u);
    v3 phase=v3(float(h&1023u),float((h>>10)&1023u),float((h>>20)&1023u))*(1.f/32.f);
    if(h&0x80000000u)p.y=-p.y;
    if(mode){
        v3 cs=unit(v3(float(h&1023u)-511.5f,float((h>>10)&1023u)-511.5f,0.f));
        p=v3(cs.x*p.x-cs.y*p.y,cs.y*p.x+cs.x*p.y,p.z);
    }else p.y+=(phase.y*.0042f-.0672f)*p.x;
    // Fold detail in material coordinates. The largest eddies carry finer
    // sheets across the front. All intervals are continuous in event time.
    float rise=1.f-expf(-6.3f*age);
    v3 move=mode?v3(.26f*age,0,.49f*rise+1.91f*age):v3(.67f*rise+.88f*age,0,.91f*age);
    v3 u=p-move;
    float4 roll=micro(t,u*2.69f+phase);
    float4 fold=micro(t,zxy(u)*6.41f+yzx(phase)+.82f*from4(roll));
    v3 slip=u+.087f*yzx(from4(roll))+.048f*from4(fold);
    float4 veil=micro(t,yzx(slip)*14.91f+zxy(phase));
    float4 grain=micro(t,slip*39.4f+yzx(phase)+.72f*from4(veil));
    float amount=.071f+.145f*rise;
    p+=amount*(from4(roll)+.63f*from4(fold)+.35f*from4(veil)+.224f*from4(grain));
    v3 uv=(p-lo)*reciprocal(hi-lo);
    v3 cell=clamp3(uv*64.f,.5f,63.5f);
    float frame=age*float(ages-1u);
    unsigned at=unsigned(frame)<ages-2u?unsigned(frame):ages-2u,idx=at+mode*ages;
    float4 f=f4lerp(tap(t,offset(idx)+cell),tap(t,offset(idx+1u)+cell),frame-float(at));
    float tooth=.56f*roll.w+.53f*fold.x+.64f*veil.w+.51f*grain.y;
    float carbon=.77f+.47f*roll.y+.69f*fold.w+.68f*veil.x+.69f*grain.w;
    float cover=smooth(.02f,.25f,f.x);
    float rich=f.w-.5f;
    // Burn in irregular filaments at the boundaries of gas and air.
    // Fuel-rich folds remain opaque as the adjacent gas lights up.
    float fuel=rich-.22f*roll.x+.24f*fold.y+.143f*veil.z+.126f*grain.x;
    float foldDark=smooth(.022f,.228f,fuel);
    float starved=1.f-smooth(-.479f,-.163f,fuel);
    float growth=.071f+.91f*smooth(.031f,.149f,age);
    float reaction=1.f-growth*(.62f*foldDark+.33f*starved);
    float chemistry=f.y+smooth(.015f,.58f,f.y)*(.58f*tooth-.84f*rich);
    carbon+=.945f*rich+growth*(.372f*foldDark-.078f);
    f.x=sat(f.x*f.x*(carbon+.22f*cover));
    f.y=sat(chemistry*reaction)*smooth(.015f,.277f,f.y);
    f.z=sat(f.z*(.945f+.19f*tooth+.37f*grain.w-.19f*foldDark));
    return f;
}

// Lingering smoke and inline event shading share the same world pose.
DEVICE float4 look(cudaTextureObject_t t,v3 p,float age,unsigned mode,unsigned seed){
    if(!mode&&seed==13u)p=thrust(p-columnPivot(age))*reciprocal(columnSize(age));
    return material(t,p,age,mode,seed);
}

// Only the one-time bake below needs scratch grids. Half precision storage
// mirrors the Metal textures. Use truncation on write to match the measured
// Metal RGBA16/R16 conversion. Rounding to nearest builds up excess soot
// through the 189 steps. Integration and interpolation still use float.
struct alignas(8) Packed { __half x,y,z,w; };
static_assert(sizeof(Packed)==8,"RGBA16 storage");
DEVICE Packed pack(v3 p,float w){
    return {__float2half_rz(p.x),__float2half_rz(p.y),__float2half_rz(p.z),__float2half_rz(w)};
}
DEVICE v3 xyz(Packed p){return v3(__half2float(p.x),__half2float(p.y),__half2float(p.z));}
DEVICE float4 unpack(Packed p){return with4(xyz(p),__half2float(p.w));}
DEVICE v3 coord(unsigned i){return v3(float(i&63u),float((i>>6u)&63u),float(i>>12u));}
struct Neighbors{
    unsigned xp,xm,yp,ym,zp,zm;
    DEVICE explicit Neighbors(unsigned i){
        unsigned x=i&63u,y=(i>>6u)&63u,z=i>>12u;
        xp=x==63u?i:i+1u;xm=x?i-1u:i;
        yp=y==63u?i:i+64u;ym=y?i-64u:i;
        zp=z==63u?i:i+4096u;zm=z?i-4096u:i;
    }
};
DEVICE float4 adv(const Packed* data,v3 uv){
    v3 p=clamp3(uv*64.f-v3(.5f),0.f,63.f);
    unsigned x=unsigned(p.x),y=unsigned(p.y),z=unsigned(p.z);
    unsigned i=x+64u*y+4096u*z;
    unsigned dx=x<63u?1u:0u,dy=y<63u?64u:0u,dz=z<63u?4096u:0u;
    v3 f=p-v3(float(x),float(y),float(z));
    float4 a=f4lerp(unpack(data[i]),unpack(data[i+dx]),f.x);
    float4 b=f4lerp(unpack(data[i+dy]),unpack(data[i+dy+dx]),f.x);
    float4 c=f4lerp(unpack(data[i+dz]),unpack(data[i+dz+dx]),f.x);
    float4 d=f4lerp(unpack(data[i+dz+dy]),unpack(data[i+dz+dy+dx]),f.x);
    return f4lerp(f4lerp(a,b,f.y),f4lerp(c,d,f.y),f.z);
}
// Short, overlapping ribbons of burning material seed velocity and tracers.
// start.w is the release time, path.w the time spent emitting. Shape gives
// width, soot, heat and initial dilatation. No source persists as geometry.
struct Source {float4 start,path,shape;};
static __device__ __constant__ Source tracks[]={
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
DEVICE void feed(v3& v,float& expansion,float4& a,v3 p,v3 stir,Clock c){
    #pragma unroll 1
    for(unsigned i=c.mode*14u;i<c.mode*14u+14u;i++){
        Source src=tracks[i];
        float f=(c.t-src.start.w)/src.path.w;
        if(f<0.f||f>=1.f)continue;
        v3 d=p-from4(src.start)-from4(src.path)*(f*(1.71f-.71f*f));
        float w=src.shape.x*(.81f+.38f*f);
        float r2=dot(d,d)/(w*w);
        if(r2>3.9f)continue;
        float g=dot(stir,v3(.39f,-.25f,.31f));
        float q=expf(-r2*(1.02f+.46f*g))*(1.f-smooth(.70f,1.f,f));
        float add=sat(c.dt*176.f*q);
        a.x=blend(a.x,fmaxf(a.x,src.shape.y),add);
        a.y=blend(a.y,fmaxf(a.y,src.shape.z),add);
        a.z=fmaxf(a.z,add);
        // Carry signed soot loading with the gas, independent of heat.
        // Lean tongues of flame and darker fuel-rich folds exchange heat
        // while following the same velocity and expansion field.
        float segregation=.39f-.61f*src.shape.z+1.18f*g+.39f*dot(d,yzx(stir))/w;
        a.w=blend(a.w,fminf(1.f,fmaxf(-1.f,segregation)),add);
        v3 travel=from4(src.path)*((1.71f-1.42f*f)*.45f/src.path.w);
        v3 u=travel+src.shape.w*(d*17.6f+stir*2.35f);
        v=mix(v,u,add);
        expansion=fmaxf(expansion,src.shape.w*q*41.f);
    }
}
DEVICE float swirl(float a,float b,float t){
    return sinf(a+1.27f*cosf(b))+.47f*cosf(2.16f*b+2.3f*t);
}
DEVICE void advectCell(unsigned i,const Packed* v0,const Packed* s0,Packed* v1,Packed* s1,Clock c){
    v3 uv=(coord(i)+v3(.5f))*(1.f/64.f);
    v3 span=extent(c.mode),p=uv*span+lower(c.mode),inv=reciprocal(span);
    v3 mid=from4(adv(v0,uv-xyz(v0[i])*(.5f*c.dt)*inv));
    v3 prev=uv-mid*(c.dt*inv);
    v3 v=from4(adv(v0,prev));
    float4 a=adv(s0,prev);
    float expansion=0.f;
    a.w*=expf(-1.28f*c.dt);
    v3 k=p*v3(6.18f,6.51f,5.91f)+c.t*v3(-3.8f,1.91f,-4.63f);
    v3 stir(swirl(k.y,k.z,c.t),swirl(k.z,k.x,c.t),swirl(k.x,k.y,c.t));
    float hot=a.y;
    float wake=smooth(.003f,.42f,a.x);
    float lift=(c.mode?10.4f:7.72f)*hot+(c.mode?6.01f:2.96f)*a.z+1.37f*wake;
    v3 wind=c.mode?v3(.69f,-.21f,lift+1.89f):v3(1.67f,.13f,lift+.53f);
    v+=(wind+stir*(2.92f*wake+2.17f*hot))*c.dt;
    v*=expf(-c.dt*(1.17f+(c.mode?3.3f:4.7f)*expf(-c.t*5.1f)));
    a.x*=expf(-c.dt*(.39f+.55f*(1.f-wake)+.56f*c.t));
    a.y=fmaxf(0.f,a.y*expf(-c.dt*(3.92f+13.3f*smooth(.068f,.33f,c.t)+3.27f*(1.f-wake)))-c.dt*(.13f+.59f*c.t));
    a.z=fmaxf(hot*.82f,a.z*expf(-c.dt*.85f));
    if(c.t<.343f)feed(v,expansion,a,p,stir,c);
    v1[i]=pack(v,expansion);
    s1[i]=pack(from4(a),a.w);
}
DEVICE void curlCell(unsigned i,const Packed* v,Packed* flow,Clock c){
    Neighbors n(i);
    v3 r=32.f*reciprocal(extent(c.mode));
    v3 u=(xyz(v[n.xp])-xyz(v[n.xm]))*r.x;
    v3 w=(xyz(v[n.yp])-xyz(v[n.ym]))*r.y;
    v3 b=(xyz(v[n.zp])-xyz(v[n.zm]))*r.z;
    v3 omega(w.z-b.y,b.x-u.z,u.y-w.x);
    float div=u.x+w.y+b.z-__half2float(v[i].w);
    flow[i]=pack(omega,div);
}
DEVICE void relaxCell(unsigned i,const __half* p,const Packed* flow,__half* dest,Clock c){
    Neighbors n(i);
    v3 r=64.f*reciprocal(extent(c.mode));
    v3 k=r*r;
    v3 s(__half2float(p[n.xp])+__half2float(p[n.xm]),
         __half2float(p[n.yp])+__half2float(p[n.ym]),
         __half2float(p[n.zp])+__half2float(p[n.zm]));
    float projected=(dot(k,s)-__half2float(flow[i].w))/dot(k,v3(2.f));
    dest[i]=__float2half_rz(projected*.976f);
}
DEVICE float corrected(float a,float err){
    float cap=fminf(.35f*a,.057f);
    return sat(a+fminf(cap,fmaxf(-cap,err)));
}
DEVICE void projectCell(unsigned i,const Packed* v,const Packed* gas,const __half* p,const Packed* curl,
                        Packed* v0,Packed* s0,Clock c){
    Neighbors n(i);
    v3 inv=reciprocal(extent(c.mode)),r=32.f*inv;
    v3 grad=v3(__half2float(p[n.xp])-__half2float(p[n.xm]),
               __half2float(p[n.yp])-__half2float(p[n.ym]),
               __half2float(p[n.zp])-__half2float(p[n.zm]))*r;
    v3 slope=v3(magnitude(xyz(curl[n.xp]))-magnitude(xyz(curl[n.xm])),
                magnitude(xyz(curl[n.yp]))-magnitude(xyz(curl[n.ym])),
                magnitude(xyz(curl[n.zp]))-magnitude(xyz(curl[n.zm])))*r;
    v3 omega=xyz(curl[i]);
    v3 force=cross(slope/sqrtf(1.e-10f+dot(slope,slope)),omega);
    v3 vel=xyz(v[i])-grad+force*(c.dt*(.68f+.36f*expf(-3.f*c.t)));

    // In-place update only ever reads v0 and s0 at the writer's own index.
    // The limited reverse trace samples the separate predicted gas grid.
    v3 cell=coord(i),uv=(cell+v3(.5f))*(1.f/64.f);
    float4 a=unpack(gas[i]);
    float4 reverse=adv(gas,uv+xyz(v0[i])*(c.dt*inv));
    float fresh=sat(__half2float(v[i].w)*.061f);
    float strength=.414f*(1.f-fresh);
    v3 err=(xyz(s0[i])-from4(reverse))*strength;
    float adjust=(__half2float(s0[i].w)-reverse.w)*strength;
    float loading=fminf(1.f,fmaxf(-1.f,a.w+fminf(.067f,fmaxf(-.067f,adjust))));
    v3 q(corrected(a.x,err.x),corrected(a.y,err.y),corrected(a.z,err.z));
    float edge=fminf(fminf(cell.x,fminf(cell.y,cell.z)),63.f-vmax(cell));
    float fade=smooth(0.f,3.2f,edge);
    s0[i]=pack(q*fade,loading*fade);
    v0[i]=pack(clamp3(vel,-28.f,28.f),magnitude(omega));
}
DEVICE unsigned char unorm(float a){return static_cast<unsigned char>(__float2uint_rn(255.f*sat(a)));}
DEVICE void store(cudaSurfaceObject_t atlas,unsigned tile,unsigned x,unsigned y,unsigned z,float4 value){
    uchar4 rgba=make_uchar4(unorm(value.x),unorm(value.y),unorm(value.z),unorm(value.w));
    unsigned ox=(tile&7u)*64u,oy=((tile>>3u)&3u)*64u,oz=(tile>>5u)*64u;
    surf3Dwrite(rgba,atlas,int((x+ox)*sizeof(uchar4)),int(y+oy),int(z+oz));
}
DEVICE void noiseCell(unsigned i,cudaSurfaceObject_t atlas){
    unsigned x=i%34u,y=(i/34u)%34u,z=i/(34u*34u);
    unsigned key=((x-1u)&31u)+32u*(((y-1u)&31u)+32u*((z-1u)&31u));
    store(atlas,190u,x,y,z,make_float4(random(key),random(key+37223u),random(key+598472u),random(key+8244164u)));
}
DEVICE void exposeColumn(unsigned j,const Packed* v,const Packed* gas,cudaSurfaceObject_t atlas,Clock c){
    float path=0.f,step=extent(c.mode).z*4.82f/64.f;
    unsigned tile=c.frame+c.mode*ages;
    #pragma unroll 1
    for(int z=63;z>=0;--z){
        unsigned i=j+unsigned(z)*plane;
        float density=__half2float(gas[i].x),heat=__half2float(gas[i].y),w=__half2float(v[i].w);
        float tracer=sat(.411f+.433f*__half2float(gas[i].w)+.16f*w/(w+5.25f));
        float soot=density*(.41f+1.08f*tracer);
        float light=expf(-path-.5f*step*soot);
        float4 value=make_float4(sqrtf(density),heat*smooth(.03f,.54f,heat),light,tracer);
        store(atlas,tile,j&63u,j>>6u,unsigned(z),value);
        path+=step*soot;
    }
}

static __global__ void noiseKernel(cudaSurfaceObject_t atlas){
    unsigned i=blockDim.x*blockIdx.x+threadIdx.x;
    if(i<34u*34u*34u)noiseCell(i,atlas);
}
static __global__ void advectKernel(const Packed* v0,const Packed* s0,Packed* v1,Packed* s1,Clock c){
    advectCell(blockDim.x*blockIdx.x+threadIdx.x,v0,s0,v1,s1,c);
}
static __global__ void curlKernel(const Packed* v,Packed* flow,Clock c){
    curlCell(blockDim.x*blockIdx.x+threadIdx.x,v,flow,c);
}
static __global__ void relaxKernel(const __half* p,const Packed* flow,__half* dest,Clock c){
    relaxCell(blockDim.x*blockIdx.x+threadIdx.x,p,flow,dest,c);
}
static __global__ void projectKernel(const Packed* v,const Packed* gas,const __half* p,const Packed* curl,
                                     Packed* v0,Packed* s0,Clock c){
    projectCell(blockDim.x*blockIdx.x+threadIdx.x,v,gas,p,curl,v0,s0,c);
}
static __global__ void exposeKernel(const Packed* v,const Packed* gas,cudaSurfaceObject_t atlas,Clock c){
    exposeColumn(blockDim.x*blockIdx.x+threadIdx.x,v,gas,atlas,c);
}
inline void bake(cudaSurfaceObject_t atlas){
    constexpr unsigned threads=128,blocks=cells/threads;
    static_assert(cells%threads==0 && plane%threads==0,"Exact volume launches");
    Array<Packed> v0,v1,s0,s1,rot;
    Array<__half> p0,p1;
    v0.alloc(cells);s0.alloc(cells);v1.alloc(cells);s1.alloc(cells);rot.alloc(cells);
    p0.alloc(cells);p1.alloc(cells);
    noiseKernel<<<(34u*34u*34u+threads-1u)/threads,threads>>>(atlas);
    CUDA(cudaGetLastError());
    constexpr float dt=1.f/float((ages-1u)*substeps);
    for(unsigned mode=0;mode<2u;mode++){
        CUDA(cudaMemsetAsync(v0.p,0,cells*sizeof(Packed),0));
        CUDA(cudaMemsetAsync(s0.p,0,cells*sizeof(Packed),0));
        CUDA(cudaMemsetAsync(p0.p,0,cells*sizeof(__half),0));
        for(unsigned tick=0;tick<=(ages-1u)*substeps;tick++){
            Clock c{mode,tick/substeps,float(tick)*dt,dt};
            advectKernel<<<blocks,threads>>>(v0.p,s0.p,v1.p,s1.p,c);
            curlKernel<<<blocks,threads>>>(v1.p,rot.p,c);
            for(unsigned pair=0;pair<2u;pair++){
                relaxKernel<<<blocks,threads>>>(p0.p,rot.p,p1.p,c);
                relaxKernel<<<blocks,threads>>>(p1.p,rot.p,p0.p,c);
            }
            projectKernel<<<blocks,threads>>>(v1.p,s1.p,p0.p,rot.p,v0.p,s0.p,c);
            if(tick%substeps==0u)exposeKernel<<<plane/threads,threads>>>(v0.p,s0.p,atlas,c);
            CUDA(cudaGetLastError());
        }
    }
    CUDA(cudaStreamSynchronize(0));
}
} // namespace billow

// The atlas is immutable after init, so seeking to any exposure costs the
// same as stepping forward. The scratch grids and write surface die at bake.
class Smoke10 {
    cudaArray_t atlas_=nullptr;
    cudaArray_t pulse_=nullptr;
    cudaTextureObject_t pulseTexture_=0;
    void deck(const fs::path& home){
        fs::path local=home/"deckPulse10.rg8";
        auto file=fs::exists(local)?local:home/"meshtest"/"tracks"/"deckPulse10.rg8";
        if(!fs::is_regular_file(file))return;
        constexpr size_t nx=320,ny=544,nz=220;
        auto raw=load<std::uint16_t>(file,nx*ny*nz);
        auto ch=cudaCreateChannelDesc<uchar2>();
        auto extent=make_cudaExtent(nx,ny,nz);
        CUDA(cudaMalloc3DArray(&pulse_,&ch,extent));
        cudaMemcpy3DParms cp{};
        cp.srcPtr=make_cudaPitchedPtr(raw.data(),nx*sizeof(raw[0]),nx*sizeof(raw[0]),ny);
        cp.dstArray=pulse_;cp.extent=extent;cp.kind=cudaMemcpyHostToDevice;
        CUDA(cudaMemcpy3D(&cp));
        cudaResourceDesc r{};r.resType=cudaResourceTypeArray;r.res.array.array=pulse_;
        cudaTextureDesc t{};t.normalizedCoords=1;t.filterMode=cudaFilterModeLinear;
        t.readMode=cudaReadModeNormalizedFloat;
        t.addressMode[0]=t.addressMode[1]=t.addressMode[2]=cudaAddressModeClamp;
        CUDA(cudaCreateTextureObject(&pulseTexture_,&r,&t,nullptr));
    }
    cudaSurfaceObject_t writer_=0;
    cudaTextureObject_t texture_=0;
    void release() noexcept {
        if(pulseTexture_)cudaDestroyTextureObject(pulseTexture_);
        if(pulse_)cudaFreeArray(pulse_);
        pulseTexture_=0;pulse_=nullptr;
        if(texture_)cudaDestroyTextureObject(texture_);
        if(writer_)cudaDestroySurfaceObject(writer_);
        if(atlas_)cudaFreeArray(atlas_);
        texture_=0;writer_=0;atlas_=nullptr;
    }
public:
    Smoke10()=default;
    Smoke10(const Smoke10&)=delete;
    Smoke10& operator=(const Smoke10&)=delete;
    ~Smoke10(){release();}
    void init(const fs::path& home,bool field=true){
        if(texture_)return;
        try{
            cudaChannelFormatDesc fmt=cudaCreateChannelDesc<uchar4>();
            CUDA(cudaMalloc3DArray(&atlas_,&fmt,make_cudaExtent(512,256,384),cudaArraySurfaceLoadStore));
            cudaResourceDesc res{};
            res.resType=cudaResourceTypeArray;
            res.res.array.array=atlas_;
            CUDA(cudaCreateSurfaceObject(&writer_,&res));
            billow::bake(writer_);
            CUDA(cudaDestroySurfaceObject(writer_));
            writer_=0;
            cudaTextureDesc tex{};
            tex.filterMode=cudaFilterModeLinear;
            tex.normalizedCoords=0;
            tex.readMode=cudaReadModeNormalizedFloat;
            tex.addressMode[0]=tex.addressMode[1]=tex.addressMode[2]=cudaAddressModeClamp;
            CUDA(cudaCreateTextureObject(&texture_,&res,&tex,nullptr));
            if(field)deck(home);
        }catch(...){release();throw;}
    }
    DeviceSoot10 sample() const {return DeviceSoot10{texture_,pulseTexture_};}
};
} // namespace bw
