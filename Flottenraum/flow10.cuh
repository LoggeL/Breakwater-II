#pragma once
// Breakwater II. Local transport model for a sustained exhaust, in a nozzle
// frame. x,y use nozzle radii, z uses the nozzle's luminous length, dt seconds.
// The render and simulation modules share a small by-value texture handle.
// The CPU path is used only by the independent trilinear reference test.
#include <cmath>
#include <cstdint>
#include <type_traits>
#ifndef JETFLOW_CPU_TEST
#include <cuda_runtime.h>
#include <stdexcept>
#include <string>
#define JF10_INLINE __device__ __forceinline__
#else
#define JF10_INLINE inline
#endif

namespace jetflow {
#ifdef JETFLOW_CPU_TEST
struct float2 {float x,y;};
struct float4 {float x,y,z,w;};
#endif

namespace flow_detail {
#ifndef JETFLOW_TEST_GRID
constexpr int NX=64, NY=64, NZ=160;
#else
constexpr int NX=JETFLOW_TEST_GRID, NY=NX, NZ=NX*5/2;
#endif
constexpr int STEPS=120, WARM=192;
constexpr float BOX=8.f;
constexpr float HX=BOX/NX, HZ=1.f/NZ;
constexpr float HDX=NX/BOX;
constexpr float TAU_FLOW10=6.28318530718f;

JF10_INLINE float unit(float x) {return fminf(1.f,fmaxf(0.f,x));}
JF10_INLINE float gate(float a,float b,float x) {
    float q=unit((x-a)/(b-a));return q*q*(3.f-2.f*q);
}
JF10_INLINE float lerp1(float a,float b,float x) {return a+x*(b-a);}
struct Cell {float4 flow;float2 state;};
struct Point {float x,y,z;};
JF10_INLINE Point center(int i,int j,int k) {
    return {(i+.5f)*HX-4.f,(j+.5f)*HX-4.f,(k+.5f)*HZ};
}
JF10_INLINE Point trace(Point p,float4 v,float dt) {
    return {p.x-dt*v.x,p.y-dt*v.y,p.z-dt*v.z};
}
JF10_INLINE Cell initial(Point p) {
    const float r=sqrtf(p.x*p.x+p.y*p.y);
    const float u=1.f-gate(.6f,1.15f,r/(.95f+1.43f*p.z));
    return {{0.f,0.f,.168f+1.11f*u,0.f},{0.f,0.f}};
}

// A hot inlet with swirl and a rolling lip. All unsteadiness is continuous
// in time. Downstream state is transported from earlier steps, never reset
// from a time-varying cone shader.
JF10_INLINE Cell inlet(Point p,float t) {
    float x=p.x,y=p.y,rr=x*x+y*y,r=sqrtf(rr);
    float pulse=sinf(22.017f*t+.28f*sinf(9.86f*t));
    float whorl=(x*x-y*y)*sinf(13.71f*t)-2.f*x*y*cosf(13.71f*t);
    float flute=sinf(12.61f*x+8.127f*y+11.03f*t)*sinf(9.315f*x-7.12f*y-17.72f*t);
    float lip=.931f+.066f*pulse+.106f*whorl+.081f*flute;
    float jet=1.f-gate(lip-.172f,lip+.126f,r);
    float edge=4.f*jet*(1.f-jet);
    float v=.167f+1.099f*jet*(1.f+.044f*pulse+.053f*flute);
    float radial=jet*(2.92f+1.15f*flute)+edge*(1.72f*whorl);
    float twist=jet*(1.42f+.58f*sinf(12.23f*t));
    float vx=radial*x-twist*y+.255f*jet*sinf(17.39f*t);
    float vy=radial*y+twist*x+.281f*jet*cosf(14.86f*t);
    float den=jet*(.881f+.072f*flute+.046f*pulse);
    float heat=gate(.02f,.613f,jet)*(.927f+.041f*flute+.029f*pulse);
    return {{vx,vy,v,.34f*flute+.32f*whorl+.51f*pulse},{den,heat}};
}

// Reduced jet equations. The vector field is convected by its own midpoint
// trajectory. The external pressure closure launches a damped expansion and
// compression train. Entrainment slows the mixing layer while the inlet
// carries disturbances into it. The two transported scalar channels decay
// at different rates. This is an optical plume model, not an engine solver.
template<class Read>
JF10_INLINE Cell march(const Read& old,Point p,float t,float dt) {
    const float x=p.x,y=p.y,z=p.z;
    const float r2=x*x+y*y;
    if(r2>=15.92f) return {{0.f,0.f,.168f,0.f},{0.f,0.f}};
    const float4 local=old.velocity(p);
    const float4 mid=old.velocity(trace(p,local,.5f*dt));
    const Point origin=trace(p,mid,dt);
    if(z<HZ || origin.z<=0.f) return inlet(p,t);
    const float4 v=old.velocity(origin);
    const float2 s=old.mass(origin);
    float r=sqrtf(r2);
    float invR=1.f/(.927f+1.72f*z);
    float radial=r*invR;
    float edge=gate(.33f,.92f,radial)*(1.f-gate(1.05f,1.54f,radial));
    float active=1.f-gate(.6f,1.29f,radial);
    float carrying=gate(.01f,.55f,s.x);
    float jet=.50f*active+.50f*carrying;
    float hot=gate(.05f,.52f,s.y);
    float knot=TAU_FLOW10*(5.38f*z+1.04f*z*z)+.157f*sinf(11.62f*t);
    float cycle=expf(-2.82f*z);
    float pressure=(.74f*cosf(knot-2.81f*radial*radial)+.26f*cosf(knot+3.57f*radial))*cycle;
    float vz=.166f+jet*(1.09f-.316f*z+.151f*pressure+.081f*v.w);
    // A rotating shear instability is driven by opposing, cross-stream
    // eddies. Carry a signed roll amplitude in the fourth velocity channel.
    float fold=47.31f*z-17.81f*t+1.318f*sinf(2.42f*y-3.54f*x+6.84f*t);
    float wave=sinf(fold+4.91f*radial);
    float curl=sinf(3.96f*y+32.17f*z-9.83f*t)+.43f*sinf(9.67f*y-52.3f*z+24.31f*t);
    float curlY=cosf(4.53f*x-29.33f*z+12.69f*t)+.48f*sinf(10.21f*x+59.03f*z-23.9f*t);
    float turn=lerp1(v.w,.74f*wave+.34f*(curl-curlY),dt*(1.22f+edge*8.15f));
    float spread=2.26f*(.67f+.33f*vz)+9.81f*pressure+edge*(3.46f*wave+1.22f*turn);
    float radialSpeed=(.18f+.82f*jet)*spread*invR-.518f*edge*(1.f-carrying);
    float twist=(1.03f*jet+.81f*edge*wave)*invR;
    float mixing=.382f*jet+edge*(1.65f+2.42f*z);
    float bendX=.64f*jet*(1.02f*sinf(9.7f*t-13.2f*z)+1.08f*cosf(20.3f*t-29.5f*z));
    float bendY=.64f*jet*(1.07f*cosf(10.3f*t-12.4f*z)+1.11f*sinf(18.9f*t-24.7f*z));
    float ax=x*radialSpeed-y*twist+mixing*curl+bendX;
    float ay=y*radialSpeed+x*twist+mixing*curlY+.41f*s.y*z+bendY;
    vz+=.128f*edge*wave;
    float blend=1.f-expf(-dt*(27.f+19.f*cycle));
    float4 flow={lerp1(v.x,ax,blend),lerp1(v.y,ay,blend),
                 fminf(1.64f,fmaxf(.098f,lerp1(v.z,vz,blend))),turn};
    // Compression heats and brightens a cell. Ingestion of cold fluid
    // causes irreversible cooling, strongest at the edge and in the wake.
    float dil=1.f-.53f*carrying-.47f*hot;
    float extinction=.51f+1.22f*z+1.19f*dil+16.45f*pressure-1.82f*turn;
    float cooling=.53f+2.59f*z*z+4.34f*gate(.5f,.95f,z)+1.38f*dil+11.35f*pressure-1.23f*turn;
    float bleed=1.f-gate(3.42f,3.98f,r);
    float2 q={unit(s.x*expf(-dt*extinction))*bleed,unit(s.y*expf(-dt*cooling))*bleed};
    return {flow,q};
}

// A small periodic table models unresolved eddies at the optical sampling
// scale. Each band is carried axially at a different speed. It perturbs
// the sample position and concentration: an empty sample never emits.
constexpr int SUB=32;
JF10_INLINE unsigned hash32(unsigned x) {
    x^=x>>16; x*=0x85ebca6bu; x^=x>>13; x*=0xc2b2ae35u; return x^(x>>16);
}
JF10_INLINE float unitHash(unsigned x) {
    return static_cast<float>(hash32(x)>>8)*(1.f/8388608.f)-1.f;
}
JF10_INLINE float4 eddyAt(int x,int y,int z) {
    unsigned code=static_cast<unsigned>((z*SUB+y)*SUB+x);
    return {unitHash(code),unitHash(code+0x831519abu),unitHash(code+0x326ae671u),unitHash(code+0xe61a5395u)};
}

// Sample several distinguishable nozzles from one volume. A deterministic
// orthogonal transform mirrors some instances. The smooth axial phase shift
// is zero at the inlet and tip and has positive derivative throughout.
template<class Read>
JF10_INLINE float2 instance(const Read& src,float x,float y,float z,int seed) {
    if(z<0.f || z>=1.f || x*x+y*y>=16.f) return {0.f,0.f};
    unsigned h=static_cast<unsigned>(seed)*0x9e3779b9u+0xb5297a4du;
    h=(h^(h>>16))*0x68e31da5u;
    h^=h>>15;
    float a=static_cast<float>(h&1023u)-511.5f;
    float b=static_cast<float>((h>>10)&1023u)-511.5f;
    float inv=1.f/sqrtf(a*a+b*b);
    a*=inv;b*=inv;
    float phase=static_cast<float>((h>>20)&255u)*(1.f/255.f)-.5f;
    float moved=z+.465f*phase*z*(1.f-z);
    if(h&0x80000000u)x=-x;
    Point lookup={x*a-y*b,x*b+y*a,moved};
    float volume=1.f,heat=1.f;
#ifndef JETFLOW_SKIP_EDDIES
    const float advtime=src.time;
    const float xx=lookup.x,yy=lookup.y;
    const float4 large=src.residue({2.71f*xx+.56f*yy+21.f*phase,
                      2.71f*yy-.56f*xx+16.3f*a,20.36f*moved-6.82f*advtime+13.3f*b});
    const float4 fineBand=src.residue({8.91f*xx+4.73f*yy+1.07f*large.y+19.2f*b,
                         8.91f*yy-4.73f*xx+.93f*large.z+22.1f*phase,
                         63.18f*moved-12.61f*advtime+11.7f*a+1.63f*large.w});
    const float amplitude=gate(0.f,.107f,z)*(.164f+.43f*z);
    lookup.x+=amplitude*(large.x+.56f*fineBand.x);
    lookup.y+=amplitude*(large.y+.56f*fineBand.y);
    lookup.z+=.071f*amplitude*(large.z+.42f*fineBand.z)*(1.f-z);
    volume+=amplitude*(.651f*large.w+.389f*fineBand.w);
    heat+=amplitude*(.261f*large.w+.156f*fineBand.w);
#endif
    float2 s=src.mass(lookup);
    float trail=1.f-gate(.81f,1.f,z);
    return {unit(s.x*trail*volume),unit(s.y*trail*heat)};
}
} // namespace flow_detail

#ifndef JETFLOW_CPU_TEST
namespace flow_detail {
inline void check(cudaError_t result,const char* call) {
    if(result!=cudaSuccess) throw std::runtime_error(std::string("jetflow ")+call+": "+cudaGetErrorString(result));
}
struct Volume {
    cudaTextureObject_t vel,gas;
    __device__ __forceinline__ float4 velocity(Point p) const {
        return tex3D<float4>(vel,(p.x+4.f)*HDX,(p.y+4.f)*HDX,p.z*NZ);
    }
    __device__ __forceinline__ float2 mass(Point p) const {
        return tex3D<float2>(gas,(p.x+4.f)*HDX,(p.y+4.f)*HDX,p.z*NZ);
    }
};
struct Optical {
    cudaTextureObject_t gas,sub;
    float time;
    __device__ __forceinline__ float2 mass(Point p) const {
        return tex3D<float2>(gas,(p.x+4.f)*HDX,(p.y+4.f)*HDX,p.z*NZ);
    }
    __device__ __forceinline__ float4 residue(Point p) const {
        return tex3D<float4>(sub,p.x/SUB,p.y/SUB,p.z/SUB);
    }
};
struct Write {
    cudaSurfaceObject_t vel,gas;
    __device__ __forceinline__ void put(int i,int j,int k,Cell c) const {
        surf3Dwrite(c.flow,vel,i*(int)sizeof(float4),j,k);
        surf3Dwrite(c.state,gas,i*(int)sizeof(float2),j,k);
    }
};
struct Storage {
    cudaArray_t array=nullptr;
    cudaTextureObject_t texture=0;
    cudaSurfaceObject_t surface=0;
    template<class T> void create(bool tile=false) {
        cudaChannelFormatDesc channel=cudaCreateChannelDesc<T>();
        check(cudaMalloc3DArray(&array,&channel,tile?make_cudaExtent(SUB,SUB,SUB):make_cudaExtent(NX,NY,NZ),cudaArraySurfaceLoadStore),"allocate");
        cudaResourceDesc r={};
        r.resType=cudaResourceTypeArray;
        r.res.array.array=array;
        cudaTextureDesc t={};
        t.addressMode[0]=t.addressMode[1]=t.addressMode[2]=tile?cudaAddressModeWrap:cudaAddressModeClamp;
        t.filterMode=cudaFilterModeLinear;
        t.readMode=cudaReadModeElementType;
        t.normalizedCoords=tile?1:0;
        check(cudaCreateTextureObject(&texture,&r,&t,nullptr),"texture");
        check(cudaCreateSurfaceObject(&surface,&r),"surface");
    }
    void release() {
        if(surface) cudaDestroySurfaceObject(surface);
        if(texture) cudaDestroyTextureObject(texture);
        if(array) cudaFreeArray(array);
        texture=0;surface=0;array=nullptr;
    }
};
struct State {
    Storage motion,mass;
    void create() {motion.create<float4>();mass.create<float2>();}
    Write write() const {return {motion.surface,mass.surface};}
    Volume read() const {return {motion.texture,mass.texture};}
    void release() {motion.release();mass.release();}
};
static __global__ void buildEddies(cudaSurfaceObject_t dest) {
    int i=blockDim.x*blockIdx.x+threadIdx.x;
    int j=blockDim.y*blockIdx.y+threadIdx.y;
    int k=blockDim.z*blockIdx.z+threadIdx.z;
    if(i<SUB && j<SUB && k<SUB) surf3Dwrite(eddyAt(i,j,k),dest,i*(int)sizeof(float4),j,k);
}
static __global__ void clearGrid(Write out) {
    int i=blockDim.x*blockIdx.x+threadIdx.x;
    int j=blockDim.y*blockIdx.y+threadIdx.y;
    int k=blockDim.z*blockIdx.z+threadIdx.z;
    if(i<NX && j<NY && k<NZ) out.put(i,j,k,initial(center(i,j,k)));
}
static __global__ void updateGrid(Volume old,Write out,float t,float dt) {
    int i=blockDim.x*blockIdx.x+threadIdx.x;
    int j=blockDim.y*blockIdx.y+threadIdx.y;
    int k=blockDim.z*blockIdx.z+threadIdx.z;
    if(i<NX && j<NY && k<NZ) out.put(i,j,k,march(old,center(i,j,k),t,dt));
}
} // namespace flow_detail

struct Field {
    cudaTextureObject_t gas,sub;
    float time;
    __device__ __forceinline__ float2 sample(float x,float y,float z,int seed) const {
        if(!gas) return {0.f,0.f};
        return flow_detail::instance(flow_detail::Optical{gas,sub,time},x,y,z,seed);
    }
};
static_assert(std::is_trivially_copyable<Field>::value && sizeof(Field)<128,"field kernel argument");

struct Solver {
    Solver()=default;
    Solver(const Solver&)=delete;
    Solver& operator=(const Solver&)=delete;
    ~Solver() {free();}
    void init(double startSeconds=0.) {
        if(slots[0].mass.array) free();
        try {
            slots[0].create();slots[1].create();
            eddies.create<float4>(true);
            constexpr int n=flow_detail::SUB;
            flow_detail::buildEddies<<<dim3((n+7)/8,(n+7)/8,(n+3)/4),threads()>>>(eddies.surface);
            flow_detail::check(cudaGetLastError(),"microstructure");
            active=0;
            flow_detail::clearGrid<<<blocks(),threads()>>>(slots[0].write());
            flow_detail::check(cudaGetLastError(),"clear");
            seconds=startSeconds-static_cast<double>(flow_detail::WARM)/flow_detail::STEPS;
            for(int i=0;i<flow_detail::WARM;++i) step(1./flow_detail::STEPS);
            seconds=startSeconds;
        } catch(...) {free();throw;}
    }
    // All launches use the default stream. Retrieve field() anew after each
    // advance(), since the backing textures are exchanged at each substep.
    void advance(float dt) {
        if(!slots[0].mass.array) throw std::logic_error("jetflow init required");
        if(!(dt>=0.f && dt<=60.f)) throw std::invalid_argument("jetflow invalid dt");
        if(dt==0.f)return;
        int n=(int)std::ceil(static_cast<double>(dt)*flow_detail::STEPS-1.e-5);
        if(n<1)n=1;
        double h=static_cast<double>(dt)/n;
        for(int i=0;i<n;++i) step(h);
    }
    Field field() const {return {slots[active].mass.texture,eddies.texture,static_cast<float>(seconds)};}
    void free() noexcept {
        if(slots[0].motion.array || slots[1].motion.array) {
            cudaStreamSynchronize(0);
            slots[0].release();slots[1].release();eddies.release();
        }
        active=0;
    }
private:
    flow_detail::State slots[2]{};
    flow_detail::Storage eddies{};
    int active=0;
    double seconds=0.;
    static dim3 threads(){return dim3(8,8,4);}
    static dim3 blocks(){return dim3((flow_detail::NX+7)/8,(flow_detail::NY+7)/8,(flow_detail::NZ+3)/4);}
    void step(double dt) {
        seconds+=dt;
        flow_detail::updateGrid<<<blocks(),threads()>>>(slots[active].read(),slots[1-active].write(),(float)seconds,(float)dt);
        flow_detail::check(cudaGetLastError(),"advance");
        active=1-active;
    }
};
#endif
} // namespace jetflow
#undef JF10_INLINE
