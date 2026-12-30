#pragma once
#include "common10.cuh"
#include "mirror10.cuh"
#include "incident10.cuh"
#include "cast10.cuh"
#include "events10.cuh"
#include "water10.cuh"
#include "action10.cuh"
#include "aero10.cuh"
#include "ignition10.cuh"
#include "shards10.cuh"
#include "vault10.cuh"
#include "optics10.cuh"
#ifdef BW_RT10
#include "../trace10/Bridge.cuh"
#endif
namespace bw {
// Conservative screen-space coverage of the visible gas capsules in 16 px cells.
// The same bounds apply to every participating sample regardless of film fps.
inline void projectedJets10(const View& cam,const std::vector<Engine>& gas,std::vector<uint4>& masks){
    int w=cam.width,h=cam.height,tx=(w+15)/16,ty=(h+15)/16;
    std::fill(masks.begin(),masks.end(),uint4{});
    for(size_t j=0;j<gas.size();j++){
        auto &e=gas[j];
        if(e.gain<.002f||e.len<.01f||e.r<=.001f)continue;
        v3 a=e.p-cam.eye,b=a+e.d*e.len;
        float r=e.r*3.04f;
        if(std::max(dot(a,cam.d),dot(b,cam.d))+r<0)continue;
        float L=float(w),T=float(h),R=0,B=0;
        for(v3 p:{a,b}){
            float z=dot(p,cam.d);
            if(z<=r){L=T=0;R=float(w);B=float(h);break;}
            float x=dot(p,cam.r),y=-dot(p,cam.u);
            float mx=cam.focal*x/z+cam.cx,my=cam.focal*y/z+cam.cy;
            float dx=r*(cam.focal/(z-r))*(1.f+fabsf(x)/z)+1.5f;
            float dy=r*(cam.focal/(z-r))*(1.f+fabsf(y)/z)+1.5f;
            L=fminf(L,mx-dx);R=fmaxf(R,mx+dx);
            T=fminf(T,my-dy);B=fmaxf(B,my+dy);
        }
        int x0=int(fmaxf(0,L))>>4,y0=int(fmaxf(0,T))>>4;
        int x1=std::min(tx-1,int(fminf(float(w),R))>>4);
        int y1=std::min(ty-1,int(fminf(float(h),B))>>4);
        for(int y=y0;y<=y1;++y)for(int x=x0;x<=x1;++x){
            auto& m=masks[y*tx+x];
            u32 mask=1u<<(j&31);
            switch(j>>5){case 0:m.x|=mask;break;case 1:m.y|=mask;break;case 2:m.z|=mask;break;case 3:m.w|=mask;break;}
        }
    }
}
#include "../Whitewater10.h"
// Separate passes limit register pressure when the sea covers the whole screen.
__global__ void footprint10(Scene s,Pass cam,Pass sun,Scope10 u,DeviceWave10 sea,float* distance,v3* base,cudaTextureObject_t lake
#ifdef BW_RT10
    ,PrimaryR10 *panel=nullptr,BeamsR10 *beams=nullptr
#endif
    ){
    int x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    if(x>=cam.cam.width||y>=cam.cam.height)return;
    int i=x+y*cam.cam.width;
    u64 key=cam.z[i];
    v3 line=cam.cam.ray(x+.5f,y+.5f),ray=unit(line);
    float z=depth(key);
    SurfaceResponse10 coat{};
    brass10::Room10 fixture{};
    v3 c=(key==~0ull)?dome10(s,ray,u.weather.y):surface(s,cam,sun,x,y,line,z,u32(key),u.plan.w?u.stamp.y:-1.f,&coat);
    if(u.plan.w && key!=~0ull && s.object[s.tri[u32(key)].x]==6u && z<48.f && u.stamp.z>26.f && u.stamp.z<39.f){
        const Pose& wetPose=s.poses[6];
        v3 point=cam.cam.eye+line*z;
        v3 delta=point-from4(u.bell);
        v3 wetLocal=delta.x*from4(wetPose.a)+delta.y*from4(wetPose.b)+delta.z*from4(wetPose.c);
        v3 wetRGB=from4(coat.albedoMetal);
        v3 wetNormal=from4(coat.normalRough);
        v3 wetSun=u.sun.d;
        float above=point.z-wave10_detail::heightAt(sea.tide,wave10_detail::xy(point),u.stamp.w,u.stamp.z,true);
        // A broken water film on painted steel. Sample the free surface
        // at the actual hit, and advect only runoff. Oxidation and peeling
        // stay attached to the local axes when the buoy pitches.
        float sprayClock=u.stamp.z;
        float zn=wetLocal.z;
        float paint=smooth(.038f,.21f,wetRGB.x-wetRGB.y*.93f);
        float nx=dot(wetNormal,-ray);
        float grazing=1.f-sat(nx);
        float angle=grazing*grazing*grazing*grazing*grazing;
        float mist=grain(wetLocal*v3(7.7f,7.7f,2.1f));
        float skin=grain(wetLocal*v3(33.f,33.f,7.1f)+v3(.53f*mist));
        float runoff=grain(wetLocal*v3(62.f,62.f,13.f)+v3(0.f,0.f,.67f*sprayClock));
        float brine=grain(wetLocal*114.f);
        float sponge=grain(wetLocal*3.47f);
        float gloss=smooth(.28f,.72f,.28f*mist+.24f*skin+.34f*runoff+.14f*brine);
        float drops=smooth(.584f,.747f,runoff*.57f+brine*.43f);
        float wetFront=above-.24f*mist-.13f*gloss-.02f*brine;
        float wetness=1.f-smooth(-.11f,.29f,wetFront);
        float damp=sat(.24f+.19f*mist+.20f*gloss+.47f*wetness+.17f*drops);
        float shell=1.f-smooth(3.21f,3.55f,zn);
        float signal=1.f-smooth(.61f,1.05f,fmaxf(wetRGB.y,wetRGB.x));
        float metal=smooth(.081f,.256f,wetRGB.x-.93f*wetRGB.z)*(1.f-paint*.72f);
        float bare=(1.f-smooth(.14f,.38f,sponge*.50f+skin*.23f+brine*.27f))*paint;
        float open=smooth(-.38f,.62f,wetNormal.z+.26f);
        float base=(.329f+.491f*open)*(.929f+.11f*skin+.041f*brine);
        float envVis=smooth(.02f,.19f,above);
        v3 dye=mix(c,c*v3(.63f,.807f,.879f),damp*paint);
        dye*=base*(.646f+.354f*envVis);
        dye=mix(dye,v3(.028f,.021f,.017f)*(.41f+.86f*mist),bare*.71f);
        // F0 for the water/air interface. The environment and the foam
        // reflected in a grazing film are independent of the pigment.
        float fres=.0204f+.856f*angle;
        float clear=sat(damp*(.407f+.616f*gloss)+.31f*drops+.13f*wetness);
        float variance=.019f+.055f*drops+.029f*wetness;
        v3 N=unit(wetNormal+variance*v3(brine-.5f,runoff-.5f,skin-.5f));
        v3 reflectD=ray-N*(2.f*dot(ray,N));
        float altitude=reflectD.z;
        float horizon=smooth(-.072f,.21f,altitude);
        reflectD.z=fabsf(altitude);
        v3 reflection=wave10_detail::reflectedSky(s,u.sun,reflectD);
        float glint=sat(dot(reflectD,wetSun));
        float peak=glint*glint;peak*=peak;peak*=peak;peak*=peak;peak*=peak;peak*=peak;peak*=peak;
        v3 sea=v3(.017f,.046f,.064f)*(.78f+.52f*skin);
        v3 light=mix(sea,reflection,horizon)*(.64f+.31f*open);
        float cut=1.f-smooth(.02f,.09f,dot(wetNormal,wetNormal));
        light+=v3(1.f,.93f,.84f)*peak*(.64f+3.1f*gloss+8.f*drops);
        dye=mix(dye,light,clear*fres*(.68f+.32f*envVis));
        dye+=light*(.014f*metal+.064f*drops)*clear;
        float saltBand=(1.f-smooth(.017f,.105f,fabsf(above)))*smooth(.33f,.72f,brine*.37f+skin*.63f);
        dye+=v3(.213f,.284f,.295f)*saltBand;
        float amount=(1.f-cut)*(.30f+.70f*shell)*(.43f+.57f*signal);
        c=mix(c,dye,amount);
    }
#ifdef BW_RT10
    v3 original=c;
#endif
    // Hull-local illumination and dust must survive the end of the reflection.
    if(u.plan.w&&key!=~0ull)
        c=deck10::incident10(u,cam,s,cam.cam.eye+line*z,ray,coat,c,s.object[s.tri[u32(key)].x],unsigned(i),fixture);
#ifdef BW_RT10
    v3 received=clamp3(c-original,0.f,1.e7f);
#endif
    if(u.weather.w!=0.f&&key==~0ull){
        const Pose& carrier=s.poses[0];
        v3 gateDir=-v3(carrier.a.y,carrier.b.y,carrier.c.y);
        c*=1.f+1.6f*smooth(.70f,.995f,dot(ray,gateDir))*fabsf(u.weather.w);
    }
    if(u.weather.w>0.f&&key!=~0ull&&s.object[s.tri[u32(key)].x]==0u)
        c=deck10::floorCoat10(u,s.poses[0],lake,x,y,ray,cam.cam.eye+line*z,coat.normalRough,s.tri[u32(key)].w,c);
    float end=key==~0ull?1.e18f:z*sqrtf(dot(line,line));
#ifdef BW_RT10
    float surfaceEnd=end;
#endif
    float4 mirror={},incident={};
    if(u.plan.w&&u.weather.w>=0.f)c=water10(u,s,sun,cam.cam.eye,ray,end,c,sea,mirror,incident);
#ifdef BW_RT10
    if(panel&&incident.w>.5f&&end>0.f){
        PrimaryR10 q=beam10::nearSea(c,end,incident,mirror);
        panel[i]=q;
        if(q.base.w>0.f)beams[i]=beam10::oceanBeam(cam.cam.eye+ray*end,mirror,unsigned(i),unsigned(u.randoms.z),end/u.camera.focal);
    }else if(panel)beam10::record(panel,beams,u,s,i,key!=~0ull&&end==surfaceEnd,cam.cam.eye+line*z,z,c,coat,received,
                    key==~0ull?~0u:s.object[s.tri[u32(key)].x],fixture);
#endif
    distance[i]=end;
    base[i]=c;
}
// Drifting maritime cumulus below the lanes. xy in metres at sea-clock
// zero. z is the bank centre, w its relative extinction. Order by height
// for the main view from above. Leave the central approach clear.
static __device__ __constant__ float4 shelfCells10[]={
    { 2520.f,-4480.f,1090.f,.77f}, { 5180.f,-4770.f,1020.f,.56f},
    {-3490.f,-3620.f, 990.f,.53f}, {-3550.f, 2750.f, 947.f,.53f},
    {-1470.f,-4280.f, 902.f,.73f}, { 6220.f, 3780.f, 835.f,.35f},
    { 2080.f,-8220.f, 785.f,.54f}, { -420.f, 4240.f, 615.f,.28f}
};
// xyz are support radii, w is lateral shear.
static __device__ __constant__ float4 shelfRadii10[]={
    {2270.f,1890.f,369.f,-.18f}, {1820.f, 955.f,318.f,-.36f},
    {1690.f,1120.f,305.f,.22f}, {2160.f,1140.f,289.f,-.35f},
    {2280.f,1840.f,329.f,.52f}, {2330.f,1340.f,243.f,.55f},
    {3410.f,1820.f,356.f,-.31f}, {1790.f, 960.f,183.f,-.46f}
};
DEVICE float shelfMass10(cudaTextureObject_t atlas,v3 p,v3 uvw,float time,bool fine){
    float brim=1.f-dot(uvw,uvw);
    if(brim<=.01f)return 0.f;
    v3 q=v3(p.x+.41f*p.z+.23f*p.y,p.y-.26f*p.x,p.z+.063f*p.x);
    float4 patch=billow::micro(atlas,q*v3(.00104f,.00128f,.00175f)+v3(2.4f,11.6f,7.9f));
    float4 roll=billow::micro(atlas,q*v3(.0025f,.0032f,.0046f)+v3(6.6f,12.7f,9.3f)+.67f*from4(patch));
    v3 slip=q+89.f*billow::yzx(from4(roll))+time*v3(-1.3f,-.5f,-1.7f);
    float4 roll2=billow::micro(atlas,billow::zxy(slip)*.0122f+v3(7.5f,11.3f,3.8f));
    float cloud=.83f*brim-.45f-.17f*uvw.z+.74f*patch.z+.91f*roll.x+.39f*roll.y+.47f*roll2.x+.23f*roll2.z;
    if(fine){
        float4 lace=billow::micro(atlas,billow::yzx(slip)*.029f+.76f*from4(roll2));
        float4 grains=billow::micro(atlas,q*.0621f+.64f*from4(lace));
        cloud+=.33f*lace.w+.19f*grains.x;
    }
    return smooth(.015f,.33f,brim)*smooth(-.86f,-.53f,uvw.z+.15f*patch.w)*smooth(.072f,.38f,cloud);
}
DEVICE v3 shelfCloud10(const Scope10 &u,v3 eye,v3 ray,float limit,v3 bg,uint2 xy,cudaTextureObject_t atlas){
    float cut=fminf(limit,11200.f);
    float farZ=eye.z+ray.z*cut;
    if(fminf(eye.z,farZ)>1480.f||fmaxf(eye.z,farZ)<405.f||eye.z<=175.f)return bg;
    float time=u.stamp.z;
    // Marine haze subdues underside contrast continuously at low altitude.
    float contrast=smooth(175.f,980.f,eye.z)*(.12f+.88f*smooth(-.19f,.17f,-ray.z));
    float jitter=(u.randoms.z+.22f+.56f*random01(xy.x+xy.y*u.dim.x+12067u))/float(u.plan.y);
    v3 sun=u.sun.d;
    float forward=.63f+.31f*smooth(.15f,.89f,dot(sun,ray));
    float trans=1.f;
    v3 mist=v3(0.f);
    #pragma unroll 1
    for(unsigned k=0u;k<8u;k++){
        float4 cell=shelfCells10[k],r=shelfRadii10[k];
        v3 drift=v3(.0184f,.0046f,0.f)*(time*cell.z);
        // Clip each sheared ellipsoid to the first real surface on this ray.
        v3 rel=eye-from4(cell)-drift;
        v3 local=v3((rel.x+r.w*rel.y)/r.x,rel.y/r.y,rel.z/r.z);
        v3 dir=v3((ray.x+r.w*ray.y)/r.x,ray.y/r.y,ray.z/r.z);
        float inv=1.f/dot(dir,dir);
        float mid=-dot(local,dir)*inv;
        v3 foot=local+dir*mid;
        float h2=(1.f-dot(foot,foot))*inv;
        if(h2<=0.f)continue;
        float h=sqrtf(h2);
        float a=fmaxf(mid-h,0.f),b=fminf(mid+h,cut);
        if(b-a<=.01f)continue;
        float fade=(1.f-smooth(4350.f,11200.f,a))*cell.w*contrast;
        if(fade<=.001f)continue;
        // Fractional tail step keeps all preceding samples still as the
        // visible path changes length. No animation by frame or camera ID.
        float ds=fminf((b-a)*.125f,fmaxf((b-a)/34.f,37.f));
        v3 light=v3((sun.x+r.w*sun.y)/r.x,sun.y/r.y,sun.z/r.z);
        float pass=1.f;
        v3 color=v3(0.f);
        for(unsigned j=0u;j<34u;j++){
            float start=a+float(j)*ds;
            if(start>=b)break;
            float dx=fminf(ds,b-start);
            float d=start+jitter*dx;
            v3 p=eye-drift+ray*d,uvw=local+dir*d;
            float mass=shelfMass10(atlas,p,uvw,time,true);
            if(mass<=.002f)continue;
            float nearSun=shelfMass10(atlas,p+sun*37.f,uvw+light*37.f,time,true);
            float farSun=shelfMass10(atlas,p+sun*107.f,uvw+light*107.f,time,false);
            float lit=expf(-.33f*mass-1.72f*nearSun-3.31f*farSun);
            float dome=.129f+.152f*smooth(-.72f,.62f,uvw.z)+.053f*(1.f-farSun);
            v3 scatter=v3(.64f,.81f,1.04f)*dome+v3(1.f,.957f,.904f)*(lit*forward);
            float alpha=1.f-expf(-.0094f*dx*mass);
            color+=pass*alpha*scatter;
            pass*=1.f-alpha;
            if(pass<=.016f)break;
        }
        mist+=trans*fade*color;
        trans*=1.f-fade*(1.f-pass);
    }
    return bg*trans+mist;
}

// Short cumulus bank south of the carrier lane. World coordinates are
// metres. Both eyes and the floor reflection sample the same weather.
DEVICE float cloudMass10(cudaTextureObject_t atlas,v3 p,float time){
    v3 q=p;
    q.x+=.216f*p.z+.065f*p.y;
    q.y+=.135f*p.x;
    float4 roll=billow::micro(atlas,q*v3(.0081f,.0076f,.00811f)+v3(6.11f,5.04f,7.5f));
    v3 folded=q+48.f*billow::yzx(from4(roll));
    float4 cell=billow::micro(atlas,billow::zxy(folded)*.0186f+v3(12.9f,2.1f,5.6f));
    v3 slip=folded+18.f*billow::zxy(from4(cell))+v3(-1.6f,1.1f,-2.37f)*time;
    float4 veil=billow::micro(atlas,billow::yzx(slip)*.0461f+v3(21.3f,4.7f,9.3f));
    float4 dust=billow::micro(atlas,slip*.107f+.86f*from4(veil));
    v3 box=p*v3(.00104f,.00203f,.00444f);
    float boundary=.624f*box.x*box.x+.62f*box.y*box.y+.87f*box.z*box.z;
    float mass=.659f-boundary+1.01f*roll.x+.38f*roll.y+.56f*cell.x+.43f*cell.z+.41f*veil.y+.23f*dust.w;
    float skirt=(1.f-smooth(.72f,1.f,fabsf(box.x)))*(1.f-smooth(.68f,1.f,fabsf(box.y)));
    skirt*=1.f-smooth(.835f,1.f,box.z);
    if(box.z<-.08f){
        float4 curl=billow::micro(atlas,v3((p.x-.31f*p.y)*.0052f,p.y*.00146f,p.z*.00268f)+v3(8.71f,6.52f,15.23f));
        float bend=.45f*curl.y+.39f*curl.x+.22f*roll.w+.093f*cell.y+.14f*(box.x*box.x+box.y*box.y);
        float h=-box.z;
        float fade=smooth(.08f,.75f,h);
        float edge=h+fade*bend;
        skirt*=(1.f-smooth(.29f,1.f,h))*(1.f-smooth(.23f,.90f,edge));
        mass-=.68f*fade*fmaxf(0.f,edge);
    }
    return smooth(.115f,.435f,mass)*skirt;
}
DEVICE v3 gateCloud10(const Scope10 &u,v3 eye,v3 ray,float limit,v3 bg,uint2 xy,cudaTextureObject_t atlas){
    float time=u.stamp.z+34.6f;
    v3 center=v3(-4530.f,-1760.f,1760.f)+v3(31.8f,6.1f,0.f)*time;
    v3 box=v3(966.f,496.f,226.f);
    v3 origin=eye-center;
    float2 hit;
    if(!action::slab(origin,ray,-box,box,limit,hit))return bg;
    float distance=hit.x;
    float haze=(1.f-smooth(2200.f,5100.f,distance));
    if(haze<=.0001f)return bg;
    float n=(hit.y-hit.x)*(.071f-.037f*smooth(1000.f,3500.f,distance));
    unsigned steps=action::boundSteps(unsigned(n+1.f),u.plan.y>2?92u:62u);
    float ds=(hit.y-hit.x)/float(steps);
    float jitter=(u.randoms.z+.12f+.76f*random01(xy.x+xy.y*u.dim.x+7157u))/float(u.plan.y);
    jitter-=floorf(jitter);
    v3 p=origin+ray*(hit.x+jitter*ds);
    float trans=1.f;
    v3 color(0.f);
    v3 sun=u.sun.d;
    float halo=.67f+.48f*smooth(.15f,.84f,dot(sun,ray));
    #pragma unroll 1
    for(unsigned i=0u;i<steps;i++,p+=ds*ray){
        float mass=cloudMass10(atlas,p,time);
        if(mass<.002f)continue;
        float a=cloudMass10(atlas,p+sun*15.f,time);
        float b=cloudMass10(atlas,p+sun*36.f,time);
        float c=cloudMass10(atlas,p+sun*97.f,time);
        float direct=expf(-.475f*mass-1.96f*a-3.3f*b-4.91f*c);
        float trough=(1.f-b)*(1.f-c);
        float dome=.088f+.101f*smooth(-153.f,115.f,p.z)+.066f*trough;
        dome+=smooth(27.f,168.f,-p.z)*(.077f+.063f*(1.f-a));
        float rim=(1.f-mass)*(1.f-a)*direct;
        v3 scatter=v3(.58f,.78f,1.08f)*dome+v3(1.f,.947f,.864f)*halo*(direct+.33f*rim);
        float alpha=1.f-expf(-.069f*ds*mass);
        color+=trans*alpha*scatter;
        trans*=1.f-alpha;
        if(trans<.005f)break;
    }
    return mix(bg,bg*trans+color,haze);
}

__global__ void war10(Scene s,Scope10 u,jetflow::Field gas,const uint4 *masks,const float* dist,
                       v3* base,DeviceSoot10 soot,DeviceWave10 sea,v3 *acc,const u32* debris,float4* distortion,cudaSurfaceObject_t reflected=0){
    int x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    int w=u.camera.width;
    if(x>=w||y>=u.camera.height)return;
    int i=x+y*w;
    v3 ray=unit(u.camera.ray(x+.5f,y+.5f)),eye=u.camera.eye,c=base[i];
    float end=dist[i];
    if(u.plan.w)c=shelfCloud10(u,eye,ray,end,c,make_uint2(x,y),soot.field);
    if(u.plan.w)c=gateCloud10(u,eye,ray,end,c,make_uint2(x,y),soot.field);
    c=ignition10(u,s.poses,eye,ray,end,c,make_uint2(x,y),soot.field,dist);
    float2 bend=make_float2(0.f,0.f);
    float front=end;
    int tile=(y>>4)*((w+15)>>4)+(x>>4);
    if(u.plan.z)c=volume(s,gas,eye,ray,end,c,int(u.plan.z),masks[tile],u.camera.focal,18.f+24.f*(u.stamp.z+38.14f),
                  distortion?&u.camera:nullptr,u.stamp.z,&bend,&front);
    if(u.plan.w&&u.stamp.y>=895.f&&u.stamp.y<965.f){
        for(unsigned j=0;j<u.counts.y;++j)c+=brass10::entry10(eye,ray,end,u.events[16+j]);
    }
    c=battle10(u,eye,ray,end,c,make_uint2(x,y),soot,bend,front,s.poses);
    if(debris)c=sparks10(u,debris,tile,make_uint2(x,y),eye,ray,end,u.events,soot.field,c);
    if(u.plan.w)c=vault10(u,u.events,s.poses[0],eye,ray,end,c,soot.field);
    if(u.weather.w<0.f){
        deck10::store10(reflected,x,y,with4(clamp3(c,0.f,120.f),fminf(end,65152.f)));
        return;
    }
    if(u.plan.w&&u.randoms.w>-.58f&&u.randoms.w<1.98f&&u.counts.w>0u){
        const float k=u.stamp.w;
        const float4 cell=tideSample10(sea.tide,make_float2(eye.x,eye.y),k);
        const float dx=(tideSample10(sea.tide,make_float2(eye.x+6.f,eye.y),k).x-tideSample10(sea.tide,make_float2(eye.x-6.f,eye.y),k).x)/12.f;
        const float dy=(tideSample10(sea.tide,make_float2(eye.x,eye.y+7.f),k).x-tideSample10(sea.tide,make_float2(eye.x,eye.y-7.f),k).x)/14.f;
        const float q=.5f+(u.randoms.z+.5f)*.618034f;
        const auto layer=swash10::through(eye,ray,u.camera.r,u.camera.u,u.sun.d,c,end,
            u.randoms.w,u.camera.focal,cell.x,cell.y,v3(cell.z,cell.w,0.f),v3(-dx,-dy,1.f),q-floorf(q));
        c=layer.radiance;bend.x+=layer.x;bend.y+=layer.y;
        if(fabsf(layer.x)+fabsf(layer.y)>.001f)front=fminf(front,layer.front);
    }
    if(distortion){
        float bound=fmaxf(1.f,float(w)*.0034f);
        float scale=fminf(1.f,bound*rsqrtf(fmaxf(1.e-6f,bend.x*bend.x+bend.y*bend.y)));
        distortion[i]=make_float4(bend.x*scale,bend.y*scale,fminf(65152.f,front),0.f);
        base[i]=clamp3(c,0.f,72.f);
        return;
    }
    acc[i]+=clamp3(c,0,72)*(1.f/u.plan.y);
}
} // namespace bw

