#pragma once
#include <cmath>
#include <cstdint>
#include <vector>
#include <filesystem>
#include <fstream>
#include <stdexcept>
#include <cstring>
#include <algorithm>
#include <array>
// Per-limb rigid motion transferred from the recorded flight deck simulation.
// CPU-side sampling is shared by the NVIDIA and Apple renderers.
class Deck10 {
    struct Range { uint32_t first,num,limb; };
    using Matrix=std::array<float,12>;
    std::vector<Matrix> motion;
    int joints=0,frames=0;
    static bool visible(const Matrix& r){return (r[0]*r[0]+r[1]*r[1]+r[2]*r[2])>.0001f;}
    static void safety(bool ok){if(!ok)throw std::runtime_error("Invalid motion transfer for deck crew");}
public:
    int count()const{return joints;}
    void load(const std::filesystem::path &data,uint32_t* ids,size_t nv,uint32_t start,int nf=3907){
        auto ranges=data/"ranges.bin",file=data/"crew.bin";
        if(!std::filesystem::is_regular_file(file)||!std::filesystem::is_regular_file(ranges))return;
        size_t bytes=std::filesystem::file_size(file),length=std::filesystem::file_size(ranges);
        safety(joints==0&&nf>1&&bytes>0&&length>0&&length%sizeof(Range)==0&&length<=nv*sizeof(Range));
        frames=nf;
        safety(bytes%(nf*sizeof(Matrix))==0&&bytes/(nf*sizeof(Matrix))<=256);
        joints=int(bytes/(nf*sizeof(Matrix)));
        std::vector<Range> list(length/sizeof(Range));
        motion.resize(bytes/sizeof(Matrix));
        safety(bool(std::ifstream(ranges,std::ios::binary).read((char*)list.data(),length)));
        safety(bool(std::ifstream(file,std::ios::binary).read((char*)motion.data(),bytes)));
        for(auto& q:motion)for(float t:q)safety(std::isfinite(t)&&std::abs(t)<1.e7f);
        for(auto span:list){
            safety(span.limb<uint32_t(joints)&&span.num>0&&span.first<nv&&span.num<=nv-span.first);
            for(size_t k=span.first;k<span.first+span.num;k++){
                safety(ids[k]==0);
                ids[k]=start+span.limb;
            }
        }
    }
    template<class P> void pose(P* dst,float when,int frame)const{
        static_assert(sizeof(P)==sizeof(Matrix),"Rig format");
        if(!joints)return;
        int a=std::clamp(int(std::floor(when)),0,frames-2),b=a+1;
        float frac=std::clamp(when-float(a),0.f,1.f);
        for(int i=0;i<joints;++i){
            auto& prev=motion[a*joints+i];auto& next=motion[b*joints+i];
            Matrix r;
            if(visible(prev)!=visible(next))r=motion[frame*joints+i];
            else for(int j=0;j<12;++j)r[j]=prev[j]+frac*(next[j]-prev[j]);
            if(!visible(r)){r={};r[11]=-1.e5f;}
            std::memcpy(dst+i,r.data(),sizeof(P));
        }
    }
};

