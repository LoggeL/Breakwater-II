#pragma once
#include "common10.cuh"
#include "../DeckReach10.hpp"

namespace bw { namespace deck10 {
constexpr float overscan=.736f;
HD v3 reflect10(v3 a,v3 n){return a-2.f*dot(a,n)*n;}

// Return a second projection only inside the overlap band.
inline float localShadow10(const Pose& a,v3 eye,v3& ctr,float& grid,v3& localCtr){
    v3 origin(a.a.w,a.b.w,a.c.w),ex(a.a.x,a.b.x,a.c.x),ey(a.a.y,a.b.y,a.c.y),ez(a.a.z,a.b.z,a.c.z);
    v3 centre=origin-ex*151.f-ey*163.f-ez*14.f;
    float amount=deckReach10::detail(dot(eye-centre,eye-centre));
    if(amount>=1.f){grid=deckReach10::span;ctr=centre;return 0.f;}
    localCtr=centre;
    return amount;
}

// The visibility pass clips 0.276 m above the reflective plane. Convert from
// world space to homogeneous camera coords once per sample. The reciprocal
// basis keeps this exact even for a linearly interpolated, slightly skew pose.
inline float4 clipEquation10(const View& v,v3 n,v3 origin){
    float invDet=1.f/dot(v.r,cross(v.u,v.d));
    float a= dot(n,cross(v.u,v.d))*invDet/v.focal;
    float b=-dot(n,cross(v.d,v.r))*invDet/v.focal;
    float c= dot(n,cross(v.r,v.u))*invDet-a*v.cx-b*v.cy;
    return make_float4(a,b,c,dot(v.eye-origin,n)+22.702f);
}
inline float mirror10(const Pose& a,View& cam,float4& clip){
    v3 origin(a.a.w,a.b.w,a.c.w),ex(a.a.x,a.b.x,a.c.x),ey(a.a.y,a.b.y,a.c.y),ez(a.a.z,a.b.z,a.c.z);
    v3 deck=origin+ex*(-151.2f)+ey*(-163.6f)-ez*22.978f;
    v3 delta=cam.eye-deck;
    float z=dot(delta,ez);
    float gain=deckReach10::reflection(dot(delta,delta),z,dot(delta,cam.d));
    if(gain<=0.f)return 0.f;
    cam.eye=cam.eye-2.f*z*ez;
    // Do not re-cross reflected axes. Their handedness is part of the image.
    cam.r=reflect10(cam.r,ez);cam.u=reflect10(cam.u,ez);cam.d=reflect10(cam.d,ez);
    cam.focal*=.5f*overscan;
    cam.cx=(cam.cx*.5f-cam.width*.25f)*overscan+cam.width*.25f;
    cam.cy=(cam.cy*.5f-cam.height*.25f)*overscan+cam.height*.25f;
    cam.width/=2;cam.height/=2;
    clip=clipEquation10(cam,ez,origin);
    return gain;
}

DEVICE void store10(cudaSurfaceObject_t dst,int x,int y,float4 a){
    ushort4 h=make_ushort4(__half_as_ushort(__float2half_rn(a.x)),__half_as_ushort(__float2half_rn(a.y)),
                           __half_as_ushort(__float2half_rn(a.z)),__half_as_ushort(__float2half_rn(a.w)));
    surf2Dwrite(h,dst,x*int(sizeof(ushort4)),y);
}
// Match Metal's bilinear sample at each destination pixel centre. E.g. 51
// rows become 25 without dropping the last row or shifting the reflected jet.
static __global__ void reduce10(cudaTextureObject_t from,cudaSurfaceObject_t to,int w,int h){
    int x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    if(x>=w||y>=h)return;
    store10(to,x,y,tex2D<float4>(from,(x+.5f)/w,(y+.5f)/h));
}

class Lake10 {
    // The highest requested LOD is 4.84, so level 5 is the final trilinear tap.
    static constexpr int levels=6;
    cudaMipmappedArray_t image=nullptr;
    cudaTextureObject_t lake=0,source[levels-1]{};
    cudaSurfaceObject_t target[levels]{};
    int width=0,height=0;

    void release() noexcept {
        if(lake)cudaDestroyTextureObject(lake);
        lake=0;
        for(auto& t:source){if(t)cudaDestroyTextureObject(t);t=0;}
        for(auto& t:target){if(t)cudaDestroySurfaceObject(t);t=0;}
        if(image)cudaFreeMipmappedArray(image);
        image=nullptr;width=height=0;
        gpuMasks.clear();
    }
public:
    std::vector<uint4> masks;
    Array<uint4> gpuMasks;
    Lake10()=default;
    Lake10(const Lake10&)=delete;
    Lake10& operator=(const Lake10&)=delete;
    ~Lake10(){release();}

    // Lazy allocation. Distant shots need no secondary visibility target.
    void ensure(int w,int h){
        if(lake&&width==w&&height==h)return;
        if(w<32||h<32)throw std::runtime_error("Deck mirror too small");
        release();
        try{
            width=w;height=h;
            masks.resize(((w+15)/16)*((h+15)/16));gpuMasks.alloc(masks.size());
            auto fmt=cudaCreateChannelDesc(16,16,16,16,cudaChannelFormatKindFloat);
            CUDA(cudaMallocMipmappedArray(&image,&fmt,make_cudaExtent(w,h,0),levels,cudaArraySurfaceLoadStore));
            cudaTextureDesc t{};
            t.normalizedCoords=1;t.readMode=cudaReadModeElementType;t.filterMode=cudaFilterModeLinear;
            t.addressMode[0]=t.addressMode[1]=t.addressMode[2]=cudaAddressModeClamp;
            for(int i=0;i<levels;i++){
                cudaArray_t level=nullptr;
                CUDA(cudaGetMipmappedArrayLevel(&level,image,i));
                cudaResourceDesc r{};r.resType=cudaResourceTypeArray;r.res.array.array=level;
                CUDA(cudaCreateSurfaceObject(&target[i],&r));
                if(i+1<levels)CUDA(cudaCreateTextureObject(&source[i],&r,&t,nullptr));
            }
            cudaResourceDesc r{};r.resType=cudaResourceTypeMipmappedArray;r.res.mipmap.mipmap=image;
            t.mipmapFilterMode=cudaFilterModeLinear;t.maxMipmapLevelClamp=float(levels-1);
            CUDA(cudaCreateTextureObject(&lake,&r,&t,nullptr));
        }catch(...){release();throw;}
    }
    void develop()const{
        for(int i=1;i<levels;i++){
            int w=width>>i,h=height>>i;
            reduce10<<<dim3((w+15)/16,(h+15)/16),dim3(16,16)>>>(source[i-1],target[i],w,h);
        }
        CUDA(cudaGetLastError());
    }
    cudaSurfaceObject_t first()const{return target[0];}
    cudaTextureObject_t sample()const{return lake;}
};

DEVICE float4 tap10(cudaTextureObject_t lake,float x,float y,float iw,float ih,float lod){
    float u=(x*iw-.5f)*overscan+.5f,v=(y*ih-.5f)*overscan+.5f;
    return tex2DLod<float4>(lake,u,v,lod);
}
// Roughness stretches the filtered bounce along the projected deck normal.
// Preserve individual responses for guide rails, rubber and paint.
DEVICE v3 floorCoat10(const Scope10& u,const Pose& pose,cudaTextureObject_t lake,int x,int y,
                       v3 ray,v3 point,float4 normalRough,u32 tag,v3 color){
    v3 origin(pose.a.w,pose.b.w,pose.c.w);
    v3 ex(pose.a.x,pose.b.x,pose.c.x);
    v3 ey(pose.a.y,pose.b.y,pose.c.y);
    v3 ez(pose.a.z,pose.b.z,pose.c.z);
    v3 d=point-origin;
    v3 p(dot(d,ex),dot(d,ey),dot(d,ez));
    if(p.z< -23.06f||p.z> -22.743f||p.x< -202.1f||p.x> -100.f||p.y< -250.5f||p.y> -77.f)return color;
    float cosI=sat(-dot(ray,ez));
    if(cosI<=.003f||dot(from4(normalRough),ez)<.77f)return color;
    bool steel=tag==18u||tag==32u||tag==50u;
    bool black=tag==45u||tag==25u;
    bool paint=tag==48u||tag==49u||tag==24u;
    float o=tag==46u?1.f:tag==47u?.84f:steel?.73f:black?.16f:paint?.38f:.49f;
    float blade=grain(v3(p.x*.35f,p.y*6.31f,-37.72f));
    float pool=grain(v3(p.x*.41f,p.y*.28f,21.6f));
    float cut=grain(v3(p.x*3.1f,p.y*32.3f,3.54f));
    float grime=grain(p*v3(2.84f,2.4f,1.3f));
    o*=fminf(1.f,fmaxf(.42f,.65f+.35f*pool+.25f*blade+.30f*(grime-.5f)));
    float rough=sat(normalRough.w*.81f+.25f*(1.f-o)+.19f*(cut-.5f));
    v3 slope=from4(normalRough)-ez;
    v3 tangent=reflect10(ray,unit(ez+.096f*slope+.00098f*((blade-.5f)*ex+(grime-.5f)*ey)))-reflect10(ray,ez);
    tangent=reflect10(tangent,ez);
    float cx=x+.5f+dot(tangent,u.camera.r)*u.camera.focal;
    float cy=y+.5f-dot(tangent,u.camera.u)*u.camera.focal;
    float lx=dot(ez,u.camera.r)+1.e-6f,ly=-dot(ez,u.camera.u)+1.e-6f;
    float invLen=rsqrtf(fmaxf(lx*lx+ly*ly,1.e-20f));
    lx*=invLen;ly*=invLen;
    float iw=1.f/float(u.dim.x),ih=1.f/float(u.dim.y);
    v3 off=point-u.camera.eye;
    float range=sqrtf(dot(off,off));
    float back=tap10(lake,cx,cy,iw,ih,0.f).w;
    float apart=sat((back-range)*1.45f/fmaxf(1.f,back));
    float scatter=(28.f+148.f*rough)*(.22f+.78f*apart)*float(u.dim.x)/1920.f;
    float lod=fminf(4.84f,fmaxf(.45f,log2f(scatter*(.127f+.06f*cosI))));
    v3 response;
    float intensity=0.f;
    float angle=6.283185f*random01(u32(x)+u32(y)*u.dim.x+u32(u.randoms.z)*18461u);
    #pragma unroll 1
    for(u32 i=0;i<11u;i++){
        float radius=scatter*sqrtf((float(i)+.074f)/11.f);
        float cs,sn;sincosf(angle,&sn,&cs);
        float tx=cx+radius*(cs*lx-sn*ly*(.17f+.245f*cosI));
        float ty=cy+radius*(cs*ly+sn*lx*(.17f+.245f*cosI));
        float w=1.025f-.072f*i;
        response+=w*clamp3(from4(tap10(lake,tx,ty,iw,ih,lod)),0.f,34.f);
        intensity+=w;
        angle+=2.39996323f;
    }
    response=response/intensity;
    float spec=blend(steel?.32f:.164f,1.f,pow5(1.f-cosI))*(1.f-.26f*rough)*o;
    float thin=smooth(-250.5f,-247.f,p.y)*(1.f-smooth(-81.f,-77.f,p.y));
    float bright=smooth(.04f,1.f,lum(response));
    float reach=smooth(.094f,.36f,cosI);
    v3 glazed=color*(.81f-.54f*spec)+response*(spec*(.76f+1.12f*bright)*blend(.91f,1.22f,reach));
    return mix(color,glazed,thin*u.weather.w);
}
}} // namespace bw::deck10
