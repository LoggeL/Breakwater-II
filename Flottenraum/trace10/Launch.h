#pragma once
#include "Paths.h"
struct LaunchR10 {
    OptixTraversableHandle scene;
    const PrimaryR10 *panel;
    const BeamsR10 *rays;
    TracedR10 *hits;
    unsigned width, height;
    const uint4* source;
    unsigned grouped;
};
static_assert(sizeof(PrimaryR10)==96 && sizeof(BeamsR10)==80 && sizeof(TracedR10)==64,"Ray layout");

