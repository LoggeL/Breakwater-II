#pragma once
#include <array>
#include <vector>
#include <cstdint>
#include <cstring>
#include <algorithm>
#include <stdexcept>
// Reveal only the torn metal reached by the glancing contact. Production
// positions, face IDs and crushed hull vertices never change. The moving
// contact occupies frames 462 through 464.7 on the zero-based clock.
struct Gouge10 {
    struct Face{uint32_t a,b,c,m;};
    std::vector<Face> full,partial;
    std::vector<float> distance;
    int previous=465;
    unsigned first=0;
    template<class Vector4,class Vertex> void initialise(const uint32_t* body,const Vector4* tri,const Vertex* vertex,unsigned nv,unsigned nt){
        static_assert(sizeof(Vector4)==16&&sizeof(Vertex)==32,"Mesh format");
        if(nv<7000000||nt<4500000)return;
        // The glancing contact is one contiguous primitive range in BW2.
        for(unsigned j=0;j<nt;++j){
            Face f;std::memcpy(&f,&tri[j],sizeof(f));
            if(f.a>=nv||f.b>=nv||f.c>=nv)throw std::runtime_error("Invalid surface index");
            if(body[f.a]!=48u){
                if(!full.empty())break;
                continue;
            }
            if(full.empty())first=j;
            float x=0;
            for(unsigned id:{f.a,f.b,f.c}){
                float p;std::memcpy(&p,vertex+id,sizeof(float));x-=p/3.f;
            }
            full.push_back(f);
            distance.push_back(x);
        }
        partial=full;
    }
    bool rebuild(int frame){
        if(full.empty())return false;
        int now=frame>=465||frame<462?465:frame;
        if(now==previous)return false;
        previous=now;
        // A little metal is displaced ahead of the centre of the round.
        float length=now>=465?1.e5f:6.4f+(now-462)*(73.65f/2.7f);
        for(size_t j=0;j<full.size();++j)partial[j]=distance[j]<=length?full[j]:Face{};
        return true;
    }
};

