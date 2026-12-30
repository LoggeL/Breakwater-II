#pragma once
// Breakwater GPU. Per-exposure, solid mesh visibility on CUDA.
// Homogeneous edge functions give perspective-correct object weights. This
// also handles a triangle straddling the eye without exploding its bounds.
#include <cuda_runtime.h>
#include <cmath>
#include <stdexcept>
#include <cstdint>
#include <limits>
#include <string>
namespace bw {
using u32=unsigned int;
using u64=unsigned long long;
inline void check(cudaError_t v,const char* op){
    if(v!=cudaSuccess)throw std::runtime_error(std::string(op)+": "+cudaGetErrorString(v));
}
#define CUDA(x) ::bw::check((x),#x)
#define DEVICE __device__ __forceinline__
#define HD __host__ __device__ __forceinline__
constexpr float PI=3.14159265358979323846f;
struct v3{
    float x,y,z;
    HD v3():x(0),y(0),z(0){}
    HD explicit v3(float a):x(a),y(a),z(a){}
    HD v3(float a,float b,float c):x(a),y(b),z(c){}
    HD v3 operator-()const{return v3(-x,-y,-z);}
    HD v3 operator+(const v3& b)const{return v3(x+b.x,y+b.y,z+b.z);}
    HD v3 operator-(const v3& b)const{return v3(x-b.x,y-b.y,z-b.z);}
    HD v3 operator*(const v3& b)const{return v3(x*b.x,y*b.y,z*b.z);}
    HD v3 operator*(float s)const{return v3(x*s,y*s,z*s);}
    HD v3 operator/(float s)const{return *this*(1.f/s);}
    HD v3& operator+=(v3 b){x+=b.x;y+=b.y;z+=b.z;return *this;}
    HD v3& operator*=(float s){x*=s;y*=s;z*=s;return *this;}
};
HD v3 operator*(float t,v3 a){return a*t;}
HD float dot(v3 a,v3 b){return a.x*b.x+a.y*b.y+a.z*b.z;}
HD v3 cross(v3 a,v3 b){return v3(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x);}
HD v3 unit(v3 a){float q=dot(a,a);return a/sqrtf(fmaxf(q,1.e-20f));}
HD v3 mix(v3 a,v3 b,float t){return a+(b-a)*t;}
HD float blend(float a,float b,float t){return a+(b-a)*t;}
HD float sat(float a){return fmaxf(0.f,fminf(1.f,a));}
HD float smooth(float a,float b,float v){float t=sat((v-a)/(b-a));return t*t*(3-2*t);}
HD float sq(float x){return x*x;}
HD float pow5(float x){return sq(sq(x))*x;}
HD float lum(v3 a){return dot(a,v3(.2126f,.7152f,.0722f));}
HD float vmax(v3 a){return fmaxf(a.x,fmaxf(a.y,a.z));}
HD v3 clamp3(v3 v,float a,float b){return v3(fminf(b,fmaxf(a,v.x)),fminf(b,fmaxf(a,v.y)),fminf(b,fmaxf(a,v.z)));}
HD v3 from4(float4 a){return v3(a.x,a.y,a.z);}
HD float4 with4(v3 a,float d){return make_float4(a.x,a.y,a.z,d);}
struct Vertex{v3 p,n;float u,v;};
struct Pose{
    float4 a,b,c;
    HD v3 dir(v3 p)const{return v3(dot(from4(a),p),dot(from4(b),p),dot(from4(c),p));}
    HD v3 point(v3 p)const{return dir(p)+v3(a.w,b.w,c.w);}
};
struct Camera{v3 eye,right,up,gaze;float focal,x,y,shutter;};
struct Engine{v3 p;float r;v3 d;float len;v3 u;float gain,blue,lift,jet,id;};
struct Material{v3 col;float metal;v3 emission;float rough;v3 tint;float layer,rm,mm,nm,glass;};
struct Sun{v3 d;float power;v3 color;float sky;float rotation,exposure,mist,range,haze;v3 ambient;};
struct Config{int nv,nt,nb,nf,nm,ne,sw,sh,aw,nl,nmips,version;};
static_assert(sizeof(Vertex)==32 && sizeof(Pose)==48 && sizeof(Engine)==64 && sizeof(Camera)==64 && sizeof(Material)==64 && sizeof(Sun)==64,"Metadata layout");
struct Scene{
    const Vertex *verts;
    const u32* object;
    const uint4* tri;
    const Pose* poses;
    const Material* mat;
    const Engine* gas;
    Config cfg;
    Sun sun;
    cudaTextureObject_t env;
    const uint2* tiles;
};
struct View{
    v3 eye,r,u,d;
    float focal,cx,cy,nearz;
    int width,height;
    bool ortho;
    HD float4 project(v3 world)const{
        v3 v=world-eye;
        float z=dot(d,v),w=ortho?1.f:z;
        return make_float4(cx*w+focal*dot(r,v),cy*w-focal*dot(u,v),z,w);
    }
    HD v3 ray(float x,float y)const{return d+r*((x-cx)/focal)-u*((y-cy)/focal);}
};
struct Job{u32 id,xy;};
struct Pass{
    View cam;
    u64* z;
    float4* corners;
    Job* jobs;
    u32* count;
    u32 maxCount;
    float4 localSun{}; // local eye xyz, visibility weight during overlap
};
// The local map occupies the second half of the same depth allocation.
// Use the identical projection for the host draw and the device lookups.
HD Pass deckLight10(Pass p){
    p.cam.eye=from4(p.localSun);
    p.cam.focal=1.f/(405.f/p.cam.width);
    p.z+=size_t(p.cam.width)*p.cam.height;
    return p;
}
HD float depth(u64 key){
#ifdef __CUDA_ARCH__
    return key==~0ull?1.e25f:__uint_as_float(u32(key>>32));
#else
    union {u32 b;float f;} x; x.b=u32(key>>32);return key==~0ull?1.e25f:x.f;
#endif
}
template<bool Cull> __global__ void transform(const Scene s,Pass p,const u32* pages){
    if constexpr(Cull)if(!pages[blockIdx.x])return;
    int i=blockDim.x*blockIdx.x+threadIdx.x;
    if(i<s.cfg.nv)p.corners[i]=p.cam.project(s.poses[s.object[i]].point(s.verts[i].p));
}
struct Triangle{
    float4 a,b,c;
    DEVICE Triangle(const Scene& scene,const Pass& pass,int i){
        uint4 tri=scene.tri[i];a=pass.corners[tri.x];b=pass.corners[tri.y];c=pass.corners[tri.z];
    }
    // Linear edge functions in homogeneous space. Reciprocal w cancels.
    DEVICE v3 coefficients(float x,float y)const{
        float ax=a.x-a.w*x,ay=a.y-a.w*y,bx=b.x-b.w*x,by=b.y-b.w*y,cx=c.x-c.w*x,cy=c.y-c.w*y;
        return v3(bx*cy-by*cx,cx*ay-cy*ax,ax*by-ay*bx);
    }
    DEVICE v3 weights(float x,float y)const{
        v3 v=coefficients(x,y);return v/(v.x+v.y+v.z);
    }
    template<bool Clip> DEVICE void pixel(const Pass& p,int x,int y,u32 id,float4 plane)const{
        v3 v=coefficients(x+.5f,y+.5f);
        if(fminf(v.x,fminf(v.y,v.z))<0.f && fmaxf(v.x,fmaxf(v.y,v.z))>0.f)return;
        float m=v.x+v.y+v.z;
        if(fabsf(m)<1.e-10f)return;
        float z=(v.x*a.z+v.y*b.z+v.z*c.z)/m;
        // Perspective-correct moving half-space, before the visibility atomic.
        if constexpr(Clip){
            float dz=plane.x*(x+.5f)+plane.y*(y+.5f)+plane.z;
            if(z*dz+plane.w<0.f)return;
        }
        if(z>=p.cam.nearz && z<1.e7f)atomicMin(p.z+x+y*p.cam.width,(u64(__float_as_uint(z))<<32)|id);
    }
};
struct Rect{
    float x0=1.e24f,y0=1.e24f,x1=-1.e24f,y1=-1.e24f;
    DEVICE void add(float4 p){
        float x=p.x/p.w,y=p.y/p.w;x0=fminf(x0,x);y0=fminf(y0,y);x1=fmaxf(x1,x);y1=fmaxf(y1,y);
    }
    DEVICE void edge(float4 a,float4 b,float z){
        if(a.z>=z)add(a);
        if((a.z>=z)==(b.z>=z))return;
        float t=(z-a.z)/(b.z-a.z);
        add(make_float4(blend(a.x,b.x,t),blend(a.y,b.y,t),z,z));
    }
};
DEVICE float deckHeight10(float4 p,float4 plane){
    return plane.x*p.x+plane.y*p.y+plane.z*p.z+plane.w;
}
template<bool Clip,bool Cull> __global__ void raster(const Scene scene,const Pass p,float4 plane,const u32* faces){
    if constexpr(Cull)if(!faces[blockIdx.x])return;
    const int id=blockDim.x*blockIdx.x+threadIdx.x;if(id>=scene.cfg.nt)return;
    Triangle t(scene,p,id);
    if constexpr(Clip){
        // Conservative rejection of large hull panels below the flight deck.
        if(fmaxf(deckHeight10(t.a,plane),fmaxf(deckHeight10(t.b,plane),deckHeight10(t.c,plane)))<-.01f)return;
    }
    float nearz=p.cam.nearz;
    Rect box;
    if(fminf(t.a.z,fminf(t.b.z,t.c.z))>=nearz){
        box.add(t.a);box.add(t.b);box.add(t.c);
    }else{
        if(fmaxf(t.a.z,fmaxf(t.b.z,t.c.z))<nearz)return;
        box.edge(t.a,t.b,nearz);box.edge(t.b,t.c,nearz);box.edge(t.c,t.a,nearz);
    }
    if(box.x1<.499f||box.y1<.499f||box.x0>p.cam.width-.499f||box.y0>p.cam.height-.499f)return;
    int l=__float2int_ru(fmaxf(0,box.x0-.501f)),r=__float2int_rd(fminf(p.cam.width-1.f,box.x1-.499f));
    int a=__float2int_ru(fmaxf(0,box.y0-.501f)),b=__float2int_rd(fminf(p.cam.height-1.f,box.y1-.499f));
    if(r<l || b<a)return;
    int sx=r-l+1,sy=b-a+1;
    if(sx*sy<=48){
        for(int y=a;y<=b;y++)for(int x=l;x<=r;x++)t.pixel<Clip>(p,x,y,id,plane);
        return;
    }
    // Large primitives are consumed by cooperative tiles so a single
    // projected armour panel cannot stall an entire warp.
    int nx=(sx+15)>>4,ny=(sy+7)>>3;
    if(nx*ny<=3){
        u32 start=atomicAdd(p.count,nx*ny);
        if(start+nx*ny>p.maxCount)return;
        for(int j=0;j<ny;j++)for(int i=0;i<nx;i++)p.jobs[start+nx*j+i]={u32(id),u32(l+i*16)|(u32(a+j*8)<<16)};
        return;
    }
    // A long thin bevel can touch the near plane. Keep only the tiles
    // whose centres lie within a half-tile of every edge halfspace.
    const v3 hz(t.a.w,t.b.w,t.c.w);
    v3 gx=cross(v3(t.a.y,t.b.y,t.c.y),hz);
    v3 gy=cross(hz,v3(t.a.x,t.b.x,t.c.x));
    v3 m=v3(fabsf(gx.x),fabsf(gx.y),fabsf(gx.z))*7.55f+v3(fabsf(gy.x),fabsf(gy.y),fabsf(gy.z))*3.55f+v3(1.e-3f);
    for(int j=0;j<ny;j++)for(int i=0;i<nx;i++){
        int tx=l+i*16,ty=a+j*8;
        v3 v=t.coefficients(tx+8.f,ty+4.f);
        if(vmax(v-m)>0 && vmax(-v-m)>0)continue;
        u32 slot=atomicAdd(p.count,1u);
        if(slot<p.maxCount)p.jobs[slot]={u32(id),u32(tx)|(u32(ty)<<16)};
    }
}
template<bool Clip> __global__ void fill(const Scene s,const Pass p,float4 plane){
    unsigned count=min(*p.count,p.maxCount);
    for(unsigned i=blockIdx.x;i<count;i+=gridDim.x){
        Job job=p.jobs[i];
        int x=(job.xy&65535u)+(threadIdx.x&15u);
        int y=(job.xy>>16)+(threadIdx.x>>4);
        if(x<p.cam.width && y<p.cam.height){Triangle t(s,p,job.id);t.pixel<Clip>(p,x,y,job.id,plane);}
    }
}
template<bool Clip=false,bool Cull=false> inline void draw(Scene scene,Pass p,float4 plane={},
                                                         const u32* faces=nullptr,const u32* pages=nullptr){
    CUDA(cudaMemsetAsync(p.z,0xff,sizeof(u64)*size_t(p.cam.width)*p.cam.height));
    CUDA(cudaMemsetAsync(p.count,0,sizeof(u32)));
    transform<Cull><<<(scene.cfg.nv+255)/256,256>>>(scene,p,pages);
    raster<Clip,Cull><<<(scene.cfg.nt+127)/128,128>>>(scene,p,plane,faces);
    fill<Clip><<<6144,128>>>(scene,p,plane);
    CUDA(cudaGetLastError());
}
} // namespace bw
