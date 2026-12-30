#pragma once
#include <array>
#include <vector>
#include <cstdint>
#include <cmath>
#include <cstring>
#include <fstream>
#include <stdexcept>
#include <algorithm>
#include <filesystem>
// The story clock slows during contact then accelerates in the abyss.
// Sample the five hulls uniformly by elapsed water time, not film time.
// One second of rising air remains one physical second during a speed ramp.
template<class Pose> void sampleHistory10(const std::filesystem::path &data,
        const Pose* in,Pose* result,int nf,int nb){
    using Row=std::array<float,12>;
    static_assert(sizeof(Row)==sizeof(Pose),"History layout");
    std::vector<std::array<float,4>> time(nf);
    if(nb<5||nf<2||!std::ifstream(data/"clock.bin",std::ios::binary).read((char*)time.data(),nf*16))
        throw std::runtime_error("Missing water time");
    for(int f=1;f<nf;++f)if(!(time[f][0]>time[f-1][0]))throw std::runtime_error("Non-monotone clock");
    for(int a=0,i=0;i<nf;++i){
        float t=float(i)*(1.f/24.f);
        while(a<nf-2&&time[a+1][0]<t)++a;
        float mix=std::clamp((t-time[a][0])/(time[a+1][0]-time[a][0]),0.f,1.f);
        for(int p=0;p<5;++p){
            Row x,y;std::memcpy(&x,in+nb*a+p,48);std::memcpy(&y,in+nb*(a+1)+p,48);
            for(int j=0;j<12;++j)x[j]+=(y[j]-x[j])*mix;
            std::memcpy(result+5*i+p,&x,48);
        }
    }
}

