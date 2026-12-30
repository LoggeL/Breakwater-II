#pragma once
#include "SocketLoad10.hpp"
#include <cmath>
#include <vector>
#include <algorithm>
#include <cstring>
// The cartridge strikes the outer shoulder of the port-side bearing.
// Retain the toothed lower race on the ship. The loaded sector first folds
// into the deck and then the inner lip lifts as the magazine vents.
// Uses the same two displacement fields as the editable Blender shape keys.
struct Socket10 {
    struct V{float x,y,z,n[5];};
    struct Delta{float x,y,z,X,Y,Z;};
    std::vector<V> base,current;
    std::vector<Delta> strain;
    SocketLoad10 pressure;
    unsigned first=0;
    int key=900;
    static float smooth(float x){x=std::max(0.f,std::min(1.f,x));return x*x*(3.f-2.f*x);}
    static float sqr(float x){return x*x;}
    template<class P> void pose(P* p)const{if(!base.empty())p[51]=p[5];}
    template<class Vertex>
    void initialise(const uint32_t* root,const Vertex* v,uint32_t n){
        static_assert(sizeof(V)==32&&sizeof(Vertex)==32,"Socket section format");
        if(n<7200000)return;
        unsigned i=0;
        while(i<n&&root[i]!=51u)++i;
        first=i;
        while(i<n&&root[i]==51u)++i;
        if(i-first!=18744u)return;
        base.resize(i-first);std::memcpy(base.data(),v+first,base.size()*sizeof(V));current=base;
        pressure.bind(base);
        for(auto p:base){
            float x=p.x-444.f,y=p.y,z=p.z-54.59f;
            float r=sqrtf(x*x+y*y),alpha=atan2f(y,x);
            float load=expf(-sqr((x+29.7f)/52.f)-sqr((y-57.64f)/39.f));
            float high=smooth((z+1.f)/12.f);
            float rib=0.65f*sinf(9.f*alpha+.067f*r)+.24f*sinf(17.f*alpha-.29f*r);
            float fold=high*load*(1.f+.29f*rib);
            float peel=high*smooth((79.f-r)/35.f)*(.66f+.48f*rib+.14f*sinf(6.f*alpha));
            float flare=(1.61f+5.23f*peel)*high*(.56f+.44f*load);
            strain.push_back({6.43f*fold,-11.38f*fold,-std::min(12.33f,16.9f*fold),
                x/r*flare,y/r*flare,peel*(16.9f+6.f*rib)-1.4f*high});
        }
    }
    bool rebuild(int frame){
        int f=std::max(900,std::min(SocketLoad10::stop,frame));
        if(base.empty()||f==key)return false;
        key=f;
        const auto step=SocketLoad10::phase(f);
        float hit=smooth((f-900.59f)/4.21f);
        float lift=smooth((f-905.8f)/11.64f)-.274f*smooth((f-917.44f)/7.56f);
        for(size_t i=0;i<base.size();++i){
            auto& v=current[i];const V& b=base[i];auto& d=strain[i];
            v.x=b.x+hit*d.x+lift*d.X;v.y=b.y+hit*d.y+lift*d.Y;v.z=pressure.compress(i,b.z+hit*d.z+lift*d.Z,step);
        }
        return true;
    }
};

