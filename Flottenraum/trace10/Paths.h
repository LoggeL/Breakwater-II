// Ray records are plain 16-byte fields. No shared pointer semantics are
// required across Metal's inline tracer and the separate OptiX ray pipeline.
#ifndef BW10_PATHS
#define BW10_PATHS
struct PrimaryR10 {
    float4 normalRough, albedoMetal, base, irradiance, emission, panels;
};
struct BeamsR10 {
    float4 origin, glint, diffuse, lamp, fixture;
};
struct TracedR10 {
    float4 glint, diffuse, lamp, fixture; // t, u, v, primitive id (+1) as an exact float (< 2^24)
};
#endif

