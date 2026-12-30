#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <vector>
#include <stdexcept>
namespace seat10 {
// Before impact use exactly the same armour and barrel groups as the
// compliant solver. The servo and recoil poses are sampled from S2's rig.
template<class Vertex,class Pose> void fit(const std::filesystem::path &data,
        Vertex* v,int nv,Pose* pose,int nb,int nf){
    struct UV{uint32_t slot;float u,v;};
    struct Head{char magic[4];uint32_t version,num,cut,begin,count,bodies,frames;};
    static_assert(sizeof(Vertex)==32 && sizeof(Pose)==48 && sizeof(UV)==12 && sizeof(Head)==32,"Mount geometry");
    if(!std::filesystem::exists(data))return;
    std::ifstream src(data,std::ios::binary);
    auto check=[](bool value){if(!value)throw std::runtime_error("Invalid turret skin and joint table");};
    Head h{};
    check(bool(src.read((char*)&h,sizeof(h))));
    check(!std::memcmp(h.magic,"S2UV",4)&&h.version==1&&h.num<=177669u&&h.cut==1724
        && h.begin==242&&h.count==152&&h.bodies==592&&nb==592&&h.frames==3907&&nf==3907&&nv>=7923236);
    check(std::filesystem::file_size(data)==sizeof(h)+h.num*sizeof(UV)+h.cut*h.count*sizeof(Pose));
    std::vector<UV> map(h.num);
    check(bool(src.read((char*)map.data(),sizeof(UV)*h.num)));
    uint32_t last=0;
    for(const auto& uv:map){
        check(uv.slot>last&&uv.slot>=7745567u&&uv.slot<7923236u&&std::isfinite(uv.u)&&std::isfinite(uv.v));
        std::memcpy(((char*)(v+uv.slot))+24,&uv.u,8);
        last=uv.slot;
    }
    const Pose spent=pose[h.cut*nb+30];
    for(uint32_t f=0;f<h.cut;f++){
        auto dst=pose+size_t(f)*nb;
        std::fill_n(dst+28,4,spent);
        check(bool(src.read((char*)(dst+h.begin),h.count*sizeof(Pose))));
    }
}
}

