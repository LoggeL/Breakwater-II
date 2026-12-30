#pragma once
#include "../Deck10.hpp"
#include "../Gouge10.hpp"
#include "../Socket10.hpp"
#include "../clear10/launch15.hpp"
// Fleet deformation, turret skins and recorded debris. Film frames are zero
// based throughout. Only the original vertex positions are needed on device
// to restore a pose after an arbitrary seek.
#include "common10.cuh"
#include "xpbd10.cuh"
#include "../Xpbd10.hpp"
#include "../PruneCUDA10.cuh"
#include <memory>
#include <string>
#include <limits>
#include <utility>

namespace bw {
namespace cast_detail10 {

inline void require(bool ok,const std::string& msg){
    if(!ok)throw std::runtime_error("Cast10: "+msg);
}

// Narrow reader for the two generated arrays of objects: support.ranges and
// retire.intervals. Skip quoted labels, escaped characters and nested arrays.
inline size_t property(const std::string& s,const char *name){
    std::string key="\""+std::string(name)+"\"";
    size_t i=s.find(key);
    require(i!=std::string::npos,"missing field "+key);
    i=s.find_first_not_of(" \t\r\n",i+key.size());
    require(i<s.size()&&s[i]==':',"invalid field "+key);
    i=s.find_first_not_of(" \t\r\n",i+1);
    require(i<s.size(),"truncated field "+key);
    return i;
}
inline u32 number(const std::string& s,const char *name){
    size_t i=property(s,name);
    require(s[i]>='0'&&s[i]<='9',"expected unsigned integer");
    u64 v=0;
    while(i<s.size()&&s[i]>='0'&&s[i]<='9'){
        v=v*10+unsigned(s[i++]-'0');
        require(v<=0xffffffffull,"integer overflow in metadata");
    }
    i=s.find_first_not_of(" \t\r\n",i);
    require(i<s.size()&&(s[i]==','||s[i]=='}'),"invalid integer in metadata");
    return static_cast<u32>(v);
}
inline std::vector<std::string> records(const fs::path& file,const char *key){
    const auto size=fs::file_size(file);
    require(size>0&&size<=16*1024*1024,"invalid size of "+file.string());
    std::string s(size_t(size),'\0');
    std::ifstream in(file,std::ios::binary);
    require(bool(in.read(s.data(),std::streamsize(size))),"cannot read "+file.string());
    size_t i=property(s,key);
    require(s[i++]=='[',"expected array in "+file.string());
    std::vector<std::string> result;
    for(;;){
        i=s.find_first_not_of(" \t\r\n",i);
        require(i<s.size(),"unterminated array in "+file.string());
        if(s[i]==']')return result;
        require(s[i]=='{',"expected object in "+file.string());
        size_t first=i;
        unsigned level=0;
        bool quoted=false;
        for(;i<s.size();++i){
            char c=s[i];
            if(quoted&&c=='\\'){++i;continue;}
            if(c=='"'){quoted=!quoted;continue;}
            if(quoted)continue;
            if(c=='{')++level;
            if(c=='}'&&--level==0){++i;break;}
        }
        require(level==0&&!quoted,"unterminated object in "+file.string());
        result.push_back(s.substr(first,i-first));
        i=s.find_first_not_of(" \t\r\n",i);
        require(i<s.size()&&(s[i]==','||s[i]==']'),"missing array delimiter");
        if(s[i]==',')++i;
    }
}

template<class T> inline void read(std::istream& f,T *out,size_t count){
    if(count)require(bool(f.read(reinterpret_cast<char*>(out),std::streamsize(sizeof(T)*count))),
                     "truncated deformation table");
}
template<class T> inline std::vector<T> arrayFile(const fs::path& path,size_t limit=16000000){
    const auto bytes=fs::file_size(path);
    require(bytes%sizeof(T)==0&&bytes/sizeof(T)<limit,"invalid record count in "+path.string());
    return bw::load<T>(path,size_t(bytes/sizeof(T)));
}

struct Part {u32 start,stride,offset,count,first,nv,triangle,nt;};
struct Sample {float4 pSize,q;};
struct Cut {u32 frame,first,count,backup;bool hidden;};
struct Weight {u32 a,b;float u;};
struct Basis {Weight w[5];};
static_assert(sizeof(Part)==32&&sizeof(Sample)==32&&sizeof(__half)==2,"Cast10 file layout");
static_assert(sizeof(float4)==16&&sizeof(uint4)==16&&sizeof(v3)==12,"Cast10 device layout");

HD v3 delta(const __half *table,u32 index){
    const __half *p=table+3u*index;
    return v3(__half2float(p[0]),__half2float(p[1]),__half2float(p[2]));
}
// The layer lives in the high byte of the uploaded slot, eliminating another
// global lookup. Delta records are packed triples, with a six-byte stride.
__global__ void buckle(Vertex *v,const v3 *rest,const u32 *ids,const __half *table,
                       Basis weights,u32 base,u32 count){
    u32 i=blockDim.x*blockIdx.x+threadIdx.x;
    if(i>=count)return;
    const u32 encoded=ids[i],s=encoded&0x00ffffffu;
    const Weight w=weights.w[encoded>>24];
    v[base+i].p=rest[i]+mix(delta(table,w.a+s),delta(table,w.b+s),w.u);
}
__global__ void bend(Vertex *v,const float4 *rest,const float4 *offset,u32 base,u32 count,float f){
    u32 i=blockDim.x*blockIdx.x+threadIdx.x;
    if(i>=count)return;
    const float4 d=offset[i];
    v[base+i].p=from4(rest[i])+from4(d)*(1.f-smooth(d.w,d.w+7.f,f));
}

struct Station {u32 id,layer;std::vector<v3> displacement;};
struct Shape {
    std::vector<float> times;
    std::vector<Station> hardware;
    Array<v3> rest;
    Array<u32> slots;
    Array<__half> table;
    u32 base=0,rows=0,cols=0,steps=0,count=0;
    int first=0,last=0;
    int cached=-1;

    Basis weights(float frame)const{
        Basis result{};
        for(u32 row=0;row<rows;++row){
            const float *t=times.data()+row*steps;
            u32 k=0;
            while(k+2<steps&&frame>=t[k+1])++k;
            const float u=std::clamp((frame-t[k])/(t[k+1]-t[k]),0.f,1.f);
            result.w[row]=Weight{k*cols,(k+1)*cols,u};
        }
        return result;
    }
    void loadShape(const fs::path& dir,bool support,const std::vector<Vertex>& v,
                   const std::vector<u32>& bodies,int nb,cull10::Plan* bounds){
        const auto path=dir/(support?"support.bin":"strain.bin");
        if(!fs::exists(path))return;
        std::ifstream file(path,std::ios::binary);
        u32 h[8]={};
        read(file,h,8);
        require(h[0]==(support?0x30315058u:0x30315253u)&&h[1]==1&&h[2]>0&&h[2]<=v.size()&&
                h[3]>0&&h[3]<=0x01000000u&&h[4]>=2&&h[4]<=160&&h[5]>0&&h[5]<=5&&
                h[6]==u32(nb)&&h[7]==3,"invalid header in "+path.string());
        count=h[2];cols=h[3];steps=h[4];rows=h[5];
        const size_t n=size_t(cols)*steps;
        require(n<16777216&&fs::file_size(path)==4*(8ull+rows*steps+2ull*nb+count)+6*n,
                "invalid payload in "+path.string());
        times.resize(rows*steps);read(file,times.data(),times.size());
        for(u32 k=0;k<times.size();++k){
            const float f=times[k];
            require(std::isfinite(f)&&f>=0.f&&f<1.e8f&&(k%steps==0||f>times[k-1]),"bad key times");
        }
        first=int(std::floor(*std::min_element(times.begin(),times.end())));
        last=int(std::ceil(*std::max_element(times.begin(),times.end())));
        std::vector<u32> stations(2*size_t(nb)),lookup(count);
        read(file,stations.data(),stations.size());read(file,lookup.data(),lookup.size());
        require(*std::max_element(lookup.begin(),lookup.end())<cols,"bad displacement index");
        if(support){
            const auto ranges=records(dir/"support.json","ranges");
            require(ranges.size()==rows,"wrong number of XPBD groups");
            base=number(ranges.front(),"vertex");
            require(size_t(base)+count<=v.size(),"XPBD vertices outside fleet");
            u32 cursor=0;
            for(u32 layer=0;layer<rows;++layer){
                const auto& range=ranges[layer];
                const u32 start=number(range,"vertex"),length=number(range,"nv");
                require(start==base+cursor&&length&&length<=count-cursor,"invalid XPBD range");
                for(u32 j=0;j<length;++j)lookup[cursor+j]|=layer<<24;
                cursor+=length;
            }
            require(cursor==count,"XPBD ranges do not cover the map");
        }else{
            for(u32 j=0;j<count;++j){
                if(bodies[j]>=rows)throw std::runtime_error("Cast10: P9 vertex outside hull");
                lookup[j]|=bodies[j]<<24;
            }
        }
        std::vector<__half> halfs(3*n);read(file,halfs.data(),halfs.size());
        // Retain just the physical station samples required on the CPU.
        // Every other deformation sample is consumed on the default stream.
        for(int i=0;i<nb;++i){
            const u32 layer=stations[2*i],s=stations[2*i+1];
            require(layer<rows&&s<cols,"invalid station index");
            if(!s)continue;
            require(!support&&i>=int(rows),"invalid station parent");
            Station st{u32(i),layer,{}};
            st.displacement.reserve(steps);
            for(u32 k=0;k<steps;++k)st.displacement.push_back(delta(halfs.data(),k*cols+s));
            hardware.push_back(std::move(st));
        }
        std::vector<v3> positions(count);
        for(u32 i=0;i<count;++i)positions[i]=v[base+i].p;
        if(bounds)bounds->deformation(base,count,first,cols,halfs);
        slots.attach(lookup);table.attach(halfs);rest.attach(positions);
    }
    void move(Pose *p,float when)const{
        if(hardware.empty()||when<first)return;
        const Basis keys=weights(when);
        for(const auto& st:hardware){
            Pose& joint=p[st.id];
            const v3 row=from4(joint.a);
            if(dot(row,row)<1.e-6f)continue;
            const Weight w=keys.w[st.layer];
            const u32 k=w.a/cols;
            const v3 d=p[st.layer].dir(mix(st.displacement[k],st.displacement[k+1],w.u));
            joint.a.w+=d.x;joint.b.w+=d.y;joint.c.w+=d.z;
        }
    }
    void deform(Vertex *v,int frame){
        if(!count)return;
        const int tick=std::clamp(frame,first,last);
        if(tick==cached)return;
        if(tick!=first||cached!=-1){
            buckle<<<(count+255u)/256u,256>>>(v,rest.p,slots.p,table.p,weights(float(tick)),base,count);
            CUDA(cudaGetLastError());
        }
        cached=tick;
    }
};


inline bool finite4(float4 a){
    return std::isfinite(a.x)&&std::isfinite(a.y)&&std::isfinite(a.z)&&std::isfinite(a.w);
}
inline Pose invisible(){
    Pose r{};r.c.w=-1.e5f;return r;
}
inline Pose samplePose(const Sample& A,const Sample& B,float t){
    const float s=blend(A.pSize.w,B.pSize.w,t);
    if(s<.0001f)return invisible();
    const v3 p=mix(from4(A.pSize),from4(B.pSize),t);
    // Recorded XYZW quaternions have already been sign-unwrapped by the
    // exporter. Preserve the same normalized interpolation as the Metal pass.
    const v3 v=mix(from4(A.q),from4(B.q),t);
    const float w=blend(A.q.w,B.q.w,t);
    const float inv=1.f/std::sqrt(std::max(1.e-12f,dot(v,v)+w*w));
    const float a=v.x*inv,c=v.y*inv,h=v.z*inv,d=w*inv,r=2.f*s;
    return Pose{make_float4(s-r*(c*c+h*h),r*(a*c-h*d),r*(a*h+c*d),p.x),
                make_float4(r*(a*c+h*d),s-r*(a*a+h*h),r*(c*h-a*d),p.y),
                make_float4(r*(a*h-c*d),r*(c*h+a*d),s-r*(a*a+c*c),p.z)};
}
} // namespace cast_detail10

class Cast10 {
    int nb_=0;
    cast_detail10::Shape hull_,mount_;
    xpbd10::Library xpbd_;
    struct SkinTables {
        Array<u32> lookup,nodes;
        Array<float> weights,box;
        Array<unsigned short> xyz;
    };
    std::unique_ptr<SkinTables[]> skins_;
    Array<uint4> intact_;
    Deck10 flightCrew_;
    Gouge10 glancing_;
    Socket10 plinth_;
    std::vector<cast_detail10::Part> parts_;
    std::vector<cast_detail10::Sample> samples_;
    std::vector<cast_detail10::Cut> cuts_;
    Array<uint4> saved_;
    Array<float4> rest_,bend_;
    u32 start_=0,amount_=0;
    int first_=0,last_=0,tick_=-1;

    void cuts(const fs::path& file,const std::vector<uint4>& triangles){
        using namespace cast_detail10;
        std::vector<uint4> original;
        for(const auto& item:records(file,"intervals")){
            const u32 frame=number(item,"first_hidden");
            const u32 start=number(item,"triangle"),count=number(item,"nt");
            require(count&&size_t(start)+count<=triangles.size()&&frame>0&&frame<0x7fffffffu,
                    "invalid replacement interval");
            for(const auto& c:cuts_)require(start>=c.first+c.count||start+count<=c.first,
                                             "overlapping replacement intervals");
            cuts_.push_back(Cut{frame,start,count,u32(original.size()),false});
            original.insert(original.end(),triangles.begin()+start,triangles.begin()+start+count);
        }
        saved_.attach(original);
    }

public:
    // Called before the renderer uploads its scene buffers. Indices of all
    // original materials, vertices, triangles and actors stay unchanged.
#ifdef BW_RT10
    void rayLayout10(raygroup10::Plan &r,const uint4 *triangles,uint4 *dst,const u32 *ids,
                     u32 nt,u32 base,u32 nv,u32 nb)const{
        r.layout(nt,base,nv,nb,ids,{hull_.base,hull_.count},{mount_.base,mount_.count},
            {plinth_.first,u32(plinth_.base.size())},{glancing_.first,u32(glancing_.full.size())},
            parts_,cuts_,xpbd_,[&](unsigned i){return triangles[i];},
            [&](unsigned out,raygroup10::Face f){dst[out]=make_uint4(f.x,f.y,f.z,f.source);});
    }
    bool shapeChanged10(raygroup10::Epoch& e,const raygroup10::Section& g)const{
        return e.changed(g,hull_.cached,mount_.cached,plinth_.key,xpbd_.domains);
    }
    bool activePatch10(const raygroup10::Section& g,u32 frame)const{
        if(g.skin<0)return true;
        const auto& d=xpbd_.domains[size_t(g.skin)];
        return frame>=d.h[9]&&frame<d.h[10];
    }
#endif
    void extend(const fs::path& home,std::vector<Vertex>& v,std::vector<uint4>& triangles,
                std::vector<u32>& bodies,std::vector<Material>& materials,int nb,cull10::Raster* bounds=nullptr){
        using namespace cast_detail10;
        require(nb_==0&&nb>0&&v.size()==bodies.size(),"invalid or repeated scene initialization");
        nb_=nb;
        const auto strain=home/"meshtest"/"strain";
        const auto dir=home/"meshtest"/"scrap";
        hull_.loadShape(strain,false,v,bodies,nb,bounds);
        mount_.loadShape(strain,true,v,bodies,nb,bounds);
        require(!mount_.count||mount_.base>=hull_.count,"overlapping deformation maps");
        if(!fs::exists(dir/"scrap.json"))return;
        parts_=arrayFile<Part>(dir/"parts.bin",20000);
        samples_=arrayFile<Sample>(dir/"poses.bin");
        const auto coat=arrayFile<Material>(dir/"material.bin",1024);
        const auto rest=arrayFile<float4>(dir/"vertex.bin");
        const auto faces=arrayFile<uint4>(dir/"triangle.bin");
        require(!parts_.empty()&&!coat.empty()&&!rest.empty()&&!faces.empty(),"empty fragment pack");
        require(size_t(nb)+parts_.size()<0x7fffffffu&&v.size()+rest.size()<0x7fffffffu&&
                triangles.size()+faces.size()<0x7fffffffu&&materials.size()+coat.size()<0x7fffffffu,
                "fragment pack exceeds renderer limits");
        for(const auto& p:parts_){
            require(p.count&&p.stride&&size_t(p.offset)+p.count<=samples_.size()&&
                    size_t(p.first)+p.nv<=rest.size()&&size_t(p.triangle)+p.nt<=faces.size()&&
                    u64(p.start)+u64(p.count-1)*p.stride<0x7fffffffull,"invalid fragment ranges");
        }
        for(const auto& k:samples_)
            if(!finite4(k.pSize)||!finite4(k.q))throw std::runtime_error("Cast10: nonfinite fragment pose");
        for(const auto& point:rest){
            if(!finite4(point)||point.w<0.f||point.w>=float(parts_.size())||float(u32(point.w))!=point.w)
                throw std::runtime_error("Cast10: invalid fragment vertex");
        }
        for(const auto& t:faces)
            if(t.x>=rest.size()||t.y>=rest.size()||t.z>=rest.size()||t.w>=coat.size())
                throw std::runtime_error("Cast10: invalid fragment triangle");
        start_=u32(v.size());amount_=u32(rest.size());
        if(fs::exists(dir/"bend.bin")){
            const auto displacement=bw::load<float4>(dir/"bend.bin",amount_);
            float minTime=1.e9f,maxTime=-1.e9f;
            for(const auto& d:displacement){
                if(!finite4(d)||std::abs(d.w)>1.e8f)
                    throw std::runtime_error("Cast10: invalid fragment bend");
                if(d.x==0.f&&d.y==0.f&&d.z==0.f)continue;
                minTime=std::min(minTime,d.w);
                maxTime=std::max(maxTime,d.w+7.f);
            }
            if(minTime<=maxTime){
                if(bounds)bounds->bend(start_,displacement);
                rest_.attach(rest);bend_.attach(displacement);
                first_=std::max(0,int(std::floor(minTime)));
                last_=std::max(first_,int(std::ceil(maxTime)));
            }
        }
        const u32 materialBase=u32(materials.size());
        materials.insert(materials.end(),coat.begin(),coat.end());
        v.resize(v.size()+rest.size());bodies.resize(bodies.size()+rest.size());
        for(u32 j=0;j<amount_;++j){
            v[start_+j]=Vertex{from4(rest[j]),v3(),0.f,0.f};
            bodies[start_+j]=u32(nb_)+u32(rest[j].w);
        }
        if(fs::exists(dir/"temper.bin")){
            auto thermal=bw::load<float2>(dir/"temper.bin",amount_);
            for(u32 j=0;j<amount_;++j){
                v[start_+j].u=thermal[j].x;
                v[start_+j].v=thermal[j].y;
            }
        }
        plinth_.initialise(bodies.data(),v.data(),start_);
        glancing_.initialise(bodies.data(),triangles.data(),v.data(),start_,u32(triangles.size()));
        flightCrew_.load(home/"meshtest/deck10",bodies.data(),start_,u32(nb_+parts_.size()));
        triangles.reserve(triangles.size()+faces.size());
        for(const auto& t:faces)
            triangles.push_back(make_uint4(t.x+start_,t.y+start_,t.z+start_,t.w+materialBase));
        xpbd_.scan(home/"meshtest/xpbd",u32(v.size()),u32(triangles.size()),u32(nb_));
        if(xpbd_.nv){
            v.resize(v.size()+xpbd_.nv);bodies.resize(bodies.size()+xpbd_.nv);
            triangles.resize(triangles.size()+xpbd_.nt);
            skins_.reset(new SkinTables[xpbd_.domains.size()]);
            xpbd_.fill(v.data(),triangles.data(),bodies.data(),nullptr,u32(nb_),materialBase,
                       [&](size_t i,const xpbd10::Binding& a){
                if(bounds)bounds->skin(xpbd_.domains[i],a);
                auto& g=skins_[i];
                g.lookup.attach(a.lookup);g.nodes.attach(a.nodes);g.weights.attach(a.weights);
                g.box.attach(a.box);g.xyz.attach(a.xyz);
            });
            std::vector<uint4> saved;
            for(auto& q:xpbd_.visibility){
                q.backup=u32(saved.size());
                saved.insert(saved.end(),triangles.begin()+q.first,triangles.begin()+q.first+q.count);
            }
            if(!saved.empty())intact_.attach(saved);
        }
        // Snapshot after applying the permanent XPBD cuts. The original flank
        // and BayStanding share one interval; seeking back keeps it masked.
        cuts(strain/"retire.json",triangles);
        if(bounds)bounds->upload(bounds->build(v,triangles,bodies,plinth_,glancing_,xpbd_,cuts_));
    }

    int extraBodies()const{return int(parts_.size())+flightCrew_.count();}

    void pose(Pose *host,float when,int frame)const{
        using namespace cast_detail10;
        hull_.move(host,when);
        plinth_.pose(host);
        xpbd_.pose(host,when,frame);
        flightCrew_.pose(host+nb_+parts_.size(),when,frame);
        for(size_t i=0;i<parts_.size();++i){
            const auto& p=parts_[i];
            Pose& dest=host[nb_+i];
            if(frame<int(p.start)||frame>int(p.start+(p.count-1)*p.stride)){
                dest=invisible();continue;
            }
            const float x=std::clamp((when-float(p.start))/float(p.stride),0.f,float(p.count-1));
            const u32 j=u32(x);
            const auto *s=samples_.data()+p.offset;
            dest=samplePose(s[j],s[std::min(j+1,p.count-1)],x-float(j));
        }
    }

    void sampleXpbd(Vertex* vertices,int frame,float when){
        for(size_t k=0;k<xpbd_.domains.size();++k){
            auto& table=xpbd_.domains[k];const auto& g=skins_[k];
            u32 stamp;
            if(!table.sample(frame,when,stamp))continue;
            uint4 info=make_uint4(table.first,table.nv(),table.nc(),stamp);
            xpbdSkin<<<(table.nv()+255u)/256u,256>>>(info,g.lookup.p,(const uint4*)g.nodes.p,
                    (const float4*)g.weights.p,g.box.p,g.xyz.p,vertices);
            CUDA(cudaGetLastError());
        }
    }
    // One resident vertex/index buffer per Cast10. All device changes are
    // ordered on stream zero before the shadow and visibility passes.
    bool meshChanged=false;
    void deform(Vertex *vertices,uint4 *indices,int frame){
        meshChanged=false;
        hull_.deform(vertices,frame);mount_.deform(vertices,frame);
        if(plinth_.rebuild(frame))CUDA(cudaMemcpyAsync(vertices+plinth_.first,plinth_.current.data(),plinth_.current.size()*sizeof(Vertex),cudaMemcpyHostToDevice,0));
        if(glancing_.rebuild(frame)){
            meshChanged=true;
            CUDA(cudaMemcpyAsync(indices+glancing_.first,glancing_.partial.data(),glancing_.partial.size()*sizeof(uint4),cudaMemcpyHostToDevice,0));
        }
        for(auto& c:cuts_){
            const bool hidden=frame>=int(c.frame);
            if(hidden==c.hidden)continue;
            meshChanged=true;
            const size_t bytes=size_t(c.count)*sizeof(uint4);
            if(hidden)CUDA(cudaMemsetAsync(indices+c.first,0,bytes,0));
            else CUDA(cudaMemcpyAsync(indices+c.first,saved_.p+c.backup,bytes,cudaMemcpyDeviceToDevice,0));
            c.hidden=hidden;
        }
        xpbd_.mask(frame,[&](const xpbd10::Window& q){
            meshChanged=true;
            const size_t bytes=size_t(q.count)*sizeof(uint4);
            if(q.hidden)CUDA(cudaMemsetAsync(indices+q.first,0,bytes,0));
            else CUDA(cudaMemcpyAsync(indices+q.first,intact_.p+q.backup,bytes,cudaMemcpyDeviceToDevice,0));
        });
        if(!bend_.p)return;
        const int time=std::clamp(frame,first_,last_);
        if(tick_==time)return;
        cast_detail10::bend<<<(amount_+255u)/256u,256>>>(vertices,rest_.p,bend_.p,start_,amount_,float(time));
        CUDA(cudaGetLastError());
        tick_=time;
    }
};
} // namespace bw
