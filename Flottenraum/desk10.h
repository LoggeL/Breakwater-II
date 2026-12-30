#pragma once
#include <cstdint>
// All input and output frame numbers are global, zero based, 24 frames/s.
struct DeskRequest10{
    int angle=0,frame=0,width=1280,samples=1;
    float yaw=0.f,pitch=0.f,zoom=1.f,dx=0.f,dy=0.f;
    bool inset=false,trace=false;
};
struct DeskResult10{
    const void* bgra;
    double ms;
};
using DeskCallback10=DeskResult10 (*)(const DeskRequest10&);
int desktop10(DeskCallback10 draw,int camera,int width,const char* proof,int rayChoice);

