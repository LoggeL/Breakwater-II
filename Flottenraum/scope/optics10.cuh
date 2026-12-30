#pragma once
#include "common10.cuh"
namespace bw {
// A displaced sample may only fetch light behind the active wavefront.
// The four depth gates prevent a sharp foreground object contaminating a
// warped background. All operations are in linear HDR, per aperture sample.
DEVICE v3 opticalTap10(const v3* src,const float* dist,int x,int y,int w,int h,v3 origin,float horizon){
    int i=(x<0?0:x>=w?w-1:x)+(y<0?0:y>=h?h-1:y)*w;
    return mix(origin,src[i],smooth(horizon-.013f,horizon+.14f,dist[i]));
}
__global__ void optics10(Scope10 u,const v3* src,const float* dist,const float4* flow,v3* acc){
    int x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    int w=u.camera.width,h=u.camera.height;
    if(x>=w||y>=h)return;
    int i=x+y*w;
    float4 f=flow[i];
    v3 c=src[i];
    if(f.x*f.x+f.y*f.y>.0004f&&f.z<dist[i]){
        float dx=floorf(f.x),dy=floorf(f.y);
        int a=x+int(dx),b=y+int(dy);
        float tx=f.x-dx,ty=f.y-dy;
        v3 top=mix(opticalTap10(src,dist,a,b,w,h,c,f.z),opticalTap10(src,dist,a+1,b,w,h,c,f.z),tx);
        v3 bottom=mix(opticalTap10(src,dist,a,b+1,w,h,c,f.z),opticalTap10(src,dist,a+1,b+1,w,h,c,f.z),tx);
        c=mix(top,bottom,ty);
    }
    acc[i]+=clamp3(c,0,72)*(1.f/u.plan.y);
}
} // namespace bw

