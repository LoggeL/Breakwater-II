#pragma once
#include <cstdint>
#include <vector>
#include <algorithm>
#include <stdexcept>
#include <cmath>
#include <limits>

// Platform-independent BLAS planner. Source IDs always refer to the uncut
// geometry used for material evaluation. Only the residual BLAS has motion
// baked into its positions; the others share the original local vertex stream.
namespace raygroup10 {
using U=std::uint32_t;
struct Face {U x,y,z,source;};
struct Period {U begin,end;};
struct Range {
    U first=0,count=0;
    bool touches(U i)const{return i-first<count;}
};
struct Section {
    U first=0,count=0;
    int body=-1,skin=-1;
    bool hull=false,rack=false,socket=false;
};
struct Epoch {
    int hull=-99999,rack=-99999,socket=-99999;
    float skin=-99999.f;
    template<class DomainList>
    bool changed(const Section& g,int h,int r,int s,const DomainList& skins){
        const float k=g.skin<0?0.f:skins[size_t(g.skin)].previous;
        bool dirty=(g.hull&&h!=hull)||(g.rack&&r!=rack)||(g.socket&&s!=socket)||skin!=k;
        hull=h;rack=r;socket=s;skin=k;
        return dirty;
    }
};
static_assert(sizeof(Face)==16&&sizeof(Period)==8,"Ray face layout mismatch");
struct Plan {
    std::vector<Section> sections;
    std::vector<U> vertices;
    // Ranges persist for interleaved seats and the many small actors. The
    // residual triangle's indices point to a compact world-position array.
    std::vector<Face> loose;
    std::vector<Period> periods;
    static constexpr U span=96u;
    int lastChunk=-1;
    bool fresh(U frame){
        int bin=int(frame/span);
        bool test=lastChunk!=bin;
        lastChunk=bin;return test;
    }
    template<class Parts,class Cuts,class Libraries,class Fetch,class Place>
    void layout(U total,U original,U nv,U nb,const U *owners,
                Range hull,Range rack,Range socket,Range grazes,const Parts& parts,
                const Cuts& cuts,const Libraries& xpbd,Fetch fetch,Place place){
        auto require=[](bool ok){if(!ok)throw std::runtime_error("Invalid BLAS partition");};
        require(total>=original&&total&&nb&&nv&&sections.empty());
        std::vector<std::uint8_t> changes(total);
        auto vary=[&](U i,U n){
            require(size_t(i)+n<=total);
            std::fill_n(changes.data()+i,n,std::uint8_t(1));
        };
        vary(grazes.first,grazes.count);
        for(auto g:cuts)vary(g.first,g.count);
        for(auto g:xpbd.visibility)vary(g.first,g.count);
        std::vector<U> counts(nb);
        std::vector<int> groups(nb,-1);
        auto owner=[&](U i)->int{
            // Reserve a small permanent run even for single-actor close-ups.
            if(i<1024u||i>=original||changes[i])return -1;
            const auto a=fetch(i);
            if(a.x==a.y||a.y==a.z||a.x==a.z)return -1;
            const U id=owners[a.x];
            if(id>=nb||owners[a.y]!=id||owners[a.z]!=id)return -1;
            return int(id);
        };
        for(U i=0;i<original;++i){int id=owner(i);if(id>=0)counts[id]++;}
        sections.emplace_back();
        U left=total;
        for(U id=0;id<nb;id++){
            if(counts[id]<8192u)continue;
            groups[id]=int(sections.size());
            sections.emplace_back();
            Section &t=sections.back();
            t.body=int(id);t.count=counts[id];left-=t.count;
        }
        // Large XPBD patches are local BLAS too. Update only on a new solver
        // sample; a hidden patch retains its previous shape with mask zero.
        std::vector<int> islands(xpbd.domains.size(),-1);
        for(size_t k=0;k<xpbd.domains.size();k++){
            const auto& d=xpbd.domains[k];
            if(d.nt()<8192u)continue;
            require(size_t(d.face)+d.nt()<=total&&d.face>=original&&d.body()<nb);
            islands[k]=int(sections.size());
            sections.emplace_back();
            auto& t=sections.back();
            t.count=d.nt();t.body=int(d.body());t.skin=int(k);left-=t.count;
        }
        require(left>0&&left<=total);
        sections.front().count=left;
        std::vector<U> current;
        U start=0;
        for(auto& t:sections){
            t.first=start;current.push_back(start);start+=t.count;
        }
        require(start==total);
        loose.reserve(left);periods.reserve(left);
        std::vector<U> remap(nv,~0u);
        auto slot=[&](U id)->U{
            require(id<nv);
            if(remap[id]==~0u){remap[id]=U(vertices.size());vertices.push_back(id);}
            return remap[id];
        };
        std::vector<Period> motion(parts.size());
        for(size_t k=0;k<parts.size();k++){
            auto &p=parts[k];
            motion[k]={p.start/span,(p.start+(p.count-1u)*p.stride)/span};
        }
        U seen=0;
        size_t skin=0;
        for(U i=0;i<total;i++){
            int id=owner(i),g=id<0?-1:groups[id];
            if(i>=xpbd.baseT&&skin<xpbd.domains.size()){
                while(skin<xpbd.domains.size()&&xpbd.domains[skin].face+xpbd.domains[skin].nt()<=i)skin++;
                if(skin<xpbd.domains.size()&&xpbd.domains[skin].face<=i)g=islands[skin];
            }
            const auto a=fetch(i);
            if(g<0){
                seen++;
                // Zero-area holes never become live. A changing triplet is
                // either its original index set or a zero-valued mask.
                if(a.x==a.y||a.y==a.z||a.z==a.x){
                    // XPD1 trim collapses superseded surfaces to their own
                    // first vertex. Their visibility window can restore the
                    // triplet, but never changes its zero area.
                    const bool cut=i>=xpbd.baseT&&a.x==a.y&&a.x==a.z&&a.x<nv;
                    require(!changes[i]||a.x==0u||cut);
                    continue;
                }
                const U actor=owners[a.x];
                Period life{0u,~0u};
                if(actor>=nb&&actor-nb<parts.size()&&actor==owners[a.y]&&actor==owners[a.z])life=motion[actor-nb];
                periods.push_back(life);
                loose.push_back({slot(a.x),slot(a.y),slot(a.z),i});
                continue;
            }
            auto& t=sections[size_t(g)];
            const U idx=current[size_t(g)]++;
            require(idx<t.first+t.count);
            const U refs[3]={a.x,a.y,a.z};
            for(int j=0;j<3;++j){
                const U h=refs[j];
                require(h<nv&&owners[h]==U(t.body));
                t.hull|=hull.touches(h);t.rack|=rack.touches(h);t.socket|=socket.touches(h);
            }
            place(idx,Face{a.x,a.y,a.z,i});
        }
        require(seen==left&&!loose.empty()&&loose.size()==periods.size());
        for(size_t j=1;j<sections.size();j++)require(current[j]==sections[j].first+sections[j].count);
    }
};
}

