#pragma once
#include <cmath>

// Metal and CUDA hosts both call this on the interpolated BW0 pose and
// camera. All lengths are in metres. No frame or shot numbers are involved.
namespace deckReach10 {
constexpr float span=405.f;
inline float fadeIn(float t) {
    return t<=0.f?0.f:t>=1.f?1.f:t*t*(3.f-2.f*t);
}
inline float detail(float distance2) {
    // Blend filtered visibility, never the texel pitch. Rescaling a live
    // shadow grid even very slowly produces sliding edges on the airframe.
    constexpr float full=72.f,farLimit=231.f;
    if(distance2<=full*full)return 1.f;
    if(distance2>=farLimit*farLimit)return 0.f;
    // Apparent size falls with reciprocal distance. Smooth both ends.
    return fadeIn((full*farLimit/std::sqrt(distance2)-full)/(farLimit-full));
}
inline float reflection(float distance2,float height,float behind) {
    if(distance2>=375.f*375.f||height<=.02f||behind>=116.f)return 0.f;
    const float radial=fadeIn((375.f-std::sqrt(distance2))/124.f);
    return radial*fadeIn((height-.02f)/.32f)*fadeIn((116.f-behind)/42.f);
}
} // namespace deckReach10
