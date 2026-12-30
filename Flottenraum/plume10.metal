#ifndef BREAKWATER10_PLUME
#define BREAKWATER10_PLUME
#include <metal_stdlib>
using namespace metal;

// Same grid, inlet, integration and cooling law as flow10.cuh. The last
// 36 slices of each gas texture hold a wrapped eddy tile and draw time.
// Neither the tile nor the clock participates in numerical advection.
namespace bwPlume10 {
constant float TAU_FLOW10=6.28318530718f;
constant uint NX=64u, NY=64u, NZ=160u, DEPTH=196u, SUB=32u;
constant float dt=1.f/120.f;
constexpr sampler trilinear(coord::normalized, address::clamp_to_edge, filter::linear);
struct Cell {float4 flow;float2 state;};
inline float unit(float x) {return clamp(x,0.f,1.f);}
inline float gate(float a,float b,float x) {
    float q=unit((x-a)/(b-a));return q*q*(3.f-2.f*q);
}
inline float lerp1(float a,float b,float x) {return a+x*(b-a);}
inline float3 position(uint3 i) {
    return (float3(i)+.5f)*float3(.125f,.125f,1.f/NZ)-float3(4.f,4.f,0.f);
}
inline float4 speedAt(texture3d<float> t,float3 pos) {
    return t.sample(trilinear,float3(pos.xy*.125f+.5f,pos.z),level(0.f));
}
inline float2 gasAt(texture3d<float> t,float3 pos) {
    float uv=min(pos.z*float(NZ),float(NZ)-.5f)/float(DEPTH);
    return t.sample(trilinear,float3(pos.xy*.125f+.5f,uv),level(0.f)).xy;
}
inline float4 residue(texture3d<float> t,float3 pos) {
    // CUDA wraps the table independently on each axis. Duplicate borders
    // preserve that interpolation in a larger clamp-to-edge volume.
    const float3 p=fract(pos*(1.f/float(SUB)))*float(SUB)+float3(1.f,1.f,float(NZ)+1.f);
    return t.sample(trilinear,p/float3(float(NX),float(NY),float(DEPTH)),level(0.f));
}
inline float jetTime(texture3d<float> t) {
    const float2 part=t.read(uint3(0,0,DEPTH-1)).xy;
    return part.x+part.y;
}
// A hot inlet with swirl and a rolling lip. All unsteadiness is continuous
// in time. Downstream state is transported from earlier steps, never reset
// from a time-varying cone shader.
inline Cell inlet(float3 p,float t) {
    float x=p.x,y=p.y,rr=x*x+y*y,r=sqrt(rr);
    float pulse=sin(22.017f*t+.28f*sin(9.86f*t));
    float whorl=(x*x-y*y)*sin(13.71f*t)-2.f*x*y*cos(13.71f*t);
    float flute=sin(12.61f*x+8.127f*y+11.03f*t)*sin(9.315f*x-7.12f*y-17.72f*t);
    float lip=.931f+.066f*pulse+.106f*whorl+.081f*flute;
    float jet=1.f-gate(lip-.172f,lip+.126f,r);
    float edge=4.f*jet*(1.f-jet);
    float v=.167f+1.099f*jet*(1.f+.044f*pulse+.053f*flute);
    float radial=jet*(2.92f+1.15f*flute)+edge*(1.72f*whorl);
    float twist=jet*(1.42f+.58f*sin(12.23f*t));
    float vx=radial*x-twist*y+.255f*jet*sin(17.39f*t);
    float vy=radial*y+twist*x+.281f*jet*cos(14.86f*t);
    float den=jet*(.881f+.072f*flute+.046f*pulse);
    float heat=gate(.02f,.613f,jet)*(.927f+.041f*flute+.029f*pulse);
    return {float4(vx,vy,v,.34f*flute+.32f*whorl+.51f*pulse),float2(den,heat)};
}


inline Cell stepCell(texture3d<float> velocity,texture3d<float> gas,uint3 gid,float t) {
    float3 p=position(gid);
    const float x=p.x,y=p.y,z=p.z;
    const float r2=x*x+y*y;
    if(r2>=15.92f) return {float4(0.f,0.f,.168f,0.f),float2(0.f)};
    const float3 speed=velocity.read(gid).xyz;
    const float3 mid=speedAt(velocity,p-speed*(.5f*dt)).xyz;
    const float3 origin=p-mid*dt;
    if(gid.z==0u || origin.z<=0.f) return inlet(p,t);
    const float4 v=speedAt(velocity,origin);
    const float2 s=gasAt(gas,origin);
    float r=sqrt(r2);
    float invR=1.f/(.927f+1.72f*z);
    float radial=r*invR;
    float edge=gate(.33f,.92f,radial)*(1.f-gate(1.05f,1.54f,radial));
    float active=1.f-gate(.6f,1.29f,radial);
    float carrying=gate(.01f,.55f,s.x);
    float jet=.50f*active+.50f*carrying;
    float hot=gate(.05f,.52f,s.y);
    float knot=TAU_FLOW10*(5.38f*z+1.04f*z*z)+.157f*sin(11.62f*t);
    float cycle=exp(-2.82f*z);
    float pressure=(.74f*cos(knot-2.81f*radial*radial)+.26f*cos(knot+3.57f*radial))*cycle;
    float vz=.166f+jet*(1.09f-.316f*z+.151f*pressure+.081f*v.w);
    // A rotating shear instability is driven by opposing, cross-stream
    // eddies. Carry a signed roll amplitude in the fourth velocity channel.
    float fold=47.31f*z-17.81f*t+1.318f*sin(2.42f*y-3.54f*x+6.84f*t);
    float wave=sin(fold+4.91f*radial);
    float curl=sin(3.96f*y+32.17f*z-9.83f*t)+.43f*sin(9.67f*y-52.3f*z+24.31f*t);
    float curlY=cos(4.53f*x-29.33f*z+12.69f*t)+.48f*sin(10.21f*x+59.03f*z-23.9f*t);
    float turn=lerp1(v.w,.74f*wave+.34f*(curl-curlY),dt*(1.22f+edge*8.15f));
    float spread=2.26f*(.67f+.33f*vz)+9.81f*pressure+edge*(3.46f*wave+1.22f*turn);
    float radialSpeed=(.18f+.82f*jet)*spread*invR-.518f*edge*(1.f-carrying);
    float twist=(1.03f*jet+.81f*edge*wave)*invR;
    float mixing=.382f*jet+edge*(1.65f+2.42f*z);
    float bendX=.64f*jet*(1.02f*sin(9.7f*t-13.2f*z)+1.08f*cos(20.3f*t-29.5f*z));
    float bendY=.64f*jet*(1.07f*cos(10.3f*t-12.4f*z)+1.11f*sin(18.9f*t-24.7f*z));
    float ax=x*radialSpeed-y*twist+mixing*curl+bendX;
    float ay=y*radialSpeed+x*twist+mixing*curlY+.41f*s.y*z+bendY;
    vz+=.128f*edge*wave;
    float blend=1.f-exp(-dt*(27.f+19.f*cycle));
    float4 flow=float4(lerp1(v.x,ax,blend),lerp1(v.y,ay,blend),
                 fmin(1.64f,fmax(.098f,lerp1(v.z,vz,blend))),turn);
    // Compression heats and brightens a cell. Ingestion of cold fluid
    // causes irreversible cooling, strongest at the edge and in the wake.
    float dil=1.f-.53f*carrying-.47f*hot;
    float extinction=.51f+1.22f*z+1.19f*dil+16.45f*pressure-1.82f*turn;
    float cooling=.53f+2.59f*z*z+4.34f*gate(.5f,.95f,z)+1.38f*dil+11.35f*pressure-1.23f*turn;
    float bleed=1.f-gate(3.42f,3.98f,r);
    float2 q=float2(unit(s.x*exp(-dt*extinction))*bleed,unit(s.y*exp(-dt*cooling))*bleed);
    return {flow,q};
}

inline unsigned hash32(unsigned x) {
    x^=x>>16; x*=0x85ebca6bu; x^=x>>13; x*=0xc2b2ae35u; return x^(x>>16);
}
inline float unitHash(unsigned x) {
    return static_cast<float>(hash32(x)>>8)*(1.f/8388608.f)-1.f;
}
inline float4 eddyAt(int x,int y,int z) {
    unsigned code=static_cast<unsigned>((z*SUB+y)*SUB+x);
    return float4(unitHash(code),unitHash(code+0x831519abu),unitHash(code+0x326ae671u),unitHash(code+0xe61a5395u));
}


inline float2 samplePlume(texture3d<float> t,float x,float y,float z,uint seed) {
    if(z<0.f || z>=1.f || x*x+y*y>=16.f) return float2(0.f);
    unsigned h=static_cast<unsigned>(seed)*0x9e3779b9u+0xb5297a4du;
    h=(h^(h>>16))*0x68e31da5u;
    h^=h>>15;
    float a=static_cast<float>(h&1023u)-511.5f;
    float b=static_cast<float>((h>>10)&1023u)-511.5f;
    float inv=1.f/sqrt(a*a+b*b);
    a*=inv;b*=inv;
    float phase=static_cast<float>((h>>20)&255u)*(1.f/255.f)-.5f;
    float moved=z+.465f*phase*z*(1.f-z);
    if(h&0x80000000u)x=-x;
    float3 lookup=float3(x*a-y*b,x*b+y*a,moved);
    float volume=1.f,heat=1.f;
#ifndef JETFLOW_SKIP_EDDIES
    const float advtime=jetTime(t);
    const float xx=lookup.x,yy=lookup.y;
    const float4 large=residue(t,float3(2.71f*xx+.56f*yy+21.f*phase,
                      2.71f*yy-.56f*xx+16.3f*a,20.36f*moved-6.82f*advtime+13.3f*b));
    const float4 fineBand=residue(t,float3(8.91f*xx+4.73f*yy+1.07f*large.y+19.2f*b,
                         8.91f*yy-4.73f*xx+.93f*large.z+22.1f*phase,
                         63.18f*moved-12.61f*advtime+11.7f*a+1.63f*large.w));
    const float amplitude=gate(0.f,.107f,z)*(.164f+.43f*z);
    lookup.x+=amplitude*(large.x+.56f*fineBand.x);
    lookup.y+=amplitude*(large.y+.56f*fineBand.y);
    lookup.z+=.071f*amplitude*(large.z+.42f*fineBand.z)*(1.f-z);
    volume+=amplitude*(.651f*large.w+.389f*fineBand.w);
    heat+=amplitude*(.261f*large.w+.156f*fineBand.w);
#endif
    float2 s=gasAt(t,lookup);
    float trail=1.f-gate(.81f,1.f,z);
    return float2(unit(s.x*trail*volume),unit(s.y*trail*heat));
}

} // namespace bwPlume10

// Public sampling function. x/y in nozzle radii, z from the inlet to the tip.
inline float2 jetSample(texture3d<float> t,float x,float y,float z,uint seed) {
    return bwPlume10::samplePlume(t,x,y,z,seed);
}

kernel void plume10Reset(texture3d<float,access::write> motion [[texture(0)]],
                         texture3d<float,access::write> gasA [[texture(1)]],
                         texture3d<float,access::write> gasB [[texture(2)]],
                         uint3 gid [[thread_position_in_grid]]) {
    using namespace bwPlume10;
    if(gid.x>=NX || gid.y>=NY || gid.z>=DEPTH)return;
    if(gid.z<NZ) {
        float3 p=position(gid);
        float u=1.f-gate(.6f,1.15f,length(p.xy)/(.95f+1.43f*p.z));
        motion.write(float4(0.f,0.f,.168f+1.11f*u,0.f),gid);
        gasA.write(float4(0.f),gid);
    } else if(gid.x<SUB+2u && gid.y<SUB+2u && gid.z<NZ+SUB+2u) {
        uint3 p=(gid-uint3(1u,1u,NZ+1u))&(SUB-1u);
        float4 val=eddyAt(p.x,p.y,p.z);
        gasA.write(val,gid);
        gasB.write(val,gid);
    }
}
kernel void plume10Advance(texture3d<float> velocity [[texture(0)]],
                           texture3d<float> gas [[texture(1)]],
                           texture3d<float,access::write> newVelocity [[texture(2)]],
                           texture3d<float,access::write> newGas [[texture(3)]],
                           constant float& t [[buffer(0)]],
                           uint3 gid [[thread_position_in_grid]]) {
    using namespace bwPlume10;
    if(gid.x>=NX || gid.y>=NY || gid.z>=NZ)return;
    Cell cell=stepCell(velocity,gas,gid,t);
    newVelocity.write(cell.flow,gid);
    newGas.write(float4(cell.state,0.f,0.f),gid);
    if(all(gid==0u)) newGas.write(float4(floor(t),fract(t),0.f,0.f),uint3(0,0,DEPTH-1));
}
#endif
