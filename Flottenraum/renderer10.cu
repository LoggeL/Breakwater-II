// Standalone GPU renderer for Breakwater II. C++17 and CUDA, no DCC runtime.
// Run from engine10. Frame numbers are 1-based, just like the render scene.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#ifdef BW_RT10
#include "trace10/Plan.h"
#endif
#include "Seat10.hpp"
#include "Through13.hpp"
#include "Through14.hpp"
#include "Lantern10.hpp"
#include "Fuel10.hpp"
#include "Shards10.hpp"
#include "print10.cuh"
#include "scope/world10.cuh"
#ifdef _WIN32
#include <windows.h>
#include <io.h>
#include <fcntl.h>
#include "desk10.h"
#endif
#include <cstring>
#include <vector>
#include <chrono>
#include <string>
#include <iostream>
#include <sstream>
#include <fstream>
#include <memory>
#include <iomanip>
#include <filesystem>
#include <algorithm>
#include <utility>
#include <cstdlib>
#ifdef BW_RT10
#include "trace10/Host.cuh"
#endif
namespace fs=std::filesystem;
namespace bw {
using namespace std::chrono;
using Clock=steady_clock;
double elapsed(Clock::time_point t){return duration<double,std::milli>(Clock::now()-t).count();}
template<class T> void get(std::istream& f,T* p,size_t n){
    if(!f.read((char*)p,sizeof(T)*n))throw std::runtime_error("Missing or short scene data");
}
template<class T> void lerpTable(const std::vector<T>& src,T* out,int n,int first,int second,float t){
    // All fields in camera, pose and nozzle metadata are IEEE-754 floats.
    static_assert(sizeof(T)%sizeof(float)==0,"Packed float table");
    for(int i=0;i<n;++i){
        float a[sizeof(T)/4],b[sizeof(T)/4];std::memcpy(a,&src[first*n+i],sizeof(T));std::memcpy(b,&src[second*n+i],sizeof(T));
        for(size_t j=0;j<sizeof(T)/4;j++)a[j]=blend(a[j],b[j],t);
        std::memcpy(out+i,a,sizeof(T));
    }
}
float halton(int i,int base){
    float p=1,v=0;
    while(i>0){p/=base;v+=p*(i%base);i/=base;}return v;
}
struct Timer{
    cudaEvent_t a,b;Timer(){CUDA(cudaEventCreate(&a));CUDA(cudaEventCreate(&b));}
    ~Timer(){cudaEventDestroy(a);cudaEventDestroy(b);}
    void start(){CUDA(cudaEventRecord(a));}
    double stop(){CUDA(cudaEventRecord(b));CUDA(cudaEventSynchronize(b));float t=0;CUDA(cudaEventElapsedTime(&t,a,b));return t;}
};
struct Result{double ms,flow,gpu,read,encoded;u32 coverage;};
struct Options{
    std::string scene="junction";fs::path folder,externalCamera;
    int first=1,last=-1,aa=3,w=1920,shadows=3072,steps=24,repeat=1,warmup=1;
    float ev=0,shutter=1,phase=0;
    int slices=1;
    bool show=false,stats=false,cull=true;
    bool cyclesRD=false,traceThisExposure=true;
    int camera=0;
    int rays=0;
    bool pulse=true;
    float shiftX=0,shiftY=0,zoom=1.f;
    std::vector<int> frames;
};
class Renderer{
    bool fleet=false;
#ifdef BW_RT10
    beam10::Transport10 transport;
#endif
    int parents=0;
    Cast10 geometry;
    cull10::Raster visibility;
    StageEvents10 action;
    Smoke10 soot;
    Waves10 waves;
    Spray10 spray;
    Array<float> limits;
    Array<v3> primary;
    Array<uint4> gpuMasks;
    std::vector<uint4> masks;
    static constexpr int cameraSlots=19;
    std::vector<Camera> views[cameraSlots];
    float cutGate=2666.36f;
    Array<Vertex> verts;Array<uint4> indices;Array<u32> body;Array<uint2> atlas;
    Array<Engine> jets;Array<Material> mats;Array<Pose> poses;
    Array<v3> high,bloom1,bloom2,bloom3;
    Array<uchar4> img;
    Array<float4> corner;
    Array<Job> jobs;
    Array<u32> tally;
    Array<u64> zbuffer,shadow;
    cudaArray_t sky=nullptr;
    cudaTextureObject_t map=0;
    const std::vector<Camera> &track()const{
        // The studio can change lenses on a cached fleet renderer.
        if(opt.camera<0||opt.camera>=cameraSlots||views[opt.camera].empty())
            throw std::runtime_error("Missing camera data for slot "+std::to_string(opt.camera));
        return views[opt.camera];
    }
    std::vector<Pose> motion,poseTime;
    std::vector<Engine> plumes,jetTime;
    View key{};
    jetflow::Solver flow;
    Timer timer;
    int modelClock=1;
    Scene s{};Pass rasterpass{},shadows{};
    float gridWidth=0;
    int width=1920,height=816;
    deck10::Lake10 lake;
    baylight10::Lamps bayLights;
    debris10::Track sparks;
    Array<u32> scatter;
    Array<float4> deflection;
    const u32* fragments10(const Scope10& u,bool mirror){
        int f=int(u.plan.x)-1;
        if(!fleet||!sparks.active(f)||u.camera.eye.z<-.1f)return nullptr;
        const auto& cc=track();
        static_assert(sizeof(Camera)==sizeof(float)*16,"Unexpected camera stride");
        const auto xyz=[](v3 q){return debris10::V{q.x,q.y,q.z};};
        const auto& m=u.camera;
        debris10::Camera c{};
        c.eye=xyz(m.eye);c.right=xyz(m.r);c.up=xyz(m.u);c.gaze=xyz(m.d);
        c.f=m.focal;c.x=m.cx;c.y=m.cy;c.reflected=mirror;
        if(mirror){
            const auto& a=poseTime[0];
            c.deckN={a.a.z,a.b.z,a.c.z};
            c.clipCentre=debris10::dot3(c.deckN,debris10::V{a.a.w,a.b.w,a.c.w})-22.978f;
        }
        int lo=f>0&&cc[f].shutter>=0.f?f-1:f;
        int hi=f+1<N()&&cc[f+1].shutter>=0.f?f+1:f;
        float a[16],b[16];
        std::memcpy(a,&cc[lo],sizeof(a));std::memcpy(b,&cc[hi],sizeof(b));
        float inv=1.f/float(std::max(1,hi-lo));
        c.derivatives(a,b,inv,c.f/cc[f].focal);
        float tick=(action.clocks[hi].x-action.clocks[lo].x)*inv;
        sparks.raster(c,m.width,m.height,f,u.stamp.z-action.clocks[f].x,tick,fabsf(cc[f].shutter)*opt.shutter,opt.aa);
        size_t n=sparks.packed.size();
        if(n<=1)return nullptr;
        if(n>scatter.n)scatter.alloc(std::max<size_t>(1u<<17,n+n/4u));
        CUDA(cudaMemcpy(scatter.p,sparks.packed.data(),n*sizeof(u32),cudaMemcpyHostToDevice));
        return scatter.p;
    }
    float reflectDeck10(Scope10 view,int sample){
        // Reuse visibility and linear-light scratch in stream order. The
        // main raster rebuilds all of it after the HDR pyramid is complete.
        Pass off=rasterpass;
        float4 clip{};
        float gain=deck10::mirror10(poseTime[0],off.cam,clip);
        if(gain<=0.f)return 0.f;
        int w=off.cam.width,h=off.cam.height;
        off.count=tally.p+2*view.plan.y+sample;
        view.camera=off.cam;view.dim.x=w;view.dim.y=h;view.weather.w=-1.f;
        lake.ensure(w,h);
        projectedJets10(off.cam,jetTime,lake.masks);lake.gpuMasks.put(lake.masks.data());
        visibility.draw<true>(s,off,clip);
        footprint10<<<grids(w,h),dim3(16,16)>>>(s,off,shadows,view,waves.sample(),limits.p,primary.p,0);
        CUDA(cudaGetLastError());
        auto chips=fragments10(view,true);
        war10<<<grids(w,h),dim3(16,16)>>>(s,view,flow.field(),lake.gpuMasks.p,limits.p,primary.p,soot.sample(),waves.sample(),nullptr,chips,nullptr,lake.first());
        CUDA(cudaGetLastError());
        lake.develop();
        return gain;
    }
    void uploadEnvironment(const fs::path& path){
        int w=s.cfg.sw,h=s.cfg.sh;
        auto raw=load<v3>(path,size_t(w)*h);
        std::vector<float4> rgb(w*h);
        for(int i=0;i<w*h;++i)rgb[i]=with4(raw[i],1);
        cudaChannelFormatDesc desc=cudaCreateChannelDesc<float4>();
        CUDA(cudaMallocArray(&sky,&desc,w,h));
        CUDA(cudaMemcpy2DToArray(sky,0,0,rgb.data(),w*sizeof(float4),w*sizeof(float4),h,cudaMemcpyHostToDevice));
        cudaResourceDesc r{};r.resType=cudaResourceTypeArray;r.res.array.array=sky;
        cudaTextureDesc t{};t.addressMode[0]=cudaAddressModeWrap;t.addressMode[1]=cudaAddressModeClamp;
        t.filterMode=cudaFilterModeLinear;t.readMode=cudaReadModeElementType;t.normalizedCoords=1;
        CUDA(cudaCreateTextureObject(&map,&r,&t,nullptr));s.env=map;
    }
public:
    Options opt;
    float yaw=0,pitch=0,zoom=1.f,dx=0.f,dy=0.f;
    std::vector<uchar4> pixels;
    int W()const{return width;}int H()const{return height;}
    int N()const{return s.cfg.nf;}
#ifdef BW_RT10
    size_t rebuilds()const{return transport.rebuilds;}
    size_t refits()const{return transport.refits;}
#endif
    explicit Renderer(Options o):opt(o){
        auto start=Clock::now();
        cudaDeviceProp p{};CUDA(cudaGetDeviceProperties(&p,0));
        std::cout<<"DEVICE "<<p.name<<" SM "<<p.major<<"."<<p.minor<<"\n";
        size_t freeB=0,totalB=0;
        CUDA(cudaMemGetInfo(&freeB,&totalB));
        if(freeB<1500ull*1024*1024)throw std::runtime_error("Less than 1500 MiB of free GPU memory");
        fleet=opt.scene=="fleet";
        if(!fleet&&opt.scene!="junction"&&opt.scene!="underwing")throw std::runtime_error("Scene must be fleet, junction or underwing");
        if(opt.camera<0||opt.camera>=(fleet?cameraSlots:1)||opt.camera==14||opt.camera==15)throw std::runtime_error("No such camera");
        yaw=opt.shiftX;pitch=opt.shiftY;zoom=opt.zoom;
        fs::path home=fs::current_path(),root=home/"meshtest"/opt.scene;
        const auto tracks=home/"meshtest/tracks";
        std::ifstream header(root/"scene.dat",std::ios::binary);
        Config& g=s.cfg;
        get(header,&g,1);get(header,&s.sun,1);
#ifdef BW_RT10
        const int baseTriangles10=g.nt;
#endif
        if(g.version!=10||g.nv<1||g.nv>15000000||g.nf<1||g.nf>9000||g.nb<1||g.nb>4096||g.nm<1||g.nm>4096||g.ne<0||g.ne>128||g.nt<1||g.nt>12000000)throw std::runtime_error("Incorrect input layout");
        std::vector<Material> material(g.nm);
        get(header,material.data(),g.nm);
        parents=g.nb;
        plumes.resize(g.nf*g.ne);get(header,plumes.data(),plumes.size());
        jetTime.resize(g.ne);jets.alloc(g.ne);s.gas=jets.p;
        views[0]=load<Camera>((fleet?tracks:root)/"camera.bin",g.nf);
        motion=load<Pose>(root/"poses.bin",g.nf*g.nb);
        if(fleet){
            if(fs::exists(tracks/"principal.bin"))views[0]=load<Camera>(tracks/"principal.bin",g.nf);
            views[1]=load<Camera>(tracks/"cameraB.bin",g.nf);
            for(int i=2;i<17;i++)if(i<14||i==16)views[i]=load<Camera>(home/"meshtest/angles"/("camera"+std::string(1,'A'+i)+".bin"),g.nf);
            auto angles=home/"meshtest/angles";
            if(fs::is_regular_file(angles/"cameraU.bin"))
                views[18]=load<Camera>(angles/"cameraU.bin",g.nf);
            if(fs::is_regular_file(angles/"cameraS.bin")){
                views[17]=load<Camera>(angles/"cameraS.bin",g.nf);
                std::ifstream gate(angles/"immerse.txt");float v;
                if((gate>>v)&&v>=0&&v<g.nf-1)cutGate=v;
            }
            const auto heave=load<Pose>(tracks/"heave.bin",2*g.nf);
            for(int f=0;f<g.nf;++f)std::memcpy(&motion[f*g.nb+6],&heave[f*2],sizeof(Pose)*2);
            action.prepare(home,g,motion.data());
            auto mesh=load<Vertex>(root/"vertex.bin",g.nv);
            auto tri=load<uint4>(root/"triangle.bin",g.nt);
            auto who=load<u32>(root/"body.bin",g.nv);
            seat10::fit(home/"meshtest/strain/seat.bin",mesh.data(),g.nv,motion.data(),g.nb,g.nf);
            geometry.extend(home,mesh,tri,who,material,parents,opt.cull?&visibility:nullptr);
            g.nv=int(mesh.size());g.nt=int(tri.size());g.nm=int(material.size());g.nb+=geometry.extraBodies();
            if(mesh.size()!=who.size()||g.nv>15000000||g.nt>12000000||g.nb>30000)throw std::runtime_error("Invalid combined stage");
            verts.attach(mesh);indices.attach(tri);body.attach(who);
        }else{
            verts.input(root/"vertex.bin",g.nv);indices.input(root/"triangle.bin",g.nt);body.input(root/"body.bin",g.nv);
        }
        if(!opt.externalCamera.empty())views[opt.camera]=load<Camera>(opt.externalCamera,g.nf);
        if(views[opt.camera].empty())throw std::runtime_error("Missing camera data");
        poseTime.resize(g.nb);poses.alloc(g.nb);s.poses=poses.p;
        s.verts=verts.p;s.tri=indices.p;s.object=body.p;
        mats.attach(material);s.mat=mats.p;
        uploadEnvironment(root/"env.bin");
        atlas.input(fs::path("meshtest")/"tiles"/"atlas.bin",((4*g.aw*g.aw-1)/3)*g.nl);s.tiles=atlas.p;
        width=o.w;height=width*17/40;
        if(width%160 || width<320 || width>3840 || o.shadows>8192 || o.shadows<512)throw std::runtime_error("Bad render extent");
        int area=width*height,sm=o.shadows;
        img.alloc(area);high.alloc(area);
        bloom1.alloc(area/16);bloom2.alloc(area/16);bloom3.alloc(area/16);
        pixels.resize(area);
        zbuffer.alloc(area);shadow.alloc(size_t(sm)*sm*(fleet?2:1));corner.alloc(g.nv);
        // The 405 m key can queue over 22 million tiles at 8192. Only enlarge
        // the scratch queue above 5792, leaving standard render sizes unchanged.
        jobs.alloc(fleet?std::max(1u<<24,u32(sm)*u32(sm)/2u):1u<<23);
        tally.alloc(4*std::max(o.aa,9));
        masks.resize(((width+15)/16)*((height+15)/16));gpuMasks.alloc(masks.size());
        if(fleet){
            primary.alloc(area);limits.alloc(area);deflection.alloc(area);
            bayLights.read(home/"meshtest/tracks/bayPoint10.f32");
            sparks.load(home/"meshtest/tracks/embers.bin",g.nf);
            sparks.entry(motion.data(),parents,opt.cyclesRD);
            waves.init(home);soot.init(home,opt.pulse);spray.init(home,width,height,motion.data(),s.cfg.nf,parents);
            spray.setTide(waves.sample().tide);
        }
        key.d=-unit(s.sun.d);key.r=unit(cross(key.d,v3(0,0,1)));key.u=unit(cross(key.r,key.d));
        // Static directional-light frustum avoids a sliding shadow grid.
        v3 centre=opt.scene=="underwing"?v3(-524,-215,-240):v3(40,0,48);
        key.eye=centre-key.d*3600;key.width=key.height=sm;key.cx=key.cy=.5f*sm;key.nearz=1;key.ortho=true;
        gridWidth=opt.scene=="underwing"?1552.f:2020.f;
        key.focal=sm/gridWidth;
        rasterpass={View{},zbuffer.p,corner.p,jobs.p,tally.p,u32(jobs.n)};
        shadows={key,shadow.p,corner.p,jobs.p,tally.p+1,u32(jobs.n)};
        std::cout<<"SCENE "<<opt.scene<<" "<<g.nv<<" verts "<<g.nt<<" triangles "<<g.nf<<" frames "<<g.nb<<" bodies "<<g.ne<<" thrusters\n";
        std::cout<<"RESOLUTION "<<width<<"x"<<height<<" AA "<<opt.aa<<" shadow "<<sm<<" steps "<<o.steps<<"\n";
        if(o.steps>0)flow.init();
#ifdef BW_RT10
        if(opt.rays){
            if(!fleet){primary.alloc(area);limits.alloc(area);}
            transport.setup(s,home/"build/Walk.ptx",width,height,opt.rays,geometry,baseTriangles10,parents);
        }
#endif
        CUDA(cudaDeviceSynchronize());
        size_t left;CUDA(cudaMemGetInfo(&left,&totalB));
        std::cout<<"LOAD_MS "<<elapsed(start)<<" VRAM_DELTA_MB "<<((double(freeB)-left)/(1024.*1024.))<<"\n";
    }
    ~Renderer(){if(map)cudaDestroyTextureObject(map);if(sky)cudaFreeArray(sky);}
    Result drawFrame(int frame,bool output){
        const bool tracing=opt.rays&&opt.traceThisExposure;
#ifdef BW_RT10
        if(opt.rays&&!tracing){transport.count=0;transport.lastFrame=-100;}
#endif
        auto t0=Clock::now();
        if(frame<1 || frame>N())throw std::runtime_error("Frame outside camera range");
        timer.start();
        if(opt.steps>0){
            if(frame<modelClock||frame>modelClock+30){
                modelClock=frame<=30?1:frame;
                flow.init((modelClock-1)/24.);
            }
            if(frame>modelClock)flow.advance((frame-modelClock)/24.f);
        }
        if(fleet){
            int current=frame-1,b=std::clamp(current+(opt.phase<0?-1:1),0,N()-1);
            float tm=action.clocks[current].x+fabsf(opt.phase)*(action.clocks[b].x-action.clocks[current].x);
            waves.update(tm);geometry.deform(verts.p,indices.p,current);
        }
        modelClock=frame;
        double adv=timer.stop();timer.start();
        CUDA(cudaMemsetAsync(high.p,0,high.n*sizeof(v3)));
        int aa=opt.aa;
        if(fleet)CUDA(cudaMemsetAsync(tally.p+2*aa,0,sizeof(u32)*2*aa));
        const auto& cameras=track();
        int f=frame-1;
        Scope10 u{};
        u.dim=make_uint4(width,height,opt.shadows,s.cfg.ne);
        u.plan=make_uint4(frame,aa,opt.steps,unsigned(fleet));
        u.weather=make_float4(1,opt.scene=="underwing"?.488f:.645f,1,1);
        u.sun=s.sun;
        u.stamp.x=s.sun.exposure+opt.ev;
        for(int sample=0;sample<aa;sample++){
            float fraction=(sample+.5f)/aa-.5f;
            float clock=frame-1+opt.phase+fraction*fabsf(cameras[frame-1].shutter)*opt.shutter;
            int k=std::clamp(int(floorf(clock)),0,N()-2);
            float interp=clock-k;
            Camera cam;
            if(cameras[k+1].shutter<0){
                if(f<=k&&k>0&&cameras[k].shutter>=0)lerpTable(cameras,&cam,1,k-1,k,interp+1.f);
                else if(f>k&&k+2<N()&&cameras[k+2].shutter>=0)lerpTable(cameras,&cam,1,k+1,k+2,interp-1.f);
                else cam=cameras[f];
            }else lerpTable(cameras,&cam,1,k,k+1,interp);
            lerpTable(motion,poseTime.data(),parents,k,k+1,interp);
            lerpTable(plumes,jetTime.data(),s.cfg.ne,k,k+1,interp);
            if(fleet){
                for(int i=0;i<parents;i++){
                    auto a=from4(motion[parents*k+i].a),b=from4(motion[parents*(k+1)+i].a);
                    if((dot(a,a)<.01f)!=(dot(b,b)<.01f))poseTime[i]=motion[parents*f+i];
                }
                for(int i=0;i<s.cfg.ne;i++){
                    auto a=plumes[s.cfg.ne*k+i].gain,b=plumes[s.cfg.ne*(k+1)+i].gain;
                    if(std::min(a,b)<.001f)jetTime[i]=plumes[s.cfg.ne*f+i];
                }
                geometry.pose(poseTime.data(),clock,f);
                geometry.sampleXpbd(verts.p,f,clock);
                if(opt.cull)visibility.sample(f);
                auto& ev=action;
                auto row=ev.samples.data();
                lerpTable(ev.rounds,row,16,k,k+1,interp);
                lerpTable(ev.contacts,row+16,32,k,k+1,interp);
                lerpTable(ev.flash,row+48,32,k,k+1,interp);
                clear10::launch15(clock,poseTime.data(),row,motion.data(),parents,ev.rounds.data());
                through13::expose(clock,f,row,ev.rounds.data(),motion.data(),parents,opt.cyclesRD);
                // rounds.solo disables object blur. Keep the requested phase and sample the moving AV root.
                through14::expose(double(f)+opt.phase,f,row,ev.rounds.data(),poseTime.data(),parents,opt.cyclesRD);
                u.stamp.y=clock;
                u.stamp.z=blend(ev.clocks[k].x,ev.clocks[k+1].x,interp);
                if(parents>7){
                    int mark=u.stamp.z<-60.f?7:6;
                    Pose ring=poseTime[mark],l0=motion[parents*k+mark],l1=motion[parents*(k+1)+mark];
                    float inv=1.f/std::max(.003f,ev.clocks[k+1].x-ev.clocks[k].x);
                    u.bell=make_float4(ring.a.w,ring.b.w,ring.c.w,(l1.c.w-l0.c.w)*inv);
                    u.axis=make_float4(ring.a.z,ring.b.z,ring.c.z,(l1.b.w-l0.b.w)*inv);
                }
                u.stamp.w=blend(ev.waveTime[k].y,ev.waveTime[k+1].y,interp);
                u.counts=ev.eventList(row,poseTime.data(),f,u.stamp.z);
                unsigned count=u.counts.y;
                bayLights.pulse(poseTime[0],clock,ev.clocks,row,count);
                crown10::expose(poseTime[5],clock,opt.cyclesRD,row,count);
                fuel10::stoke(poseTime.data(),clock,10.f+24.f*(u.stamp.z-ev.clocks[672].x),row,count);
                u.counts.y=count;
                ev.gpu.put(row);u.events=ev.gpu.p;
            }
            for(auto& e:jetTime){e.d=unit(e.d);e.u=unit(e.u-e.d*dot(e.u,e.d));}
            poses.put(poseTime.data());jets.put(jetTime.data());
            v3 front=unit(cam.gaze+cam.right*yaw+cam.up*pitch);
            v3 right=unit(cross(front,cam.up)),up=unit(cross(right,front));
            cam.eye=cam.eye+right*dx+up*dy;
            float jx=aa==1?0.f:halton(sample+1,2)-.5f,jy=aa==1?0.f:halton(sample+1,3)-.5f;
            float scale=width/1920.f;
            rasterpass.cam={cam.eye,right,up,front,cam.focal*scale*zoom,(960.f+cam.x)*scale+jx,(408.f+cam.y)*scale+jy,.24f,width,height,false};
            projectedJets10(rasterpass.cam,jetTime,masks);gpuMasks.put(masks.data());
            if(fleet){
                auto &light=shadows.cam;
                v3 focus(poseTime[0].a.w,poseTime[0].b.w,poseTime[0].c.w);
                float dist=std::clamp(dot(focus-cam.eye,front),400.f,6000.f);
                v3 ctr=cam.eye+front*dist;
                float grid=ceilf(std::clamp(3140.f*dist/cam.focal/zoom,1750.f,14800.f)/500.f)*500.f;
                v3 localCtr;
                float split=deck10::localShadow10(poseTime[0],cam.eye,ctr,grid,localCtr);
                shadows.localSun={};
                if(split>0.f){
                    float pitch=deckReach10::span/opt.shadows;
                    auto shift=[&](v3 axis){float d=dot(localCtr,axis);return roundf(d/pitch)*pitch-d;};
                    localCtr+=light.r*shift(light.r)+light.u*shift(light.u);
                    shadows.localSun=with4(localCtr-light.d*24000.f,split);
                }
                float unit0=grid/opt.shadows;
                auto snap=[&](v3 axis){float d=dot(ctr,axis);return roundf(d/unit0)*unit0-d;};
                ctr+=light.r*snap(light.r)+light.u*snap(light.u);
                light.eye=ctr-light.d*24000.f;light.focal=1.f/unit0;
                u.camera=rasterpass.cam;u.shadow=light;
                float into=-20.f;
                if(opt.camera==0||opt.camera==1||opt.camera==6||opt.camera==17){
                    float gate=opt.camera==0?2666.36f:opt.camera==1?2667.51f:opt.camera==17?cutGate:2657.46f;
                    int first=int(gate);
                    into=u.stamp.z-blend(action.clocks[first].x,action.clocks[first+1].x,gate-first);
                }
                u.randoms=make_float4(jx,jy,float(sample),into);
            }
            rasterpass.count=tally.p+2*sample;shadows.count=tally.p+2*sample+1;
            visibility.draw(s,shadows);
            if(shadows.localSun.w>0.f){
                Pass fine=deckLight10(shadows);
                fine.count=tally.p+3*aa+sample;
                visibility.draw(s,fine);
            }
            u.weather.w=fleet?reflectDeck10(u,sample):0.f;
            u.weather.z=(fleet&&((f>=679&&f<821)||(f>=903&&f<=919)||(f>=961&&f<=1296)||(f>=1722&&f<1824)||(u.randoms.w>-.58f&&u.randoms.w<1.98f)))?1.f:0.f;
            visibility.draw(s,rasterpass);
#ifdef BW_RT10
            if(tracing){
                if(!fleet){
                    u.camera=rasterpass.cam;u.shadow=shadows.cam;
                    u.randoms=make_float4(jx,jy,float(sample),-20.f);
                }
                footprint10<<<grids(width,height),dim3(16,16)>>>(s,rasterpass,shadows,u,
                    fleet?waves.sample():DeviceWave10{},limits.p,primary.p,fleet?lake.sample():0,
                    transport.primary.p,transport.rays.p);
                CUDA(cudaGetLastError());
                transport.run(s,shadows,u,fleet?soot.sample():DeviceSoot10{},flow.field(),primary.p,opt.rays,geometry,poseTime.data());
            }
#endif
            if(fleet){
                if(!tracing)footprint10<<<grids(width,height),dim3(16,16)>>>(s,rasterpass,shadows,u,waves.sample(),limits.p,primary.p,lake.sample());
                CUDA(cudaGetLastError());
                const u32* chips=fragments10(u,false);
                float4* warp=u.weather.z>.5f?deflection.p:nullptr;
                war10<<<grids(width,height),dim3(16,16)>>>(s,u,flow.field(),gpuMasks.p,limits.p,primary.p,soot.sample(),waves.sample(),high.p,chips,warp);
                if(warp){
                    CUDA(cudaGetLastError());
                    optics10<<<grids(width,height),dim3(16,16)>>>(u,primary.p,limits.p,warp,high.p);
                }
#ifdef BW_RT10
            }else if(tracing){
                beam10::finishR10<<<grids(width,height),dim3(16,16)>>>(s,u,flow.field(),gpuMasks.p,limits.p,primary.p,high.p);
#endif
            }else{
                develop<<<grids(width,height),dim3(16,16)>>>(s,rasterpass,shadows,flow.field(),high.p,opt.steps,1.f/aa,gpuMasks.p,u.weather.y);
            }
            CUDA(cudaGetLastError());
        }
        if(fleet)spray.draw(u,high.p,limits.p);
        print(high.p,bloom1.p,bloom2.p,bloom3.p,img.p,width,height,s.sun.exposure+opt.ev,frame);
        double gpu=timer.stop();
        std::vector<u32> totals((fleet?4:2)*aa);
        CUDA(cudaMemcpy(totals.data(),tally.p,totals.size()*sizeof(u32),cudaMemcpyDeviceToHost));
        u32 peak=*std::max_element(totals.begin(),totals.end());
        if(peak>=jobs.n)throw std::runtime_error("Raster tile queue overflow "+std::to_string(peak)+" / "+std::to_string(jobs.n));
        auto x0=Clock::now();
        if(output)CUDA(cudaMemcpy(pixels.data(),img.p,high.n*sizeof(uchar4),cudaMemcpyDeviceToHost));
        double read=elapsed(x0);
        return Result{elapsed(t0),adv,gpu,read,0,peak};
    }
    void save(const fs::path& file){
        std::ofstream out(file,std::ios::binary|std::ios::trunc);
        if(!out.write((char*)pixels.data(),pixels.size()*sizeof(uchar4)))throw std::runtime_error("Cannot write "+file.string());
    }
};
}

#ifdef _WIN32
// Optional native review. No audio, network, or dependencies on a browser.
namespace bw {
bool paused=false;int jog=0;bool reset=false;
LRESULT CALLBACK WindowProc(HWND hwnd,UINT m,WPARAM key,LPARAM p){
    if(m==WM_DESTROY){PostQuitMessage(0);return 0;}
    if(m==WM_KEYDOWN){
        if(key==VK_ESCAPE)DestroyWindow(hwnd);
        if(key==VK_SPACE && !(p&(1u<<30)))paused=!paused;
        if(key==VK_LEFT){paused=true;jog=-1;}
        if(key==VK_RIGHT){paused=true;jog=1;}
        if(key=='R'){reset=true;}
        return 0;
    }
    return DefWindowProcW(hwnd,m,key,p);
}
void interactive(Renderer& gpu,const Options& options){
    HINSTANCE inst=GetModuleHandleW(nullptr);WNDCLASSW c{};c.lpfnWndProc=WindowProc;c.hInstance=inst;c.lpszClassName=L"BreakwaterCuda";c.hCursor=LoadCursor(nullptr,IDC_ARROW);
    RegisterClassW(&c);
    int w=std::min(1440,GetSystemMetrics(SM_CXSCREEN)-85);
    HWND hwnd=CreateWindowW(c.lpszClassName,L"Breakwater GPU",WS_OVERLAPPEDWINDOW|WS_VISIBLE,CW_USEDEFAULT,CW_USEDEFAULT,w,w*17/40+42,nullptr,nullptr,inst,nullptr);
    if(!hwnd)throw std::runtime_error("Cannot open a desktop window");
    BITMAPINFO bitmap{};auto& h=bitmap.bmiHeader;h.biSize=sizeof(h);h.biWidth=gpu.W();h.biHeight=-gpu.H();h.biPlanes=1;h.biBitCount=32;h.biCompression=BI_RGB;
    MSG msg{};int f=options.first;bool redraw=true;
    auto last=Clock::now()-milliseconds(100);double ms=0;
    for(;;){
        while(PeekMessageW(&msg,nullptr,0,0,PM_REMOVE)){
            if(msg.message==WM_QUIT)return;
            if(msg.message==WM_SIZE || msg.message==WM_PAINT)redraw=true;
            TranslateMessage(&msg);DispatchMessageW(&msg);
        }
        int end=options.last<0?gpu.N():options.last;
        if(jog){f=std::clamp(f+jog,options.first,end);redraw=true;jog=0;}
        if(GetForegroundWindow()==hwnd){
            auto down=[](int key){return GetAsyncKeyState(key)<0;};
            float x=float(down('D')-down('A')),y=float(down('W')-down('S')),z=float(down('E')-down('Q'));
            if(x||y||z){
                gpu.yaw=std::clamp(gpu.yaw+.008f*x/gpu.zoom,-.93f,.93f);gpu.pitch=std::clamp(gpu.pitch+.008f*y/gpu.zoom,-.63f,.63f);
                gpu.zoom=std::clamp(gpu.zoom*expf(.019f*z),.49f,3.8f);redraw=true;
            }
        }
        if(reset){reset=false;gpu.yaw=gpu.pitch=0;gpu.zoom=1;redraw=true;}
        if(!redraw && !paused && elapsed(last)>=1000./24){f=f==end?options.first:f+1;redraw=true;}
        if(redraw && !IsIconic(hwnd)){
            last=Clock::now();auto r=gpu.drawFrame(f,true);ms=ms?.88*ms+.12*r.ms:r.ms;
            RECT rc;GetClientRect(hwnd,&rc);auto dc=GetDC(hwnd);
            int x=rc.right,y=rc.bottom,dx=std::min(x,y*40/17),dy=dx*17/40,px=(x-dx)/2,py=(y-dy)/2;
            if(py>0){PatBlt(dc,0,0,x,py,BLACKNESS);PatBlt(dc,0,py+dy,x,y-py-dy,BLACKNESS);}
            if(px>0){PatBlt(dc,0,0,px,y,BLACKNESS);PatBlt(dc,px+dx,0,x-px-dx,y,BLACKNESS);}
            SetStretchBltMode(dc,COLORONCOLOR);
            StretchDIBits(dc,px,py,dx,dy,0,0,gpu.W(),gpu.H(),gpu.pixels.data(),&bitmap,DIB_RGB_COLORS,SRCCOPY);
            ReleaseDC(hwnd,dc);
            std::string label="Breakwater GPU    "+options.scene+"    "+std::to_string(f)+" / "+std::to_string(end)+"    "+std::to_string(int(ms+.5))+" ms    |    Space    Arrows    WASD    Q/E    R    Esc";
            SetWindowTextA(hwnd,label.c_str());redraw=false;
        }else Sleep(paused?12:2);
    }
}
}
namespace bw {
struct StageDesk10{
    bool cull=false;
    std::unique_ptr<Renderer> head,aux;
    DeskResult10 present(const DeskRequest10 &q){
        std::string scene=q.angle==14?"underwing":q.angle==15?"junction":"fleet";
        int n=q.frame+1-(q.angle==14?96:q.angle==15?309:0);
        int rays=q.trace?4:0;
        auto matches=[&](const std::unique_ptr<Renderer>& r){return r&&r->opt.scene==scene&&r->W()==q.width&&r->opt.rays==rays;};
        auto &slot=(q.inset&&head&&!matches(head))?aux:head;
        if(!matches(slot)){
            if(!q.inset&&matches(aux))head.swap(aux);
            else{
                Options prefs;prefs.cull=cull;prefs.w=q.width;prefs.scene=scene;prefs.aa=rays?12:q.samples;prefs.rays=rays;
                prefs.shadows=q.width<=1280?3072:4096;prefs.steps=rays?36:q.width<=1280?18:30;
                slot.reset();slot=std::make_unique<Renderer>(prefs);
            }
        }
        auto &r=*slot;
        r.opt.camera=scene=="fleet"?q.angle:0;r.opt.aa=q.samples;
        r.opt.traceThisExposure=q.samples>1;
        r.zoom=q.zoom;r.yaw=q.yaw;r.pitch=q.pitch;r.dx=q.dx;r.dy=q.dy;
        auto data=r.drawFrame(n,true);
        return {r.pixels.data(),data.ms};
    }
};
static StageDesk10* desk=nullptr;
static DeskResult10 present10(const DeskRequest10 &q){return desk->present(q);}
}
#endif
int main(int argc,char** argv){
    using namespace bw;
    try{
        bool pipeFrames=false;
        for(int i=1;i<argc;++i)if(std::string(argv[i])=="--pipe")pipeFrames=true;
        if(pipeFrames){
#ifdef _WIN32
            if(_setmode(_fileno(stdout),_O_BINARY)<0)throw std::runtime_error("Need binary output");
#endif
            std::ios::sync_with_stdio(false);
            std::cout.rdbuf(std::cerr.rdbuf());
            std::setvbuf(stdout,nullptr,_IOFBF,1024*1024);
        }
        std::cout.setf(std::ios::unitbuf);std::cout<<std::fixed<<std::setprecision(4);
        Options opt;
#ifdef _WIN32
        bool studio=(argc==1),panel=false;
        std::string proof;
        if(studio){opt.w=1280;opt.camera=17;}
        if(!fs::exists("meshtest")){
            wchar_t path[32768]{};auto n=GetModuleFileNameW(nullptr,path,32768);
            if(n&&n<32768){
                auto root=fs::path(path).parent_path();
                if(!fs::exists(root/"meshtest"))root=root.parent_path();
                if(fs::exists(root/"meshtest"))fs::current_path(root);
            }
        }
#endif
        for(int i=1;i<argc;i++){
            std::string flag(argv[i]);
            auto next=[&](){if(i+1>=argc)throw std::runtime_error("Missing option value");return std::string(argv[++i]);};
            if(flag=="--scene")opt.scene=next();
            else if(flag=="--show")opt.show=true;
#ifdef _WIN32
            else if(flag=="--studio")studio=true;
            else if(flag=="--panel-test"){proof=next();panel=true;}
            else if(flag=="--studio-test"){proof=next();studio=true;}
#endif
            else if(flag=="--cull"){
                auto value=next();
                if(value!="0"&&value!="1")throw std::runtime_error("--cull accepts 0 or 1");
                opt.cull=value=="1";
            }
            else if(flag=="--rt"){
                opt.rays=std::stoi(next());
                if(opt.rays<0||opt.rays>4)throw std::runtime_error("--rt accepts 0, 1, 2, 3, 4");
#ifndef BW_RT10
                if(opt.rays)throw std::runtime_error("Run build/BreakwaterRTX.exe for OptiX");
#endif
            }
            else if(flag=="--camera")opt.camera=std::stoi(next());
            else if(flag=="--lens")opt.externalCamera=next();
            else if(flag=="--cycles-rd")opt.cyclesRD=true;
            else if(flag=="--frames"){
                std::stringstream list(next());std::string n;
                while(std::getline(list,n,','))opt.frames.push_back(std::stoi(n));
                if(!opt.frames.empty())opt.first=opt.frames.front();
            }
            else if(flag=="--yaw")opt.shiftX=std::stof(next());
            else if(flag=="--pitch")opt.shiftY=std::stof(next());
            else if(flag=="--zoom")opt.zoom=std::stof(next());
            else if(flag=="--start")opt.first=std::stoi(next());
            else if(flag=="--stop")opt.last=std::stoi(next());
            else if(flag=="--samples")opt.aa=std::stoi(next());
            else if(flag=="--steps")opt.steps=std::stoi(next());
            else if(flag=="--shadow")opt.shadows=std::stoi(next());
            else if(flag=="--width")opt.w=std::stoi(next());
            else if(flag=="--warmup")opt.warmup=std::stoi(next());
            else if(flag=="--repeat")opt.repeat=std::stoi(next());
            else if(flag=="--ev")opt.ev=std::stof(next());
            else if(flag=="--pressure")opt.pulse=std::stoi(next())!=0;
            else if(flag=="--shutter")opt.shutter=std::stof(next());
            else if(flag=="--overcrank")opt.slices=std::stoi(next());
            else if(flag=="--out")opt.folder=next();
            else if(flag=="--pipe")pipeFrames=true;
            else if(flag=="--bench")opt.stats=true;
            else throw std::runtime_error("Unknown flag "+flag);
        }
        if(opt.aa<1||opt.aa>128||opt.steps<0||opt.steps>192||opt.first<1||opt.repeat<1||opt.repeat>1000)throw std::runtime_error("Bad render settings");
#ifdef _WIN32
        if(panel||studio){
            if(panel&&proof.empty())throw std::runtime_error("Need --panel-test destination");
            StageDesk10 active;active.cull=opt.cull;desk=&active;
#ifdef BW_RT10
            int rayChoice=opt.rays?2:1;
#else
            int rayChoice=0;
#endif
            int result=desktop10(panel?nullptr:present10,opt.camera,opt.w,proof.empty()?nullptr:proof.c_str(),rayChoice);
            desk=nullptr;return result;
        }
#endif
        if(opt.slices<1||opt.slices>16)throw std::runtime_error("Expected --overcrank 1 to 16");
        opt.shutter/=opt.slices;
        Renderer r(opt);
        if(opt.last<0)opt.last=r.N();
        if(opt.first>opt.last||opt.last>r.N())throw std::runtime_error("Bad shot range");
#ifdef _WIN32
        if(opt.show){interactive(r,opt);return 0;}
#endif
        if(!opt.folder.empty())fs::create_directories(opt.folder);
        for(int k=0;k<opt.warmup;k++)r.drawFrame(opt.first,true);
        std::vector<double> times;
        double gpu=0,adv=0,save=0,transfer=0;
        auto start=Clock::now();
        if(opt.frames.empty())for(int f=opt.first;f<=opt.last;++f)opt.frames.push_back(f);
        for(int k=0;k<opt.repeat;k++)for(int j:opt.frames)for(int sub=0;sub<opt.slices;sub++){
            r.opt.phase=(sub+.5f)/opt.slices-.5f;
            auto z=r.drawFrame(j,pipeFrames||!opt.stats||!opt.folder.empty());
            if(pipeFrames){
                auto w=Clock::now();
                size_t bytes=r.pixels.size()*sizeof(uchar4);
                if(std::fwrite(r.pixels.data(),1,bytes,stdout)!=bytes)throw std::runtime_error("Frame pipe closed");
                z.encoded=elapsed(w);
            }
            if(!opt.folder.empty()){
                char id[48];
                if(opt.slices>1)std::snprintf(id,sizeof(id),"f%04d-%02d.bgra",j,sub);
                else std::snprintf(id,sizeof(id),"f%04d.bgra",j);
                auto w=Clock::now();r.save(opt.folder/id);z.encoded=elapsed(w);
            }
            gpu+=z.gpu;adv+=z.flow;transfer+=z.read;save+=z.encoded;times.push_back(z.ms);
            std::cout<<"FRAME "<<j<<" "<<z.ms<<" "<<z.gpu<<" "<<z.flow<<" "<<z.read<<" "<<z.encoded<<" "<<z.coverage<<"\n";
        }
        if(pipeFrames&&std::fflush(stdout)!=0)throw std::runtime_error("Frame pipe flush failed");
        double wall=elapsed(start);std::sort(times.begin(),times.end());int n=int(times.size());
#ifdef BW_RT10
        if(opt.rays)std::cout<<"RAY_STATS builds "<<r.rebuilds()<<" refits "<<r.refits()<<"\n";
#endif
        std::cout<<"RESULT "<<n<<" mean_ms "<<(gpu+adv+transfer)/n<<" gpu_ms "<<gpu/n<<" flow_ms "<<adv/n<<" read_ms "<<transfer/n
                 <<" median_ms "<<times[n/2]<<" p95_ms "<<times[std::min(n-1,int(n*.95))]<<" io_ms "<<save/n<<" total_ms "<<wall<<"\n";
        return 0;
    }catch(const std::exception& e){std::cerr<<"ERROR "<<e.what()<<"\n";return 1;}
}

