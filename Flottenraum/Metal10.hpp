#pragma once
#import <Metal/Metal.h>
#import <Foundation/Foundation.h>
#include "Studio10.hpp"
#include "trace10/Plan.h"
#include "Deck10.hpp"
#include "DeckReach10.hpp"
#include "Xpbd10.hpp"
#include "History10.hpp"
#include "Gouge10.hpp"
#include "Socket10.hpp"
#include "Seat10.hpp"
#include "clear10/launch15.hpp"
#include "Through13.hpp"
#include "Through14.hpp"
#include "Lantern10.hpp"
#include "Fuel10.hpp"
#include "Shards10.hpp"
#include "Plume10.hpp"
#include "Billow10.hpp"
#include <chrono>
#include <mutex>
#include <cstdlib>
#include "MetalObjects10.hpp"
#include <vector>
#include <filesystem>
#include <memory>
#include <algorithm>
#include <cstdio>
#include <cstring>
#include <iostream>
#include <fstream>
#include <sstream>
#include <iomanip>
#include <map>
#include <cmath>

namespace ll {
namespace fs=std::filesystem;
using clock10=std::chrono::steady_clock;
inline double ms10(clock10::time_point t){return std::chrono::duration<double,std::milli>(clock10::now()-t).count();}
inline NSString *string10(const fs::path& path){return [NSString stringWithUTF8String:path.c_str()];}
inline void ensure(bool ok,const std::string &message){if(!ok)throw std::runtime_error(message);}
inline void valid(bool ok,NSError* e,const std::string &message){
    if(!ok)throw std::runtime_error(message+": "+(e?std::string([[e localizedDescription] UTF8String]):"unknown"));
}
inline NSData *bytes(const fs::path &path,size_t exact=0){
    NSError* error=nil;
    NSData *src=[NSData dataWithContentsOfFile:string10(path) options:NSDataReadingMappedIfSafe error:&error];
    valid(src!=nil,error,path.string());
    ensure(!exact || exact==src.length,path.string()+" has unexpected byte count");
    return src;
}
template<class T> void read(const fs::path &path,std::vector<T> &dst,size_t n){
    dst.resize(n);
    ensure(fs::file_size(path)==n*sizeof(T)&&bool(std::ifstream(path,std::ios::binary).read((char*)dst.data(),n*sizeof(T))),path.string());
}
template<class T> void fillTables(const std::vector<T> &data, T* dest,int n,int lo,int hi,float a){
    static_assert(sizeof(T)%sizeof(float4)==0);
    for(int k=0;k<n;k++){
        T A=data[lo*n+k],B=data[hi*n+k];
        float4 left[sizeof(T)/16],right[sizeof(T)/16];
        std::memcpy(left,&A,sizeof(T));std::memcpy(right,&B,sizeof(T));
        for(size_t j=0;j<sizeof(T)/16;j++)left[j]+=(right[j]-left[j])*a;
        std::memcpy(dest+k,left,sizeof(T));
    }
}
inline float radical(int i,int p){
    float out=0,w=1;
    while(i>0){w/=p;out+=w*(i%p);i/=p;}
    return out;
}
inline float3 unit(float3 v){return v/std::sqrt(std::max(1.e-20f,simd_dot(v,v)));}
struct Config10 {int nv,nt,nb,nf,nm,ne,sw,sh,aw,nl,nmips,version;};
struct Camera10 {float v[16];};
struct Set10 {
    fs::path home=".",externalCamera;
    std::string shot="junction";
    int width=1280,soft=2048,samples=1,march=20;
    int camera=0;
    float phase=0.f; // exposure centre in source frames, for miniature playback steps
    float ev=0.f,shutter=1.f,yaw=0.f,pitch=0.f,zoom=1.f;
    float3 offset{};
    bool saveReadback=true,panInView=false;
    bool cyclesRD=false;
    int rayMode=0;
    bool traceThisExposure=true;
    bool pulse=true;
    bool cull=true;
};
struct Perf10 {double cpu,gpu,issue,copy;};
class Metal10 {
    id<MTLDevice> d;
    id<MTLCommandQueue> queue;
    id<MTLLibrary> lib;
    std::shared_ptr<MetalObjects10> programs;
    id<MTLRenderPipelineState> key,view,reflected;
    id<MTLTexture> lake,offHits,offZ,sensor,offset;
    id<MTLComputePipelineState> optics;
    id<MTLBuffer> offMask;
    id<MTLDepthStencilState> nearTest,farTest;
    id<MTLComputePipelineState> shade,light,halo,positive;
    id<MTLBuffer> verts,index,tri,root,materials;
    id<MTLTexture> shadow,depth,hits,sky,atlas,maps,hdr,low[3],wave;
    id<MTLBuffer> mask,pose,gas,events;
    id<MTLTexture> out,wind,deckPulse;
    id<MTLBuffer> spectra;
    id<MTLComputePipelineState> horiz,vert;
    std::unique_ptr<Plume10> plumes;
    std::unique_ptr<Billow10> soot;
    std::vector<Pose10> poses;
    std::vector<Gas10> motors;
    std::vector<Camera10> cams[19];
    float cutGate=2666.36f;
    std::vector<float4> clocks;
    std::vector<float2> waveTime;
    std::vector<Event10> rounds,contacts,flash;
    baylight10::Lamps bayLights;
    std::vector<uint8_t> bgra;
    Sun10 sun;
    Config10 cfg;
    int ntiles=0;
    bool fleet=false;
    fs::path data;
    #include "Trailing10.inl"
    #include "Cast10.inl"
    #include "Atmosphere10.inl"
    #include "Shards10.inl"
    #include "trace10/MetalTrace.inl"
    #include "Prune10.inl"
    void shaders(){
        pruneEnabled10=opt.cull&&opt.shot=="fleet";
        NSMutableString *s=[NSMutableString string];
        for(auto name:{"Studio10.hpp","plume10.metal","billow10.metal","observatory10.metal","mirror10.metal","Emitter10.h","Rect10.h","incident10.metal","optics10.metal","flex10.metal","xpbd10.metal","spectrum10.metal","sea10.metal","lingering10.metal","Pulse10.h","action10.metal","aero10.metal","shards10.metal","ignition10.metal","trace10/Paths.h","trace10/Light.h","trace10/Bridge.metal","Whitewater10.h","radiance10.metal"}){
            if(!opt.rayMode&&std::string(name).rfind("trace10/",0)==0)continue;
            auto p=opt.home/name;
            if(!fs::exists(p)&&(std::string(name)=="sea10.metal"||std::string(name)=="action10.metal"))continue;
            NSString *chunk=[[NSString alloc] initWithData:bytes(p) encoding:NSUTF8StringEncoding];
            ensure(chunk!=nil,name);
            [s appendFormat:@"\n#line 1 \"%s\"\n%@\n",name,chunk];
        }
        NSError *err=nil;
        // Keep the entry points for the small auxiliary sets in the same
        // library. The actual index range and draw call still depend on culling.
        [s appendString:rangeFragments10()];
        if(opt.rayMode==4)[s insertString:@"#define BW_TIERS10 1\n" atIndex:0];
        // A camera or resolution change replaces the stage buffers. It must
        // not recompile a megabyte of identical shader source. Only retain the
        // most recent exact source per tracing mode, including local edits.
        struct Code {
            NSString *text=nil;
            id<MTLLibrary> compiled=nil;
            std::shared_ptr<MetalObjects10> programs;
        };
        static Code shared[3];
        static std::mutex guard;
        {
            std::lock_guard<std::mutex> hold(guard);
            auto &item=shared[opt.rayMode==4?2:opt.rayMode?1:0];
            bool hit=item.compiled && item.compiled.device==d && [item.text isEqualToString:s];
            const auto before=clock10::now();
            if(!hit){
                id<MTLLibrary> made=[d newLibraryWithSource:s options:nil error:&err];
                valid(made!=nil,err,"Metal shader");
                auto ready=std::make_shared<MetalObjects10>(made);
                item.text=[s copy];item.compiled=made;item.programs=std::move(ready);
            }
            lib=item.compiled;programs=item.programs;
            if(std::getenv("BW10_LIBRARY_LOG"))
                fprintf(stderr,"Metal library %s, mode %d, %.1f ms\n",hit?"reused":"compiled",opt.rayMode,ms10(before));
        }
        auto fn=[&](NSString *k)->id<MTLFunction>{
            id<MTLFunction> f=[lib newFunctionWithName:k];ensure(f!=nil,k.UTF8String);return f;
        };
        auto pipeline=[&](NSString *k)->id<MTLComputePipelineState>{
            return programs->kernel(k);
        };
        MTLRenderPipelineDescriptor *rp=[[MTLRenderPipelineDescriptor alloc] init];
        rp.vertexFunction=fn(@"key10");rp.depthAttachmentPixelFormat=MTLPixelFormatDepth32Float;
        key=programs->pass(@"shadow",rp);
        rp.vertexFunction=fn(@"eye10");rp.fragmentFunction=fn(pruneEnabled10?@"coverRange10":@"cover10");
        rp.colorAttachments[0].pixelFormat=MTLPixelFormatR32Uint;
        view=programs->pass(pruneEnabled10?@"depthRange":@"depthFull",rp);
        rp.vertexFunction=fn(@"deckEye10");rp.fragmentFunction=fn(pruneEnabled10?@"deckVisibleRange10":@"deckVisible10");
        reflected=programs->pass(pruneEnabled10?@"deckRange":@"deckFull",rp);
        MTLDepthStencilDescriptor* dz=[MTLDepthStencilDescriptor new];
        dz.depthWriteEnabled=YES;dz.depthCompareFunction=MTLCompareFunctionLess;
        farTest=[d newDepthStencilStateWithDescriptor:dz];
        dz.depthCompareFunction=MTLCompareFunctionGreater;nearTest=[d newDepthStencilStateWithDescriptor:dz];
        optics=pipeline(@"optics10");shade=pipeline(@"radiance10");light=pipeline(@"filter10");halo=pipeline(@"halo10");positive=pipeline(@"positive10");
        xpbdSkinning=pipeline(@"xpbdSkin");
        buckle=pipeline(@"buckling10");flex=pipeline(@"distortion10");horiz=pipeline(@"horizontal10");vert=pipeline(@"vertical10");
        if(opt.rayMode){
            ensure([d supportsRaytracing],"RT requested on unsupported device");
            bakePositions=pipeline(@"placeWorldR10");testRays=pipeline(@"traverseR10");rollSpec=pipeline(@"bounceR10");
        }
        plumes=std::make_unique<Plume10>(d,lib,programs.get());
    }
    id<MTLTexture> plane(int w,int h,MTLPixelFormat fmt,MTLTextureUsage usage,bool shared=false,bool levels=false){
        auto t=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:fmt width:w height:h mipmapped:levels];
        t.usage=usage;t.storageMode=shared?MTLStorageModeShared:MTLStorageModePrivate;
        auto tex=[d newTextureWithDescriptor:t];ensure(tex!=nil,"Texture allocation");return tex;
    }
    id<MTLBuffer> buffer(size_t n,const void *p=nullptr){
        auto b=p?[d newBufferWithBytes:p length:n options:MTLResourceStorageModeShared]:
                 [d newBufferWithLength:n options:MTLResourceStorageModeShared];
        ensure(b!=nil,"Buffer allocation");return b;
    }
    id<MTLBuffer> fileBuffer(const fs::path &p,size_t n){
        @autoreleasepool {
            NSData *src=bytes(p,n);return buffer(n,src.bytes);
        }
    }
    void dome(){
        int w=cfg.sw,h=cfg.sh;
        sky=plane(w,h,MTLPixelFormatRGBA16Float,MTLTextureUsageShaderRead,true);
        const float* rgb=(const float*)bytes(data/"env.bin",size_t(w)*h*12).bytes;
        std::vector<__fp16> packed(w*h*4);
        for(int i=0;i<w*h;i++){
            for(int j=0;j<3;j++)packed[4*i+j]=std::clamp(rgb[3*i+j],0.f,2048.f);
            packed[4*i+3]=1.f;
        }
        [sky replaceRegion:MTLRegionMake2D(0,0,w,h) mipmapLevel:0 withBytes:packed.data() bytesPerRow:w*8];
    }
    void surfaces(){
        int w=cfg.aw,n=cfg.nl;
        MTLTextureDescriptor* spec=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA8Unorm width:w height:w mipmapped:YES];
        spec.storageMode=MTLStorageModeShared;spec.textureType=MTLTextureType2DArray;
        spec.arrayLength=n;spec.usage=MTLTextureUsageShaderRead;
        atlas=[d newTextureWithDescriptor:spec];maps=[d newTextureWithDescriptor:spec];
        auto raw=bytes(opt.home/"meshtest/tiles/atlas.bin",((4*w*w-1)/3)*n*8);
        const uint32_t *p=(const uint32_t*)raw.bytes;
        std::vector<uint32_t> one(w*w),two(w*w);
        for(int j=0;j<cfg.nmips;j++){
            for(int a=0;a<n;a++){
                for(int i=0;i<w*w;i++){one[i]=*p++;two[i]=*p++;}
                MTLRegion reg=MTLRegionMake2D(0,0,w,w);
                [atlas replaceRegion:reg mipmapLevel:j slice:a withBytes:one.data() bytesPerRow:w*4 bytesPerImage:w*w*4];
                [maps replaceRegion:reg mipmapLevel:j slice:a withBytes:two.data() bytesPerRow:w*4 bytesPerImage:w*w*4];
            }
            w>>=1;
        }
    }
    void fourier(id<MTLCommandBuffer> cb,float time){
        auto x=[cb computeCommandEncoder];[x setComputePipelineState:horiz];
        [x setBuffer:spectra offset:0 atIndex:0];[x setBytes:&time length:4 atIndex:1];
        [x dispatchThreadgroups:MTLSizeMake(256,3,1) threadsPerThreadgroup:MTLSizeMake(128,1,1)];[x endEncoding];
        auto y=[cb computeCommandEncoder];[y setComputePipelineState:vert];
        [y setBuffer:spectra offset:0 atIndex:0];[y setTexture:wind atIndex:0];
        [y dispatchThreadgroups:MTLSizeMake(256,3,1) threadsPerThreadgroup:MTLSizeMake(128,1,1)];[y endEncoding];
        auto b=[cb blitCommandEncoder];[b generateMipmapsForTexture:wind];[b endEncoding];
    }
    void sea(){
        auto seaSpec=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float width:256 height:256 mipmapped:YES];
        seaSpec.arrayLength=3;seaSpec.textureType=MTLTextureType2DArray;
        seaSpec.storageMode=MTLStorageModePrivate;seaSpec.usage=MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite;
        wind=[d newTextureWithDescriptor:seaSpec];spectra=buffer(256*256*3*sizeof(float4));
        ensure(wind!=nil,"Spectrum allocation");
        auto base=opt.home/"tidetest";
        bool wet=fleet&&fs::exists(base/"tide10.f16")&&fs::exists(base/"clock10.f32");
        int x=wet?384:1,y=wet?288:1,z=wet?224:1;
        MTLTextureDescriptor *t=[MTLTextureDescriptor new];
        t.textureType=MTLTextureType3D;t.pixelFormat=MTLPixelFormatRGBA16Float;t.storageMode=MTLStorageModeShared;
        t.usage=MTLTextureUsageShaderRead;t.width=x;t.height=y;t.depth=z;
        wave=[d newTextureWithDescriptor:t];ensure(wave!=nil,"Tide texture");
        uint64_t zero=0;
        NSData *sl=wet?bytes(base/"tide10.f16",size_t(x)*y*z*8):nil;
        [wave replaceRegion:MTLRegionMake3D(0,0,0,x,y,z) mipmapLevel:0 slice:0 withBytes:(wet?sl.bytes:&zero) bytesPerRow:x*8 bytesPerImage:x*y*8];
        if(wet)read(base/"clock10.f32",waveTime,cfg.nf);
        auto local=opt.home/"deckPulse10.rg8";
        auto field=fs::exists(local)?local:opt.home/"meshtest"/"tracks"/"deckPulse10.rg8";
        bool loaded=fleet&&opt.pulse&&fs::is_regular_file(field);
        int nx=loaded?320:1,ny=loaded?544:1,nz=loaded?220:1;
        t.pixelFormat=MTLPixelFormatRG8Unorm;t.width=nx;t.height=ny;t.depth=nz;
        deckPulse=[d newTextureWithDescriptor:t];ensure(deckPulse!=nil,"Bay pressure");
        NSData *p=loaded?bytes(field,size_t(nx)*ny*nz*2):nil;
        uint16_t neutral=128;
        [deckPulse replaceRegion:MTLRegionMake3D(0,0,0,nx,ny,nz) mipmapLevel:0 slice:0 withBytes:(loaded?p.bytes:&neutral) bytesPerRow:nx*2 bytesPerImage:nx*ny*2];
    }
    void setup(){
        fleet=opt.shot=="fleet";
        emptySparks=buffer(8);memset(emptySparks.contents,0,8);
        if(fleet)bayLights.read(opt.home/"meshtest/tracks/bayPoint10.f32");
        if(fleet)sparks.load(opt.home/"meshtest/tracks/embers.bin",3907);
        if(fleet)soot=std::make_unique<Billow10>(d,lib,programs.get());
        data=opt.home/"meshtest"/opt.shot;
        auto h=bytes(data/"scene.dat");
        ensure(h.length>=112,"Scene header");
        auto src=(const uint8_t*)h.bytes;
        memcpy(&cfg,src,48);memcpy(&sun,src+48,64);
        ensure(cfg.version==10&&cfg.nv>0&&cfg.nv<=15000000&&cfg.nt>0&&cfg.nt<=12000000&&cfg.nf>=2&&cfg.nf<10000&&cfg.nb>0&&cfg.nb<4096&&cfg.ne>0&&cfg.ne<=128&&cfg.nm>0&&cfg.nm<4096&&cfg.nl==10&&cfg.aw==1024&&cfg.nmips==11&&cfg.sw==2560&&cfg.sh==1280,"Bad scene metadata");
        size_t table=sizeof(Coat10)*cfg.nm;
        ensure(h.length==112+table+size_t(cfg.ne)*cfg.nf*sizeof(Gas10),"Missing motor tracks");
        materials=buffer(table,src+112);
        motors.resize(cfg.nf*cfg.ne);
        memcpy(motors.data(),src+112+table,sizeof(Gas10)*motors.size());
        read(data/"poses.bin",poses,cfg.nf*cfg.nb);
        auto tr=opt.home/"meshtest/tracks";
        read((fleet?tr:data)/"camera.bin",cams[0],cfg.nf);
        if(fleet){
            if(fs::exists(tr/"heave.bin")&&cfg.nb>7){
                std::vector<Pose10> floating;
                read(tr/"heave.bin",floating,2*cfg.nf);
                for(int f=0;f<cfg.nf;f++)std::memcpy(&poses[f*cfg.nb+6],&floating[2*f],2*sizeof(Pose10));
            }
            if(fs::exists(tr/"principal.bin"))read(tr/"principal.bin",cams[0],cfg.nf);
            read(tr/"cameraB.bin",cams[1],cfg.nf);
            for(int i=2;i<17;i++){
                if(i==14 || i==15)continue;
                auto path=opt.home/"meshtest/angles"/("camera"+std::string(1,'A'+i)+".bin");
                if(fs::is_regular_file(path))read(path,cams[i],cfg.nf);
            }
            auto angles=opt.home/"meshtest/angles";
            if(fs::is_regular_file(angles/"cameraU.bin"))read(angles/"cameraU.bin",cams[18],cfg.nf);
            if(fs::is_regular_file(angles/"cameraS.bin")){
                read(angles/"cameraS.bin",cams[17],cfg.nf);
                std::ifstream gate(angles/"immerse.txt");float v;
                if((gate>>v)&&v>=0&&v<cfg.nf-1)cutGate=v;
            }
            read(tr/"round.bin",rounds,16*cfg.nf);
            read(tr/"impact.bin",contacts,32*cfg.nf);
            read(tr/"muzzle.bin",flash,32*cfg.nf);
            read(tr/"clock.bin",clocks,cfg.nf);
            sparks.entry(poses.data(),cfg.nb,opt.cyclesRD);
        }
        if(!opt.externalCamera.empty()){
            ensure(opt.camera>=0&&opt.camera<19&&!cams[opt.camera].empty(),"Cannot override camera slot");
            read(opt.externalCamera,cams[opt.camera],cfg.nf);
        }
        verts=fileBuffer(data/"vertex.bin",cfg.nv*sizeof(Vertex10));
        if(fleet)seat10::fit(opt.home/"meshtest/strain/seat.bin",(Vertex10*)verts.contents,cfg.nv,poses.data(),cfg.nb,cfg.nf);
        tri=fileBuffer(data/"triangle.bin",cfg.nt*sizeof(uint4));
        root=fileBuffer(data/"body.bin",cfg.nv*sizeof(uint32_t));
        uint32_t* ids=(uint32_t*)root.contents;
        for(int i=0;i<cfg.nv;i++)ensure(ids[i]<(uint32_t)cfg.nb,"Bad vertex group");
        index=buffer(cfg.nt*12);
        auto face=(uint4*)tri.contents;auto idx=(uint32_t*)index.contents;
        for(int i=0;i<cfg.nt;i++){
            ensure(face[i].x<cfg.nv&&face[i].y<cfg.nv&&face[i].z<cfg.nv&&face[i].w<cfg.nm,"Bad triangle");
            *idx++=face[i].x;*idx++=face[i].y;*idx++=face[i].z;
        }
        @autoreleasepool {dome();surfaces();sea();extras();kindle();preparePrune10();}
    }
    void allocate(){
        auto rw=MTLTextureUsage(MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite);
        auto vis=MTLTextureUsage(MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead);
        int w=W(),h=H(),m=opt.soft;
        shadow=plane(m,m,MTLPixelFormatDepth32Float,vis);
        depth=plane(w,h,MTLPixelFormatDepth32Float,vis);
        hits=plane(w,h,MTLPixelFormatR32Uint,vis);
        int rx=fleet?w/2:8,ry=fleet?h/2:8;
        offHits=plane(rx,ry,MTLPixelFormatR32Uint,vis);
        offZ=plane(rx,ry,MTLPixelFormatDepth32Float,vis);
        lake=plane(rx,ry,MTLPixelFormatRGBA16Float,rw,false,true);
        hdr=plane(w,h,MTLPixelFormatRGBA16Float,rw);
        sensor=plane(w,h,MTLPixelFormatRGBA16Float,rw);offset=plane(w,h,MTLPixelFormatRGBA16Float,rw);
        for(auto& q:low)q=plane(w/4,h/4,MTLPixelFormatRGBA16Float,rw);
        out=plane(w,h,MTLPixelFormatBGRA8Unorm,rw,true);
        ntiles=((w+15)/16)*((h+15)/16);
        mask=buffer(ntiles*sizeof(uint4)*opt.samples);
        offMask=buffer(ntiles*sizeof(uint4)*opt.samples);
        gas=buffer(cfg.ne*sizeof(Gas10)*opt.samples);
        pose=buffer(bodies()*sizeof(Pose10)*opt.samples);
        events=buffer(80*sizeof(Event10)*opt.samples);
        bgra.resize(w*h*4);
    }
    void masks(const View10 &cam,Gas10 *q,uint4 *m,int sampleDiv=1){
        int w=W()/sampleDiv,h=H()/sampleDiv,tx=(w+15)/16;
        memset(m,0,ntiles*sizeof(uint4));
        for(int i=0;i<cfg.ne;i++){
            Gas10 &e=q[i];
            if(e.u_gain.w<.002f||e.d_L.w<.01f||e.p_r.w<=.001f)continue;
            e.d_L.xyz=unit(e.d_L.xyz);
            e.u_gain.xyz=unit(e.u_gain.xyz-e.d_L.xyz*simd_dot(e.d_L.xyz,e.u_gain.xyz));
            float3 a=e.p_r.xyz-cam.eye_near.xyz,b=a+e.d_L.xyz*e.d_L.w;
            float radius=e.p_r.w*3.04f;
            float2 lo{float(w),float(h)},hi{0,0};
            if(std::max(simd_dot(a,cam.d_y.xyz),simd_dot(b,cam.d_y.xyz))+radius<0)continue;
            for(float3 p:{a,b}){
                float z=simd_dot(p,cam.d_y.xyz);
                if(z<=radius){lo=float2{0,0};hi=float2{float(w),float(h)};break;}
                float2 offset{simd_dot(p,cam.r_focal.xyz),-simd_dot(p,cam.u_x.xyz)};
                float2 c{cam.u_x.w,cam.d_y.w};
                float2 mid=offset*(cam.r_focal.w/z)+c;
                float2 dr=radius*(cam.r_focal.w/(z-radius))*(1.f+simd_abs(offset)/z)+1.5f;
                lo=simd_min(lo,mid-dr);hi=simd_max(hi,mid+dr);
            }
            int x0=std::max(0,int(lo.x)/16),y0=std::max(0,int(lo.y)/16);
            int x1=std::min(tx-1,int(hi.x)/16),y1=std::min((h+15)/16-1,int(hi.y)/16);
            for(int y=y0;y<=y1;y++)for(int x=x0;x<=x1;x++)m[x+y*tx][i/32]|=1u<<(i%32);
        }
    }
    Uniform10 place(int frame,int k){
        Uniform10 u{};
        int n=opt.samples,f=frame-1;
        float fraction=(k+.5f)/n-.5f;
        const auto &cc=cams[fleet?opt.camera:0];
        float when=f+opt.phase+fraction*fabsf(cc[f].v[15])*opt.shutter;
        int a=std::clamp(int(floorf(when)),0,N()-2);
        float b=when-a;
        auto at=((Pose10*)pose.contents)+k*bodies();
        auto q=((Gas10*)gas.contents)+k*cfg.ne;
        auto ev=((Event10*)events.contents)+k*80;
        auto l=((uint4*)mask.contents)+k*ntiles;
        Camera10 cam;
        // A negative shutter on the incoming key marks a cut. Extrapolate
        // inside its own exposure instead of blending two unrelated lenses.
        if(cc[a+1].v[15]<0){
            if(f<=a&&a>0&&cc[a].v[15]>=0)fillTables(cc,&cam,1,a-1,a,b+1.f);
            else if(f>a&&a+2<cfg.nf&&cc[a+2].v[15]>=0)fillTables(cc,&cam,1,a+1,a+2,b-1.f);
            else cam=cc[f];
        }else fillTables(cc,&cam,1,a,a+1,b);
        fillTables(poses,at,cfg.nb,a,a+1,b);
        fillTables(motors,q,cfg.ne,a,a+1,b);
        if(fleet){
            for(int i=0;i<cfg.nb;i++){
                auto visible=[&](int t){
                    float3 v=poses[t*cfg.nb+i].a.xyz;return simd_dot(v,v)>.01f;
                };
                if(visible(a)!=visible(a+1))at[i]=poses[f*cfg.nb+i];
            }
            for(int j=0;j<cfg.ne;j++){
                if(std::min(motors[a*cfg.ne+j].u_gain.w,motors[(a+1)*cfg.ne+j].u_gain.w)<.001f)q[j]=motors[f*cfg.ne+j];
            }
            moveExtras(at,when,f);
            fillTables(rounds,ev,16,a,a+1,b);
            fillTables(contacts,ev+16,32,a,a+1,b);
            fillTables(flash,ev+48,32,a,a+1,b);
            clear10::launch15(when,at,ev,poses.data(),cfg.nb,rounds.data());
            through13::expose(when,f,ev,rounds.data(),poses.data(),cfg.nb,opt.cyclesRD);
            // rounds.solo disables object blur. Keep the requested phase and sample the moving AV root.
            through14::expose(double(f)+opt.phase,f,ev,rounds.data(),at,cfg.nb,opt.cyclesRD);
            u.stamp.z=clocks[a].x+(clocks[a+1].x-clocks[a].x)*b;
            if(cfg.nb>7){
                int mark=u.stamp.z<-60.f?7:6;
                Pose10 ring=at[mark],l0=poses[cfg.nb*a+mark],l1=poses[cfg.nb*(a+1)+mark];
                float inv=1.f/std::max(.003f,clocks[a+1].x-clocks[a].x);
                u.bell=float4{ring.a.w,ring.b.w,ring.c.w,(l1.c.w-l0.c.w)*inv};
                u.axis=float4{ring.a.z,ring.b.z,ring.c.z,(l1.b.w-l0.b.w)*inv};
            }
            if(!waveTime.empty())u.stamp.w=waveTime[a].y+(waveTime[a+1].y-waveTime[a].y)*b;
            u.counts=eventList(ev,at,f,u.stamp.z);
            unsigned used=u.counts.y;bayLights.pulse(at[0],when,clocks,ev,used);crown10::expose(at[5],when,opt.cyclesRD,ev,used);
            fuel10::stoke(at,when,10.f+24.f*(u.stamp.z-clocks[672].x),ev,used);
            u.counts.y=used;
            if(k==0&&std::getenv("BW10_EVENTS")){
                for(unsigned q=16;q<16+used;q++){
                    const auto& g=ev[q];
                    std::cerr<<"EVENT "<<f<<" "<<g.info.x<<" "<<g.info.z<<" "<<g.a.x<<" "<<g.a.y<<" "<<g.a.z<<" "<<g.a.w<<" "<<g.b.x<<" "<<g.b.y<<" "<<g.b.z<<" "<<g.b.w<<" "<<g.rgbGain.w<<" "<<g.info.w<<"\n";
                }
            }
        }
        auto p=[&](int idx){return simd_make_float3(cam.v[idx],cam.v[idx+1],cam.v[idx+2]);};
        auto vec=[](float3 v,float w){return simd_make_float4(v,w);};
        float3 front=unit(p(9)+p(3)*opt.yaw+p(6)*opt.pitch);
        float3 right=unit(simd_cross(front,p(6))),up=unit(simd_cross(right,front)),eye=p(0)+(opt.panInView?(right*opt.offset.x+up*opt.offset.y+front*opt.offset.z):opt.offset);
        float scale=W()/1920.f;
        float jx=n>1?radical(k+1,2)-.5f:0.f,jy=n>1?radical(k+1,3)-.5f:0.f;
        u.camera={vec(eye,.24f),vec(right,cam.v[12]*scale*opt.zoom),vec(up,(960.f+cam.v[13])*scale+jx),vec(front,(408.f+cam.v[14])*scale+jy)};
        float3 axis=-unit(sun.d_power.xyz),sx=unit(simd_cross(axis,float3{0,0,1})),sy=unit(simd_cross(sx,axis));
        bool wing=opt.shot=="underwing";
        float3 ctr=wing?float3{-524,-215,-240}:float3{40,0,48};
        float grid=wing?1552.f:2020.f;
        float split=0.f;
        float3 localSun{};
        if(fleet){
            // Quantise centre in light space to keep fine shadows still.
            float3 focus=float3{at[0].a.w,at[0].b.w,at[0].c.w};
            float dist=std::clamp(simd_dot(focus-eye,front),400.f,6000.f);
            ctr=eye+front*dist;
            grid=std::clamp(3140.f*dist/cam.v[12]/opt.zoom,1750.f,14800.f);
            grid=std::ceil(grid/500.f)*500.f;
            const auto &deck=at[0];
            float3 centre=focus-float3{deck.a.x,deck.b.x,deck.c.x}*151.f-float3{deck.a.y,deck.b.y,deck.c.y}*163.f-float3{deck.a.z,deck.b.z,deck.c.z}*14.f;
            float amount=deckReach10::detail(simd_dot(eye-centre,eye-centre));
            if(amount>=1.f){
                grid=deckReach10::span;ctr=centre;
            }else if(amount>0.f){
                float pitch=deckReach10::span/opt.soft;
                centre+=sx*(std::round(simd_dot(centre,sx)/pitch)*pitch-simd_dot(centre,sx));
                centre+=sy*(std::round(simd_dot(centre,sy)/pitch)*pitch-simd_dot(centre,sy));
                localSun=centre-axis*24000.f;
                split=amount;
            }
            float pix=grid/opt.soft;
            ctr+=sx*(std::round(simd_dot(ctr,sx)/pix)*pix-simd_dot(ctr,sx));
            ctr+=sy*(std::round(simd_dot(ctr,sy)/pix)*pix-simd_dot(ctr,sy));
        }
        u.shadow={vec(ctr-axis*24000,1.f),vec(sx,opt.soft/grid),vec(sy,opt.soft*.5f),vec(axis,opt.soft*.5f)};
        u.dim=uint4{unsigned(W()),unsigned(H()),unsigned(opt.soft),unsigned(cfg.ne)};
        u.plan=uint4{unsigned(frame),unsigned(n),unsigned(opt.march),unsigned(fleet)};
        u.sun=sun;
        u.stamp.x=sun.roll_ev_mist_range.y+opt.ev;
        u.stamp.y=when;
        u.weather=float4{split,wing?.488f:.645f,1.f,1.f};
        if(split>0.f){
            // The orthographic key has no near plane or principal-point
            // offsets. Carry the local eye there, keeping Uniform10 intact.
            u.shadow.eye_near.w=localSun.x;
            u.shadow.u_x.w=localSun.y;
            u.shadow.d_y.w=localSun.z;
        }
        // Signed time to immersion on each of the three sea-level tracks.
        float into=-20.f;
        if(fleet&&(opt.camera==0||opt.camera==1||opt.camera==6||opt.camera==17)){
            float gate=opt.camera==0?2666.36f:opt.camera==1?2667.51f:opt.camera==17?cutGate:2657.46f;
            int first=int(gate);
            into=u.stamp.z-(clocks[first].x+(gate-first)*(clocks[first+1].x-clocks[first].x));
        }
        u.randoms=float4{jx,jy,float(k),into};
        masks(u.camera,q,l);
        return u;
    }
    void raster(id<MTLCommandBuffer> cb,const Uniform10 &u,int k,bool keylight,bool mirrored=false){
        MTLRenderPassDescriptor *r=[MTLRenderPassDescriptor renderPassDescriptor];
        if(!keylight){
            r.colorAttachments[0].texture=mirrored?offHits:hits;
            r.colorAttachments[0].loadAction=MTLLoadActionClear;
            r.colorAttachments[0].storeAction=MTLStoreActionStore;
            r.colorAttachments[0].clearColor=MTLClearColorMake(0,0,0,0);
        }
        // Only the overlap needs a second viewport. Keep one texture
        // binding and restore the usual allocation when leaving the bay.
        bool overlap=keylight&&u.weather.x>0.f;
        int targetHeight=overlap?2*opt.soft:opt.soft;
        if(keylight&&shadow.height!=NSUInteger(targetHeight))
            shadow=plane(opt.soft,targetHeight,MTLPixelFormatDepth32Float,
                         MTLTextureUsage(MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead));
        r.depthAttachment.texture=keylight?shadow:mirrored?offZ:depth;
        r.depthAttachment.loadAction=MTLLoadActionClear;
        r.depthAttachment.storeAction=MTLStoreActionStore;
        r.depthAttachment.clearDepth=keylight?1.:0.;
        auto e=[cb renderCommandEncoderWithDescriptor:r];
        [e setRenderPipelineState:(keylight?key:mirrored?reflected:view)];
        [e setDepthStencilState:(keylight?farTest:nearTest)];
        [e setCullMode:MTLCullModeNone];
        [e setVertexBuffer:verts offset:0 atIndex:0];[e setVertexBuffer:root offset:0 atIndex:1];
        [e setVertexBuffer:pose offset:k*bodies()*sizeof(Pose10) atIndex:2];
        [e setVertexBytes:&u length:sizeof(u) atIndex:3];
        double n=opt.soft;
        if(overlap)[e setViewport:MTLViewport{0.,0.,n,n,0.,1.}];
        visibleDraw10(e,u,k,keylight);
        if(overlap){
            Uniform10 local=u;
            local.shadow.eye_near.xyz=float3{u.shadow.eye_near.w,u.shadow.u_x.w,u.shadow.d_y.w};
            local.shadow.r_focal.w=opt.soft/deckReach10::span;
            [e setViewport:MTLViewport{0.,n,n,n,0.,1.}];
            [e setVertexBytes:&local length:sizeof(local) atIndex:3];
            visibleDraw10(e,local,k,true);
        }
        [e endEncoding];
    }
    void run(id<MTLComputeCommandEncoder> e,id<MTLComputePipelineState> p,int w,int h){
        [e setComputePipelineState:p];
        MTLSize size=MTLSizeMake(16,16,1);
        [e dispatchThreads:MTLSizeMake(w,h,1) threadsPerThreadgroup:size];
        [e endEncoding];
    }
    float mirror(id<MTLCommandBuffer> cb,Uniform10 u,int k){
        if(!fleet)return 0.f;
        Pose10 a=*((Pose10*)pose.contents+k*bodies());
        float3 ez{a.a.z,a.b.z,a.c.z},origin{a.a.w,a.b.w,a.c.w};
        float3 deck=origin+float3{a.a.x,a.b.x,a.c.x}*(-151.2f)+float3{a.a.y,a.b.y,a.c.y}*(-163.6f)-ez*22.978f;
        auto& cam=u.camera;
        float3 delta=cam.eye_near.xyz-deck;
        float z=simd_dot(delta,ez);
        float gain=deckReach10::reflection(simd_dot(delta,delta),z,simd_dot(delta,cam.d_y.xyz));
        if(gain<=0.f)return 0.f;
        cam.eye_near.xyz=cam.eye_near.xyz-2.f*z*ez;
        auto tilt=[&](float4& f){f.xyz=f.xyz-2.f*simd_dot(f.xyz,ez)*ez;f.w*=.5f;};
        tilt(cam.r_focal);tilt(cam.u_x);tilt(cam.d_y);
        cam.r_focal.w*=.736f;
        cam.u_x.w=(cam.u_x.w-.25f*W())*.736f+.25f*W();
        cam.d_y.w=(cam.d_y.w-.25f*H())*.736f+.25f*H();
        u.dim.x/=2;u.dim.y/=2;
        u.weather.w=-1.f;u.weather.z=0.f;
        auto q=((Gas10*)gas.contents)+k*cfg.ne;
        masks(u.camera,q,((uint4*)offMask.contents)+k*ntiles,2);
        raster(cb,u,k,false,true);
        exposure(cb,u,k,true);
        id<MTLBlitCommandEncoder> blit=[cb blitCommandEncoder];
        [blit generateMipmapsForTexture:lake];[blit endEncoding];
        return gain;
    }
    void exposure(id<MTLCommandBuffer> cb,const Uniform10 &u,int k,bool mirrored=false){
        auto e=[cb computeCommandEncoder];
        [e setBuffer:verts offset:0 atIndex:0];[e setBuffer:root offset:0 atIndex:1];
        [e setBuffer:pose offset:k*bodies()*sizeof(Pose10) atIndex:2];[e setBytes:&u length:sizeof(u) atIndex:3];
        [e setBuffer:tri offset:0 atIndex:4];[e setBuffer:materials offset:0 atIndex:5];
        [e setBuffer:gas offset:k*cfg.ne*sizeof(Gas10) atIndex:6];[e setBuffer:(mirrored?offMask:mask) offset:k*ntiles*sizeof(uint4) atIndex:7];
        [e setBuffer:events offset:k*80*sizeof(Event10) atIndex:8];
        [e setBuffer:(u.transport.x==2.f?emptySparks:flying10(u,k,mirrored)) offset:0 atIndex:9];
        if(opt.rayMode){
            [e setBuffer:surfaceR offset:0 atIndex:10];
            [e setBuffer:raysR offset:0 atIndex:11];
            [e setBuffer:deltaR offset:0 atIndex:12];
        }
        [e setTexture:shadow atIndex:0];[e setTexture:(mirrored?offZ:depth) atIndex:1];[e setTexture:(mirrored?offHits:hits) atIndex:2];
        [e setTexture:sky atIndex:3];[e setTexture:atlas atIndex:4];[e setTexture:maps atIndex:5];
        [e setTexture:plumes->field() atIndex:6];[e setTexture:(mirrored?lake:u.weather.z>.5f?sensor:hdr) atIndex:7];[e setTexture:wave atIndex:8];[e setTexture:wind atIndex:9];[e setTexture:(fleet?soot->field():plumes->field()) atIndex:10];
        [e setTexture:(mirrored?sky:lake) atIndex:11];
        [e setTexture:offset atIndex:12];[e setTexture:deckPulse atIndex:13];
        run(e,shade,u.dim.x,u.dim.y);
        if(u.weather.z>.5f&&u.transport.x!=2.f){
            auto next=[cb computeCommandEncoder];
            [next setTexture:sensor atIndex:0];[next setTexture:offset atIndex:1];[next setTexture:hdr atIndex:2];
            [next setBytes:&u length:sizeof(u) atIndex:0];run(next,optics,W(),H());
        }
    }
    void develop(id<MTLCommandBuffer> cb,const Uniform10 &u){
        auto e=[cb computeCommandEncoder];[e setTexture:hdr atIndex:0];[e setTexture:low[0] atIndex:1];
        run(e,light,W()/4,H()/4);
        auto blur=[&](int from,int to,float dx,float dy){
            auto b=[cb computeCommandEncoder];[b setTexture:low[from] atIndex:0];[b setTexture:low[to] atIndex:1];
            float2 step{dx,dy};[b setBytes:&step length:sizeof(step) atIndex:0];run(b,halo,W()/4,H()/4);
        };
        blur(0,1,1,0);blur(1,2,0,1);blur(2,1,3,0);blur(1,0,0,3);
        e=[cb computeCommandEncoder];[e setTexture:hdr atIndex:0];[e setTexture:low[2] atIndex:1];[e setTexture:low[0] atIndex:2];
        [e setTexture:out atIndex:3];[e setBytes:&u length:sizeof(u) atIndex:0];
        run(e,positive,W(),H());
    }
public:
    Set10 opt;
    int W()const{return opt.width;}
    int H()const{return opt.width*17/40;}
    int N()const{return cfg.nf;}
    int triangles()const{return cfg.nt+tailTriangles;}
    int count()const{return bodies();}
    size_t rebuilds()const{return traceBuilds;}
    size_t refits()const{return traceRefits;}
    const void* pixels()const{return bgra.data();}
    id<MTLTexture> output()const{return out;}
    const char* gpuName()const{return d.name.UTF8String;}
    double vram()const{return d.currentAllocatedSize/1048576.;}
    explicit Metal10(const Set10 &o,id<MTLDevice> device=nil):opt(o){
        ensure(o.width>=320&&o.width<=3840&&o.width%160==0&&o.samples>0&&o.samples<=32&&o.soft>=512&&o.soft<=8192&&o.march>=0&&o.march<=96,"Output settings");
        ensure(o.rayMode>=0&&o.rayMode<=4,"RT mode 0,1,2,3,4");
        d=device?:MTLCreateSystemDefaultDevice();ensure(d!=nil,"No Metal device");
        queue=[d newCommandQueue];
        ensure(queue!=nil,"Metal device unavailable");
        @autoreleasepool {shaders();setup();allocate();atmosphere();if(opt.rayMode)allocateTrace10();}
    }
    Perf10 draw(int frame){
        @autoreleasepool {
            ensure(frame>=1&&frame<=N()&&opt.camera>=0&&opt.camera<19&&!cams[opt.camera].empty(),"Outside camera track");
            auto t=clock10::now();
            id<MTLCommandBuffer> cb=[queue commandBuffer];
            if(opt.march>0)plumes->update(cb,frame);
            if(fleet){
                int f=frame-1,b=std::clamp(f+(opt.phase<0?-1:1),0,N()-1);
                float tm=clocks[f].x+fabsf(opt.phase)*(clocks[b].x-clocks[f].x);
                soot->bake(cb);fourier(cb,tm);deform(cb,f);
            }
            Uniform10 u{};
            for(int k=0;k<opt.samples;k++){
                u=place(frame,k);
                if(fleet)sampleXpbd(cb,frame-1,u.stamp.y);
                raster(cb,u,k,true);
                u.weather.w=mirror(cb,u,k);
                int f=frame-1;
                u.weather.z=(fleet&&((f>=679&&f<821)||(f>=903&&f<=919)||(f>=961&&f<=1296)||(f>=1722&&f<1824)||(u.randoms.w>-.58f&&u.randoms.w<1.98f)))?1.f:0.f;
                raster(cb,u,k,false);
                if(opt.rayMode&&opt.traceThisExposure)hardware10(cb,u,k);
                else{
                    // The next still may cross a topology change during preview.
                    if(opt.rayMode){tracePrims=0;traceTick=-100;}
                    exposure(cb,u,k);
                }
            }
            spray(cb,u);develop(cb,u);
            [cb commit];double issue=ms10(t);[cb waitUntilCompleted];
            valid(cb.status==MTLCommandBufferStatusCompleted,cb.error,"Render");
            auto read=clock10::now();
            if(opt.saveReadback)[out getBytes:bgra.data() bytesPerRow:W()*4 fromRegion:MTLRegionMake2D(0,0,W(),H()) mipmapLevel:0];
            return Perf10{ms10(t),(cb.GPUEndTime-cb.GPUStartTime)*1000,issue,ms10(read)};
        }
    }
    void save(const fs::path& path)const{
        ensure(opt.saveReadback&&bool(std::ofstream(path,std::ios::binary).write((char*)bgra.data(),bgra.size())),"Cannot save frame");
    }
};
}
