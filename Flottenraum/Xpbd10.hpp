#pragma once
// Shared CPU half for Metal and CUDA. Geometry appends after the last scrap.
// Existing object IDs, triangle IDs, materials and cross-asset references stay put.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <stdexcept>
#include <string>
#include <vector>

namespace xpbd10 {
using U=std::uint32_t;
using H=std::uint16_t;
using Words=std::array<U,16>;
using Row=std::array<float,12>;
namespace fs=std::filesystem;
constexpr U frames=3907;
struct Window {
    U first,count,begin,end,backup=0;
    bool hidden=false;
};
struct Domain {
    fs::path file;
    U first=0,face=0;
    Words h{};
    std::vector<float> clock;
    std::vector<Row> poses;
    float previous=-1.f;
    U nv()const{return h[2];}
    U nt()const{return h[3];}
    U nc()const{return h[5];}
    U body()const{return h[7];}
    bool sample(U f,float when,U& stamp){
        if(f<h[9]||f>=h[10])return false;
        // Interpolate on the retimed solver clock at exposure time.
        // Clamping at the visibility boundary avoids pre-trigger motion.
        const float at=std::clamp(when,float(h[9]),float(h[10]-1));
        const U a=U(at),b=std::min(a+1,h[10]-1);
        const float value=std::clamp(clock[a]+(at-a)*(clock[b]-clock[a]),0.f,float(h[6]-1));
        if(value==previous)return false;
        previous=value;
        std::memcpy(&stamp,&value,4);
        return true;
    }
    void require(bool ok,const char* why)const{
        if(!ok)throw std::runtime_error(file.string()+": "+why);
    }
    void read(std::ifstream& in,void* p,size_t bytes)const{
        if(bytes)require(bool(in.read((char*)p,std::streamsize(bytes))),"truncated XPBD data");
    }
    template<class T> void rows(std::ifstream& in,std::vector<T>& src,size_t n)const{
        src.resize(n);read(in,src.data(),n*sizeof(T));
    }
};
// GPU-only binding data is released from the CPU as soon as each file uploads.
struct Binding {
    std::vector<U> lookup,nodes;
    std::vector<float> weights,box;
    std::vector<H> xyz;
};
struct Library {
    U nv=0,nt=0,baseV=0,baseT=0;
    std::vector<Domain> domains;
    std::vector<Window> visibility;
    void scan(const fs::path& folder,U oldV,U oldT,U nb){
        baseV=oldV;baseT=oldT;
        if(!fs::is_directory(folder))return;
        std::vector<fs::path> paths;
        for(auto& f:fs::directory_iterator(folder))
            if(f.is_regular_file()&&f.path().extension()==".bin")paths.push_back(f.path());
        std::sort(paths.begin(),paths.end());
        for(auto& path:paths){
            domains.emplace_back();auto& d=domains.back();
            d.file=path;d.first=baseV+nv;d.face=baseT+nt;
            std::ifstream in(path,std::ios::binary);
            auto& h=d.h;d.read(in,h.data(),64);
            d.require(h[0]==0x31445058u&&h[1]==1&&h[13]==0&&h[14]==0&&h[15]==0,"unsupported XPBD version");
            d.require(h[2]&&h[3]&&h[4]&&h[5]&&h[6]&&h[6]<4096&&h[7]<nb&&
                      h[8]<=oldT&&h[9]<h[10]&&h[10]<=frames&&(!h[11]||h[11]==frames)&&h[12]<=oldV,
                      "invalid topology or time span");
            d.require(size_t(d.first)+h[2]<16000000u&&size_t(d.face)+h[3]<16000000u&&h[4]<16000000u&&
                      size_t(h[5])*h[6]<160000000u,"XPBD exceeds the stage budget");
            size_t bytes=64ull+12ull*(h[8]+h[12])+48ull*h[11]+36ull*h[2]+16ull*h[3]+4ull*frames+
                         64ull*h[4]+24ull*h[6]+6ull*h[5]*h[6];
            d.require(fs::file_size(path)==bytes,"XPBD length mismatch");
            nv+=h[2];nt+=h[3];
        }
    }
    // v, t and actor point to the expanded scene allocation. The optional
    // triples are the separate index buffer used by the Metal visibility pass.
    template<class V,class T,class Upload>
    void fill(V* v,T* t,U* actor,U* triples,U nb,U nm,Upload upload){
        static_assert(sizeof(V)==32&&sizeof(T)==16,"unexpected mesh ABI");
        for(size_t k=0;k<domains.size();k++){
            auto& d=domains[k];const auto& h=d.h;
            std::ifstream in(d.file,std::ios::binary);
            Words again;d.read(in,again.data(),64);d.require(again==h,"header changed during load");
            for(U j=0;j<h[8];++j){
                U cut[3];d.read(in,cut,12);
                d.require(cut[1]&&size_t(cut[0])+cut[1]<=baseT&&cut[2]<frames,"bad triangle range");
                if(cut[2])visibility.push_back({cut[0],cut[1],0,cut[2]});
                else {
                    std::memset(t+cut[0],0,size_t(cut[1])*16);
                    if(triples)std::memset(triples+size_t(cut[0])*3,0,size_t(cut[1])*12);
                }
            }
            for(U j=0;j<h[12];++j){
                U link[3];d.read(in,link,12);
                d.require(link[1]&&size_t(link[0])+link[1]<=baseV&&link[2]<nb,"bad actor range");
                std::fill_n(actor+link[0],link[1],link[2]);
            }
            if(h[9]||h[10]<frames)visibility.push_back({d.face,d.nt(),h[9],h[10]});
            d.rows(in,d.poses,h[11]);
            for(auto& mat:d.poses)for(float x:mat)d.require(std::isfinite(x),"nonfinite pose");
            d.read(in,v+d.first,size_t(d.nv())*32);
            std::fill_n(actor+d.first,d.nv(),d.body());
            T* faces=t+d.face;
            d.read(in,faces,size_t(d.nt())*16);
            // A replacement casting can retire a few of the source skin's
            // faces without changing any face index or skin-control binding.
            // Retire these before the raster, visibility and ray copies diverge.
            auto trim=d.file;trim.replace_extension(".trim");
            if(fs::is_regular_file(trim)){
                std::ifstream side(trim);
                U version=0,total=0,n=0,previousEnd=0;
                d.require(bool(side>>version>>total>>n)&&version==1u&&total==d.nt()&&n&&n<=total,
                          "bad trim header");
                for(U q=0;q<n;q++){
                    U first=0,end=0;
                    d.require(bool(side>>first>>end)&&first>=previousEnd&&first<end&&end<=total,
                              "bad trim interval");
                    for(U k=first;k<end;k++)faces[k].y=faces[k].z=faces[k].x;
                    previousEnd=end;
                }
                std::string extra;
                d.require(!(side>>extra),"trailing trim data");
            }
            for(U j=0;j<d.nt();j++){
                auto& f=faces[j];
                d.require(f.x<d.nv()&&f.y<d.nv()&&f.z<d.nv()&&f.w<nm,"invalid face");
                f.x+=d.first;f.y+=d.first;f.z+=d.first;
                if(triples)std::memcpy(triples+size_t(d.face+j)*3,&f,12);
            }
            d.rows(in,d.clock,frames);
            for(float q:d.clock)d.require(std::isfinite(q),"invalid sample time");
            Binding a;
            d.rows(in,a.lookup,d.nv());d.rows(in,a.nodes,size_t(h[4])*8);
            d.rows(in,a.weights,size_t(h[4])*8);d.rows(in,a.box,size_t(h[6])*6);
            d.rows(in,a.xyz,size_t(h[5])*h[6]*3);
            d.require(*std::max_element(a.lookup.begin(),a.lookup.end())<h[4]&&
                      *std::max_element(a.nodes.begin(),a.nodes.end())<h[5],"out-of-range control");
            for(float q:a.weights)d.require(std::isfinite(q),"invalid weight");
            for(float q:a.box)d.require(std::isfinite(q),"invalid quantization");
            upload(k,a);
        }
    }
    template<class Pose> void pose(Pose* host,float when,int frame)const{
        static_assert(sizeof(Pose)==sizeof(Row),"unexpected pose ABI");
        for(auto& d:domains)if(!d.poses.empty()&&U(frame)>=d.h[9]&&U(frame)<d.h[10]){
            const float s=std::clamp(when,float(d.h[9]),float(d.h[10]-1));
            const U a=U(s),b=std::min(a+1,d.h[10]-1);
            Row m;
            for(U j=0;j<12;j++)m[j]=d.poses[a][j]+(s-a)*(d.poses[b][j]-d.poses[a][j]);
            std::memcpy(host+d.body(),m.data(),sizeof(Row));
        }
    }
    template<class Hide> void mask(U frame,Hide apply){
        for(auto& w:visibility){
            const bool hidden=frame<w.begin||frame>=w.end;
            if(hidden==w.hidden)continue;
            w.hidden=hidden;apply(w);
        }
    }
};
} // namespace xpbd10

