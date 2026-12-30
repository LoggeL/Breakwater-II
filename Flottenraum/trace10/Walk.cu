// The same closest-hit record as the Metal intersection pass. All material
// evaluation stays in CUDA. The traversable contains the current subframe.
#include <cuda_runtime.h>
#include <optix.h>
#include <optix_device.h>
#include "Launch.h"
extern "C" { __constant__ LaunchR10 launch10; }
static __forceinline__ __device__ float4 castRay10(float3 start,float4 aim) {
    if(aim.w<=0.f)return make_float4(0.f,0.f,0.f,0.f);
    unsigned t=0,u=0,v=0,id=0;
    optixTrace(launch10.scene,start,make_float3(aim.x,aim.y,aim.z),
        .0021f,aim.w,0.f,OptixVisibilityMask(255),OPTIX_RAY_FLAG_DISABLE_ANYHIT,
        0,1,0,t,u,v,id);
    return make_float4(__uint_as_float(t),__uint_as_float(u),__uint_as_float(v),float(id));
}
extern "C" __global__ void __raygen__world10() {
    const uint3 xy=optixGetLaunchIndex();
    const unsigned i=xy.y*launch10.width+xy.x;
    if(launch10.panel[i].base.w<=0.f)return;
    const BeamsR10 b=launch10.rays[i];
    float3 o=make_float3(b.origin.x,b.origin.y,b.origin.z);
    TracedR10 hit;
    hit.glint=castRay10(o,b.glint);
    hit.diffuse=castRay10(o,b.diffuse);
    hit.lamp=castRay10(o,b.lamp);
    hit.fixture=castRay10(o,b.fixture);
    launch10.hits[i]=hit;
}
extern "C" __global__ void __miss__world10() {
    optixSetPayload_0(0u);optixSetPayload_1(0u);
    optixSetPayload_2(0u);optixSetPayload_3(0u);
}
extern "C" __global__ void __closesthit__world10() {
    const float2 t=optixGetTriangleBarycentrics();
    optixSetPayload_0(__float_as_uint(optixGetRayTmax()));
    optixSetPayload_1(__float_as_uint(t.x));
    optixSetPayload_2(__float_as_uint(t.y));
    const unsigned base=launch10.grouped?optixGetInstanceId():0u;
    optixSetPayload_3(launch10.source[base+optixGetPrimitiveIndex()].w+1u);
}

