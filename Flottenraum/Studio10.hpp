#pragma once
// Shared layout between the Metal renderer and its Objective-C++ host.
// All inputs use little-endian arrays, positions in m, time in seconds.
#ifdef __METAL_VERSION__
#include <metal_stdlib>
using namespace metal;
#else
#include <simd/simd.h>
#include <cstdint>
namespace ll {
using float3=simd_float3;
using float4=simd_float4;
using uint4=simd_uint4;
using float2=simd_float2;
#endif
struct Vertex10{float4 p_nx;float4 nYZ_uv;};
struct Pose10{float4 a,b,c;};
struct Gas10{float4 p_r,d_L,u_gain,style;};
struct Sun10{float4 d_power,color_sky;float4 roll_ev_mist_range;float4 haze_ambient;};
struct Coat10{float4 paint_metal,emission_rough,tint_layer,maps_glass;};
struct View10{float4 eye_near,r_focal,u_x,d_y;};
struct Event10{float4 a,b,rgbGain,info;};
struct Uniform10{
    View10 camera,shadow;
    Sun10 sun;
    uint4 dim;   // w, h, sun resolution, number of motors
    uint4 plan;  // 1-based frame, samples, integration taps, fleet flag
    float4 stamp;// exposure, subframe clock, stage clock, water slice
    float4 weather; // shadow blend, projected sky, refraction, floor reflection
    uint4 counts; // projectile, impact, muzzle, acoustic/tide
    float4 randoms;
    float4 bell,axis; // sampled mooring centre and local axis + velocity
    float4 transport; // x selects transport prepass or resolve, independent of shadow fades.
};
#ifndef __METAL_VERSION__
static_assert(sizeof(Vertex10)==32&&sizeof(Pose10)==48&&sizeof(Uniform10)==336&&sizeof(Coat10)==64);
}
#endif
