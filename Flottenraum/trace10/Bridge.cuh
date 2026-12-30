// CUDA side of the hardware transport pass. Geometry, masks, camera,
// primary hit, clipping, soot and luminous events are the same live ones
// used for raster shading. The OptiX program only traverses triangles.
#pragma once
#include "Paths.h"
#include "Light.h"
namespace bw {namespace beam10{
__global__ void placeWorldR10(Scene s,v3* world,const unsigned *map,unsigned n) {
    unsigned i=blockDim.x*blockIdx.x+threadIdx.x;
    if(i>=n)return;
    const unsigned id=map?map[i]:i;
    world[i]=s.poses[s.object[id]].point(s.verts[id].p);
}
DEVICE Bulb keyLight(const Scope10& u,const Scene& s,v3 p,v3 n){
    Bulb c={v3(0.f),0.f,0.f};
    if(u.plan.w){
        for(unsigned i=0u;i<u.counts.y;++i){
            Event10 e=u.events[16u+i];
            int kind=int(e.info.z+.25f);
            float gain=e.rgbGain.w;
            float radius=e.a.w;
            if(gain<=0.f||radius<.1f)continue;
            int id=int(e.info.x+.25f);
            if(kind==13&&id>=145&&id<=148){
                auto light=brass10::leak(e);
                c=choose(c,p,n,light.pos,light.radius,light.flux.x);
                continue;
            }
            if(kind==3&&id==43){
                Pose carrier=s.poses[0];
                v3 origin=v3(carrier.a.w,carrier.b.w,carrier.c.w);
                v3 ex=v3(carrier.a.x,carrier.b.x,carrier.c.x);
                v3 ey=v3(carrier.a.y,carrier.b.y,carrier.c.y);
                v3 ez=v3(carrier.a.z,carrier.b.z,carrier.c.z);
                auto plug=brass10::scar(origin,ex,ey,ez,e.b.w);
                auto torch=brass10::chamber(origin,ex,ey,ez,e.b.w);
                c=choose(c,p,n,plug.pos,plug.radius,plug.flux.x*gain);
                c=choose(c,p,n,torch.pos,torch.radius,torch.flux.x*gain);
                continue;
            }
            if(kind>=14){
                gain=fmaxf(.0f,fminf(21.f,gain*1.53f/(radius*radius)));
            }else if(kind==1||kind>=7||e.b.w<0.f)continue;
            else{
                float phase=sat(e.b.w/fmaxf(.01f,e.info.w));
                radius*=.23f+.45f*smooth(.0f,.12f,phase);
                gain*=12.f*expf(-phase*6.86f);
            }
            c=choose(c,p,n,from4(e.a),radius,gain);
        }
        if(u.stamp.y>956.f&&u.stamp.y<1175.f){
            for(unsigned j=67u;j<71u;++j){
                Engine m=s.gas[j];float k=m.gain;
                if(k<.003f)continue;
                c=choose(c,p,n,m.p+m.d*fminf(2.2f,.25f*m.len),1.53f*m.r,7.f*k);
            }
        }
    }
    return c;
}
DEVICE void record(PrimaryR10 *scene,BeamsR10 *rays,const Scope10& u,const Scene& s,
                   unsigned i,bool visible,v3 p,float depth,v3 c,const SurfaceResponse10& coat,v3 add,unsigned body,brass10::Room10 fixture){
    float plate=0.f;
    if(u.weather.w>0.f&&visible&&body==0u){
        const Pose& carrier=s.poses[0];
        v3 dz(carrier.a.z,carrier.b.z,carrier.c.z);
        v3 start(carrier.a.w,carrier.b.w,carrier.c.w);
        float h=dot(dz,p-start);
        if(fabsf(h+22.978f)<.24f&&dot(dz,from4(coat.normalRough))>.74f)plate=u.weather.w;
    }
    PrimaryR10 q={coat.normalRough,coat.albedoMetal,with4(c,visible?depth:0.f),with4(add,plate),with4(coat.selfLight,0.f),with4(fixture.radiance,0.f)};
    scene[i]=q;
    if(!visible)return;
    Bulb b=keyLight(u,s,p,from4(coat.normalRough));
    rays[i]=directions(q,p,u.camera.eye,u.sun.d,b,fixture,depth/u.camera.focal,i,unsigned(u.randoms.z));
}
__device__ inline v3 secondaryR10(const Scope10& u,const Scene& s,const Pass& sun,
                       v3 origin,v3 direction,float4 hit){
    if(hit.x<=0.f)return v3(0.f);
    uint4 idx=s.tri[unsigned(hit.w)-1u];
    Vertex a=s.verts[idx.x],b=s.verts[idx.y],c=s.verts[idx.z];
    Pose r=s.poses[s.object[idx.x]];
    v3 w(1.f-hit.y-hit.z,hit.y,hit.z);
    v3 normal=unit(cross(r.dir(b.p-a.p),r.dir(c.p-a.p)));
    if(dot(normal,direction)>0.f)normal=-normal;
    Material m=s.mat[idx.w];
    v3 albedo=m.col;
    if(m.layer>=0.f){
        float tx=a.u*w.x+b.u*w.y+c.u*w.z,ty=a.v*w.x+b.v*w.y+c.v*w.z;
        float rho=1.14869835f*fminf(128.f,fmaxf(2.71320865f,hit.x*.116f));
        float4 skin=textureRead(s,tx,ty,int(m.layer),rho).a;
        albedo=mix(linear(from4(skin))*m.tint*(.359f+.641f*skin.w),albedo,.122f);
    }
    v3 p=origin+direction*hit.x;
    float nl=sat(dot(normal,u.sun.d));
    float lit=nl>.001f?lighting(sun,p,normal,nl):0.f;
    float4 f=circuit(s.object[idx.x],idx.w,u.plan.w?u.stamp.y:-1.f,
            a.p.x*w.x+b.p.x*w.y+c.p.x*w.z,p.z);
    albedo=mix(albedo,v3(.034f,.025f,.02f),f.w);
    v3 color=m.emission*from4(f)+albedo*(u.sun.ambient*(.91f+.56f*normal.z)+u.sun.color*(nl*lit*u.sun.power*.28f));
    if(u.plan.w){
        Bulb pick={v3(0.f),0.f,0.f};
        v3 tint(1,.31f,.043f);
        for(unsigned i=0u;i<u.counts.y;i++){
            Event10 e=u.events[16u+i];
            int kind=int(e.info.z+.25f);
            if(kind==1||(kind>6&&kind<14))continue;
            float radius=e.a.w;
            if(radius<.1f)continue;
            float k=kind>=14?fminf(26.f,e.rgbGain.w/(radius*radius)):e.rgbGain.w*7.f*expf(-5.1f*e.b.w/fmaxf(.01f,e.info.w));
            if(k<.02f)continue;
            Bulb b0=choose(pick,p,normal,from4(e.a),radius,k);
            if(b0.weight>pick.weight)tint=kind>=14?from4(e.rgbGain):v3(1.f,.322f,.075f);
            pick=b0;
        }
        if(pick.weight>.0f){
            float g=sat(.17f+dot(normal,unit(pick.center-p)));
            color+=albedo*tint*(g*pick.weight*.71f);
        }
        if(s.object[idx.x]<5u)color=color*mix(v3(1.f),v3(.74f,.57f,.44f),smooth(1800.f,1935.f,u.stamp.y));
    }
    return color;
}
__global__ void bounceR10(Scene s,Pass sun,Scope10 u,DeviceSoot10 soot,jetflow::Field flow,const PrimaryR10 *scene,
                    const BeamsR10 *raypack,const TracedR10 *hits,float4 *correction){
    unsigned x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    if(x>=u.dim.x||y>=u.dim.y)return;
    unsigned i=x+y*u.dim.x;
    PrimaryR10 g=scene[i];
    if(g.base.w<=0.f){correction[i]=make_float4(0.f,0.f,0.f,0.f);return;}
    BeamsR10 rays=raypack[i];
    TracedR10 path=hits[i];
    v3 start=from4(rays.origin),fromEye=unit(u.camera.eye-start);
    v3 spec=secondaryR10(u,s,sun,start,from4(rays.glint),path.glint);
    bool isOcean=g.panels.w>0.f;
    if(isOcean&&path.glint.x<=0.f)spec=from4(g.irradiance);
    v3 indirect=secondaryR10(u,s,sun,start,from4(rays.diffuse),path.diffuse);
    if(!isOcean&&path.diffuse.x<=0.f&&u.camera.eye.z>0.f){
        v3 v=clamp3(env(s,from4(rays.diffuse)),.0f,2.4f);
        indirect=.239f*v;
    }
    if(u.plan.w&&g.irradiance.w<.9f&&u.camera.eye.z>0.f){
        v3 rd=from4(rays.glint);
        float limit=path.glint.x>0.f?path.glint.x:rays.glint.w;
        for(unsigned j=0u;j<u.counts.y;j++){
            Event10 e=u.events[16u+j];int kind=int(e.info.z+.25f);
            if(kind==9||kind==12||kind==16||kind==10||kind==11||kind==13||kind==1)continue;
            v3 d=from4(e.a)-start;
            float t=dot(d,rd),r=e.a.w*2.39f;
            if(t+r<=0.f||t-r>limit||dot(d,d)-t*t>r*r)continue;
            spec=action::expulsion10(u,start,rd,limit,e,spec,make_uint2(x,y),soot.field);
        }
    }
    if(isOcean){
        v3 rd=from4(rays.glint);
        float limit=path.glint.x>0.f?path.glint.x:rays.glint.w;
        unsigned lanes=0;
        if(limit>0.f&&u.plan.z)for(unsigned j=0;j<19u&&j<s.cfg.ne;j++){
            Engine m=s.gas[j];
            if(m.gain<.002f||m.len<.01f)continue;
            if(shaft(start,rd,limit,m.p,m.d,m.r,m.len))lanes|=(1u<<j);
        }
        if(lanes)spec=volume(s,flow,start,rd,limit,spec,int(u.plan.z)<18?int(u.plan.z):18,
                    make_uint4(lanes,0u,0u,0u),u.camera.focal);
        correction[i]=with4(silver(g,spec,path.glint.x),1.f);
        return;
    }
    v3 correction0=evaluate(g,rays,fromEye,spec,indirect,path.glint.x,path.diffuse.x,
            path.lamp.x>0.f?1.f:0.f,path.fixture.x>0.f?1.f:0.f,u.sun.ambient,u.sun.d);
    correction[i]=with4(correction0,1.f);
}
__global__ void resolveR10(const PrimaryR10 *scene,const float4 *correction,v3 *base,int w,int h){
    int x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    if(x>=w||y>=h)return;
    int i=x+y*w;
    PrimaryR10 g=scene[i];
    if(g.base.w<=0.f)return;
    v3 delta=from4(correction[i]);
    float sum=1.f;
    for(int q=-2;q<=2;q++)for(int p=-2;p<=2;p++){
        if(p==0&&q==0)continue;
        if(x+p<0||y+q<0||x+p>=w||y+q>=h)continue;
        int j=i+p+q*w;
        float a=affinity(g,scene[j])*expf(-.371f*float(p*p+q*q));
        sum+=a;delta+=from4(correction[j])*a;
    }
    base[i]=clamp3(from4(g.base)+delta/sum,0.f,1.e7f);
}
__global__ void finishR10(Scene s,Scope10 u,jetflow::Field gas,const uint4 *masks,const float* dist,
                       const v3* base,v3 *acc){
    int x=blockDim.x*blockIdx.x+threadIdx.x,y=blockDim.y*blockIdx.y+threadIdx.y;
    if(x>=u.camera.width||y>=u.camera.height)return;
    int i=y*u.camera.width+x;
    v3 c=base[i];
    if(u.plan.z)c=volume(s,gas,u.camera.eye,unit(u.camera.ray(x+.5f,y+.5f)),dist[i],c,u.plan.z,
               masks[(y>>4)*((u.camera.width+15)>>4)+(x>>4)],u.camera.focal);
    acc[i]+=clamp3(c,0.f,72.f)*(1.f/u.plan.y);
}
}} // bw::beam10

