#pragma once
#include "light10.cuh"
namespace bw {
// Halation from a reduced-resolution bright pass. All filtering in scene-linear.
__global__ void bright(const v3* buffer,v3* out,int w,int h){
    int x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    if(x>=w||y>=h)return;
    v3 sum;
    for(int j=0;j<4;j++)for(int i=0;i<4;i++){
        v3 v=buffer[4*x+i+(4*y+j)*w*4];float a=lum(v);
        sum+=v*(sat((a-1.08f)/fmaxf(a,.1f)));
    }
    out[x+y*w]=sum*(1.f/16.f);
}
__global__ void spread(const v3* src,v3* dst,int w,int h,int dx,int dy){
    int x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    if(x>=w||y>=h)return;
    v3 s=src[y*w+x]*.1771f;
    for(int i=1;i<=8;i++){
        int a=min(w-1,max(0,x-i*dx))+min(h-1,max(0,y-i*dy))*w;
        int b=min(w-1,max(0,x+i*dx))+min(h-1,max(0,y+i*dy))*w;
        float g=expf(-.0987654f*i*i);
        s+=(src[a]+src[b])*(g*.1771f);
    }
    dst[y*w+x]=s;
}
DEVICE v3 bloom(const v3* src,int w,int h,float x,float y){
    x=fmaxf(0,x*.25f-.5f);y=fmaxf(0,y*.25f-.5f);
    int l=min(w-1,int(x)),t=min(h-1,int(y)),r=min(w-1,l+1),b=min(h-1,t+1);
    return mix(mix(src[t*w+l],src[t*w+r],x-l),mix(src[b*w+l],src[b*w+r],x-l),y-t);
}
DEVICE float filmic(float x){
    x=fmaxf(.0f,x);x/=1.f+.083f*x;
    float v=(x*(2.51f*x+.03f))/(x*(2.43f*x+.59f)+.14f);
    return sat(v);
}
DEVICE float encode(float a){
    return a<.0031308f?a*12.92f:1.055f*powf(a,1.f/2.4f)-.055f;
}
DEVICE unsigned char channel(float v,float noise){return (unsigned char)(sat(encode(v)+noise)*255.f+.5f);}
__global__ void finish(const v3* image,const v3* tight,const v3* wide,uchar4* dest,int w,int h,float exposure,int frame){
    int x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    if(x>=w||y>=h)return;
    int i=x+y*w;
    float radius=sq((x+.5f)/w-.5f)+sq(((y+.5f)/h-.5f)*.7f);
    v3 v=image[i]+bloom(tight,w/4,h/4,x+.5f,y+.5f)*.108f+bloom(wide,w/4,h/4,x+.5f,y+.5f)*.052f;
    v*=exp2f(exposure)*(.848f-.25f*radius);
    float l=lum(v);
    v=mix(v,v3(l),.06f+.14f*smooth(1.7f,6.f,l));
    v3 mapped(filmic(v.x),filmic(v.y),filmic(v.z));
    float grey=lum(mapped);
    mapped=mix(v3(grey),mapped,.867f);
    float g=(random01(unsigned(i)+frame*91347811u)-.5f)*(.0029f+.0033f*grey);
    dest[i]=make_uchar4(channel(mapped.z,g),channel(mapped.y,g),channel(mapped.x,g),255);
}
inline dim3 grids(int w,int h){return dim3((w+15)/16,(h+15)/16);}
inline void print(v3* hdr,v3* a,v3* b,v3* c,uchar4* dst,int w,int h,float exp,int frame){
    dim3 threads(16,16);
    int l=w/4,t=h/4;
    dim3 g=grids(l,t);
    bright<<<g,threads>>>(hdr,a,l,t);
    spread<<<g,threads>>>(a,b,l,t,1,0);
    spread<<<g,threads>>>(b,c,l,t,0,1);
    spread<<<g,threads>>>(c,b,l,t,3,0);
    spread<<<g,threads>>>(b,a,l,t,0,3);
    finish<<<grids(w,h),threads>>>(hdr,c,a,dst,w,h,exp,frame);
    CUDA(cudaGetLastError());
}
} // namespace bw
