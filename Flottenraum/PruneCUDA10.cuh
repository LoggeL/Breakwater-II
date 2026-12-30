#pragma once
// Fleet visibility only. The original arrays, global face IDs and OptiX
// geometry are not compacted or modified. One visibility flag per raster
// CTA, with a reverse map to the projection CTAs that feed it.
#include "scope/common10.cuh"
#include "Xpbd10.hpp"
#include "Gouge10.hpp"
#include "Socket10.hpp"

namespace bw { namespace cull10 {

constexpr u32 Faces=128,Vertices=256,MaxSkins=128;
constexpr u32 keepAll=~0u, onlyZero=~1u;
struct Bounds {v3 mid,half;};
struct Cell {
    Bounds box;
    u32 actor=keepAll;
    int skin=-1;
    float extra=0.f;
    int after=0;
    u32 opens=0,closes=~0u;
    HD bool mayBeZero(int frame)const{return u32(frame)<opens||u32(frame)>=closes;}
};
struct Stamp {int frame;u32 key[MaxSkins];};
struct Frustum {
    v3 eye,n[5];
    float d[5];

    // View::project uses a constant w of one for both shadow fields.
    // In particular, CUDA has no 48 km far plane. Include the whole slab
    // down to the eye plus a pixel of margin on all four image edges.
    explicit Frustum(const View& v):eye(v.eye){
        n[0]=v.d;d[0]=0.f;
        const v3 side[4]={v.r,-v.r,-v.u,v.u};
        const float q[4]={v.cx+1.f,float(v.width)+1.f-v.cx,v.cy+1.f,float(v.height)+1.f-v.cy};
        const float f=std::abs(v.focal);
        for(int i=0;i<4;i++){
            // Keep degenerate or invalid camera inputs on the old path.
            if(!(f>1.e-6f&&std::isfinite(f))){n[i+1]=v3();d[i+1]=0.f;continue;}
            n[i+1]=side[i]*(v.focal<0.f?-1.f:1.f);
            if(!v.ortho)n[i+1]+=v.d*(q[i]/f);
            d[i+1]=v.ortho?q[i]/f:0.f;
        }
    }
    HD static v3 mag(v3 a){return v3(fabsf(a.x),fabsf(a.y),fabsf(a.z));}
    HD bool sees(const Pose& a,const Bounds& b)const{
        const v3 p=a.point(b.mid)-eye;
        const v3 r=mag(b.mid)+b.half;
        const v3 maxp(dot(mag(from4(a.a)),r),dot(mag(from4(a.b)),r),dot(mag(from4(a.c)),r));
        const v3 pad=v3(.5f)+(mag(v3(a.a.w,a.b.w,a.c.w))+mag(eye)+maxp)*1.e-5f;
        for(int k=0;k<5;k++){
            const v3 axis=n[k];
            const v3 local=from4(a.a)*axis.x+from4(a.b)*axis.y+from4(a.c)*axis.z;
            // Test the support of the oriented cell under the full affine
            // pose, including any shear from shutter interpolation.
            if(dot(axis,p)+d[k]+dot(mag(local),b.half)+dot(mag(axis),pad)<0.f)return false;
        }
        return true;
    }
};

// A masked face is (0,0,0). Keep the original degenerate path if its
// projected location might be inside, even with multiply-add contraction.
HD bool visible(const Cell& c,const Frustum& frustum,const Pose* poses,
                const Bounds* keys,const Stamp& tick,bool zeroVisible){
    if(c.actor==keepAll||zeroVisible)return true;
    if(c.actor==onlyZero)return false;
    Bounds b=c.box;
    if(c.skin>=0){
        const u32 key=tick.key[c.skin];
        if(key==onlyZero)return zeroVisible;
        if(key==keepAll)return true;
        b=keys[key];
    }else if(tick.frame>c.after)b.half+=v3(c.extra);
    return frustum.sees(poses[c.actor],b);
}

// Only the CPU loader sees the complete calibration tables. Record their
// outward bounds before its temporary arrays are released. No per-frame
// copy or device-to-host synchronization is needed for the masks.
struct Plan {
    struct Margin {u32 first,end;int after;float rest,all;};
    struct Skin {const xpbd10::Domain* data;u32 first;};
    std::vector<Margin> margins;
    std::vector<Skin> skins;
    std::vector<Bounds> keys;
    Stamp tick{};

    void deformation(u32 base,u32 count,int after,u32 cols,const std::vector<__half>& table){
        float r=0.f,rest=0.f;
        for(size_t j=0;j<table.size();++j){
            const float m=std::abs(__half2float(table[j]));
            if(!std::isfinite(m)){r=std::numeric_limits<float>::infinity();rest=r;break;}
            r=std::max(r,m);
            if(j+1==size_t(cols)*3)rest=r;
        }
        margins.push_back({base,base+count,after,rest+.01f,r+.01f});
    }
    void bend(u32 base,const std::vector<float4>& offset){
        float r=0.f;
        for(const auto& d:offset)r=std::max(r,vmax(Frustum::mag(from4(d))));
        margins.push_back({base,base+u32(offset.size()),0,r+.01f,r+.01f});
    }
    void skin(const xpbd10::Domain& d,const xpbd10::Binding& a){
        // Excess skins still draw normally. Domain storage is stable after
        // Library::scan and remains owned by this renderer's Cast10.
        if(skins.size()>=MaxSkins)return;
        skins.push_back({&d,u32(keys.size())});
        float sumAbs=0.f,error=0.f;
        for(size_t j=0;j<a.weights.size();j+=8){
            float s=0.f,m=0.f;
            for(size_t i=j;i<j+8;++i){s+=a.weights[i];m+=std::abs(a.weights[i]);}
            sumAbs=std::max(sumAbs,m);error=std::max(error,std::abs(s-1.f));
        }
        for(u32 key=0;key<d.h[6];++key){
            const float* t=a.box.data()+size_t(key)*6;
            v3 lo(t[0],t[1],t[2]),hi=lo;
            // Combine the current decoded cage and the adjacent key.
            for(u32 k=key;k<=std::min(key+1,d.h[6]-1);++k,t+=6){
                for(int j=0;j<2;++j){
                    const v3 p=v3(t[0],t[1],t[2])+v3(t[3],t[4],t[5])*(j?65535.f:0.f);
                    lo=v3(std::min(lo.x,p.x),std::min(lo.y,p.y),std::min(lo.z,p.z));
                    hi=v3(std::max(hi.x,p.x),std::max(hi.y,p.y),std::max(hi.z,p.z));
                }
            }
            const v3 mid=(lo+hi)*.5f;
            // Signed weights can move a point outside the cage. Expand
            // about its centre by the maximum L1 norm and sum error.
            const v3 half=(hi-lo)*(.5f*sumAbs)+Frustum::mag(mid)*(error+1.e-5f*sumAbs);
            keys.push_back(Bounds{mid,half});
        }
    }
    void sample(int frame){
        tick.frame=frame;
        for(size_t j=0;j<skins.size();++j){
            const auto& d=*skins[j].data;
            if(u32(frame)<d.h[9]||u32(frame)>=d.h[10])tick.key[j]=onlyZero;
            else if(!(d.previous>=0.f&&d.previous<float(d.h[6])))tick.key[j]=keepAll;
            else tick.key[j]=skins[j].first+u32(d.previous);
        }
    }

    struct Layout {
        std::vector<Cell> cells;
        std::vector<u32> offsets,links;
    };
    template<class Retired>
    Layout build(const std::vector<Vertex>& v,const std::vector<uint4>& t,const std::vector<u32>& actor,
                 const Socket10& plinth,const Gouge10& gouge,const xpbd10::Library& xpbd,
                 const Retired& cuts)const{
        Layout out;
        out.cells.resize((t.size()+Faces-1)/Faces);
        std::vector<std::vector<u32>> dependencies((v.size()+Vertices-1)/Vertices);
        // Intersect the live windows for every face in a cell. Outside
        // their intersection include the zero-triplet location as well.
        auto mark=[&](u32 first,u32 count,u32 begin,u32 stop){
            if(!count)return;
            for(u32 i=first/Faces;i<=(first+count-1)/Faces;++i){
                auto& b=out.cells.at(i);
                b.opens=std::max(b.opens,begin);b.closes=std::min(b.closes,stop);
            }
        };
        mark(gouge.first,u32(gouge.full.size()),0,0);
        for(const auto& r:cuts)mark(r.first,r.count,0,r.frame);
        for(const auto& r:xpbd.visibility)mark(r.first,r.count,r.begin,r.end);

        for(u32 k=0;k<out.cells.size();++k){
            auto& cell=out.cells[k];
            const u32 first=k*Faces,end=std::min(first+Faces,u32(t.size()));
            u32 loID=~0u,hiID=0,body=onlyZero;
            v3 lo(1.e30f),hi(-1.e30f);
            auto add=[&](u32 h){
                if(h>=v.size())throw std::runtime_error("Culling input index outside scene");
                auto& dep=dependencies[h/Vertices];
                if(dep.empty()||dep.back()!=k)dep.push_back(k);
                loID=std::min(loID,h);hiID=std::max(hiID,h);
                if(body==onlyZero)body=actor[h];
                else if(actor[h]!=body)body=keepAll;
                const auto p=v[h].p;
                lo=v3(std::min(lo.x,p.x),std::min(lo.y,p.y),std::min(lo.z,p.z));
                hi=v3(std::max(hi.x,p.x),std::max(hi.y,p.y),std::max(hi.z,p.z));
            };
            for(u32 j=first;j<end;++j){
                const auto f=t[j];
                if(!(f.x|f.y|f.z))cell.closes=0;
                else {add(f.x);add(f.y);add(f.z);}
                // The grazing cut may restore this pre-XPBD triplet.
                if(j>=gouge.first&&j-gouge.first<gouge.full.size()){
                    const auto g=gouge.full[j-gouge.first];
                    add(g.a);add(g.b);add(g.c);
                }
            }
            if(body==onlyZero){cell.actor=onlyZero;continue;}
            if(body==keepAll)continue;
            if(!plinth.base.empty()&&hiID>=plinth.first&&loID<plinth.first+plinth.base.size())continue;
            if(xpbd.nt&&end>xpbd.baseT){
                // Boundary groups spanning multiple domains stay unculled.
                for(size_t j=0;j<skins.size();++j){
                    const auto& d=*skins[j].data;
                    if(first>=d.face&&end<=d.face+d.nt()&&body==d.body()){
                        cell.skin=int(j);cell.actor=body;break;
                    }
                }
                continue;
            }
            float rest=0.f,full=0.f;int after=0x7fffffff;
            for(const auto& m:margins)if(hiID>=m.first&&loID<m.end){
                rest=std::max(rest,m.rest);full=std::max(full,m.all);after=std::min(after,m.after);
            }
            if(!std::isfinite(full))continue;
            cell.box={(lo+hi)*.5f,(hi-lo)*.5f+v3(rest)};
            cell.extra=full-rest;cell.after=after;cell.actor=body;
        }
        // Keep a vertex page if ANY surviving triangle block references it,
        // including vertices outside the view whose edges cross the image.
        out.offsets.reserve(dependencies.size()+1);
        for(const auto& d:dependencies){
            out.offsets.push_back(u32(out.links.size()));
            out.links.insert(out.links.end(),d.begin(),d.end());
        }
        out.offsets.push_back(u32(out.links.size()));
        return out;
    }
};

// The two small mask kernels execute on the same stream as skinning and
// rasterization. No per-view allocation, queue readback or host polling.
static __global__ void classify(Scene s,const __grid_constant__ Frustum frustum,
                               const __grid_constant__ Stamp tick,const Cell* cells,
                               const Bounds* keys,u32* mask,u32 n){
    const u32 i=blockDim.x*blockIdx.x+threadIdx.x;
    if(i>=n)return;
    const auto c=cells[i];
    const bool zero=c.mayBeZero(tick.frame)&&frustum.sees(s.poses[s.object[0]],Bounds{s.verts[0].p,v3()});
    mask[i]=visible(c,frustum,s.poses,keys,tick,zero);
}

static __global__ void projectPages(const u32* offsets,const u32* links,const u32* faces,u32* pages,u32 n){
    const u32 id=(blockIdx.x*blockDim.x+threadIdx.x)>>5u;
    if(id>=n)return;
    const u32 lane=threadIdx.x&31u;
    const u32 end=offsets[id+1];
    // Page zero services (0,0,0) indices after a cut or a reverse seek.
    bool keep=id==0;
    for(u32 j=offsets[id];!keep&&j<end;j+=32)
        keep=__any_sync(0xffffffffu,j+lane<end&&faces[links[j+lane]]!=0);
    if(!lane)pages[id]=keep;
}

struct Raster:Plan {
    Array<Cell> boxes;
    Array<Bounds> samples;
    Array<u32> offsets,links,faces,pages;
    void upload(const Layout& l){
        boxes.attach(l.cells);samples.attach(keys);
        offsets.attach(l.offsets);links.attach(l.links);
        faces.alloc(l.cells.size());pages.alloc(l.offsets.size()-1);
    }
    template<bool Clip=false> void draw(const Scene& scene,const Pass& pass,float4 plane={})const{
        if(!boxes.p){bw::draw<Clip>(scene,pass,plane);return;}
        classify<<<(u32(faces.n)+127u)/128u,128>>>(scene,Frustum(pass.cam),tick,boxes.p,samples.p,faces.p,u32(faces.n));
        projectPages<<<(u32(pages.n)+7u)/8u,256>>>(offsets.p,links.p,faces.p,pages.p,u32(pages.n));
        CUDA(cudaGetLastError());
        bw::draw<Clip,true>(scene,pass,plane,faces.p,pages.p);
    }
};
}} // namespace bw::cull10
