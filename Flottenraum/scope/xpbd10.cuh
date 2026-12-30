#pragma once
#include "common10.cuh"
// BW XPBD v1. Mirrors xpbd10.metal. info.w is the CPU-clamped
// playhead packed as IEEE float bits, in [0,keyCount-1].
namespace bw {
__device__ __forceinline__ v3 xpdSample10(const uint4* controls,const float4* weights,
                 const float* xf,const unsigned short* nodes,unsigned id,unsigned key,unsigned count) {
    const float *block=xf+6u*key;
    const v3 lo(block[0],block[1],block[2]);
    const unsigned short *base=nodes+3u*key*count;
    v3 value(0.f,0.f,0.f);
    #pragma unroll
    for(unsigned i=0u;i<2u;i++){
        const uint4 ix=controls[2u*id+i]; const float4 w=weights[2u*id+i];
        const unsigned entries[4]={ix.x,ix.y,ix.z,ix.w};
        const float amounts[4]={w.x,w.y,w.z,w.w};
        #pragma unroll
        for(unsigned j=0u;j<4u;j++){
            if(amounts[j]==0.f)continue;
            const unsigned short *p=base+3u*entries[j];
            value=value+(lo+v3(block[3]*p[0],block[4]*p[1],block[5]*p[2]))*amounts[j];
        }
    }
    return value;
}
__global__ void xpbdSkin(uint4 info,const unsigned* lookup,const uint4* controls,
            const float4* weights,const float* transform,const unsigned short* nodes,Vertex* dest) {
    const unsigned i=blockDim.x*blockIdx.x+threadIdx.x;
    if(i>=info.y)return;
    const unsigned id=lookup[i];
    const float stamp=__uint_as_float(info.w);
    const unsigned key=unsigned(stamp);
    const float a=stamp-float(key);
    v3 pos=xpdSample10(controls,weights,transform,nodes,id,key,info.z);
    if(a>0.f)pos=mix(pos,xpdSample10(controls,weights,transform,nodes,id,key+1u,info.z),a);
    dest[info.x+i].p=pos;
}
} // namespace bw

