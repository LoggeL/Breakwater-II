#pragma once
#include "common10.cuh"
#include "../Emitter10.h"
#include "../Rect10.h"

// Finite-volume radiation. Match incident10.metal in scene-linear units.
// Distances here are metres. Depth keys already contain axial camera Z.
namespace bw { namespace deck10 {
struct HitSurface {
    v3 p,n,eye,albedo;
    float rough,metal,coat;
};
DEVICE float horizon10(const Pass& view,v3 p,v3 n,v3 vector,float spread){
    float len=sqrtf(dot(vector,vector));
    if(len<.2f)return 1.f;
    float power=0.f;
    const View& cam=view.cam;
    v3 off=p-cam.eye;
    float z=dot(off,cam.d);
    float eps=fmaxf(.018f,z*1.52f/cam.focal);
    off+=n*eps;
    float stop=fminf(.987f,fmaxf(.35f,1.f-spread*.79f/len));
    float maxThickness=fminf(3.84f,fmaxf(.40f,len*.037f));
    #pragma unroll 1
    for(int i=0;i<8;i++){
        float f=(float(i)+1.f)/8.f;
        v3 q=off+vector*(f*f*stop);
        float depthW=dot(q,cam.d);
        if(depthW<.04f)break;
        float scale=cam.focal/depthW;
        float x=cam.cx+dot(q,cam.r)*scale,y=cam.cy-dot(q,cam.u)*scale;
        if(x<0.f||y<0.f||x>=cam.width||y>=cam.height)break;
        float sampleZ=depth(view.z[int(x)+int(y)*cam.width]);
        float delta=depthW-sampleZ;
        float hit=smooth(.15f*eps,fmaxf(.048f,1.5f*eps),delta)*(1.f-smooth(.35f*maxThickness,maxThickness,delta));
        power=fmaxf(power,hit*(1.f-.35f*f));
    }
    return 1.f-.73f*power;
}
DEVICE v3 area10(const Pass& view,const HitSurface& s,v3 centre,float radius,v3 light,bool shadow){
    v3 off=centre-s.p;
    float r2=radius*radius;
    float length2=dot(off,off)+.0001f;
    if(length2>r2*205.f)return v3();
    float invD=rsqrtf(length2);
    v3 axis=off*invD;
    float span=radius*invD;
    float facing=dot(s.n,axis);
    float ndv=fmaxf(.023f,dot(s.n,s.eye));
    if(facing<=-span)return v3();
    float fall=(r2/(length2+r2))*(1.f-smooth(132.f,205.f,length2/r2));
    float ndl=sat(facing+.26f*fminf(1.7f,span));
    v3 diffuse=s.albedo*(.94f-.72f*s.metal)*(ndl*fall);
    v3 r=s.n*(2.f*dot(s.eye,s.n))-s.eye;
    float d=dot(r,axis);
    float lobe=fminf(.82f,fmaxf(.035f,.042f+s.rough*s.rough*.94f));
    float sigma2=span*span+lobe*lobe;
    float cone=sat((d+.32f)*.98f)*sq(fminf(1.f,span*rsqrtf(sigma2)));
    v3 diffuseBias=mix(v3(.043f),clamp3(s.albedo,.06f,.76f),s.metal);
    v3 fresnel=mix(diffuseBias,v3(.8f),pow5(1.f-ndv));
    v3 spec=fresnel*(cone*expf(-1.58f*fmaxf(0.f,1.f-d)/sigma2)*(.76f+.24f*ndl)*s.coat);
    float vis=shadow?horizon10(view,s.p,s.n,off,radius):1.f;
    return light*(diffuse+spec)*vis;
}
DEVICE v3 incident10(const Scope10& u,const Pass& view,const Scene& stage,
                     v3 p,v3 ray,const SurfaceResponse10& coating,v3 color,unsigned bodyID,unsigned pixel,brass10::Room10& fixture){
    const Pose& carrier=stage.poses[0];
    v3 origin(carrier.a.w,carrier.b.w,carrier.c.w);
    v3 ex(carrier.a.x,carrier.b.x,carrier.c.x);
    v3 ey(carrier.a.y,carrier.b.y,carrier.c.y);
    v3 ez(carrier.a.z,carrier.b.z,carrier.c.z);
    v3 rel=p-origin;
    v3 loc(dot(rel,ex),dot(rel,ey),dot(rel,ez));
    bool apron=loc.x> -206.f&&loc.x< -96.f&&loc.z> -24.4f&&loc.z<6.f&&loc.y> -258.f&&loc.y< -62.f;
    bool floorplate=apron&&loc.z< -22.74f&&dot(from4(coating.normalRough),ez)>.75f;
    HitSurface s={p,from4(coating.normalRough),-ray,from4(coating.albedoMetal),
                  coating.normalRough.w,coating.albedoMetal.w,floorplate?.21f:1.f};
    v3 received;
    if(apron){
        float aperture=smooth(161.f,256.f,-loc.y);
        float inside=(1.f-smooth(244.f,257.f,-loc.y))*smooth(66.f,91.f,-loc.y)*
         (1.f-smooth(46.f,55.f,fabsf(loc.x+151.5f)))*(1.f-smooth(-1.75f,3.8f,loc.z));
        float incoming=sat(dot(s.n,-ey));
        float spill=dot(s.n,ez)*.5f+.5f;
        float ambience=.212f+.201f*aperture+.238f*incoming+.115f*spill;
        v3 emission=coating.selfLight;
        v3 reflected=clamp3(color-emission,0.f,3.40282346e38f);
        float damaged=smooth(1172.f,1204.f,u.stamp.y)*(1.f-smooth(1261.f,1348.f,u.stamp.y));
        ambience+=damaged*(.594f+.782f*(1.f-spill));
        color=mix(color,emission+reflected*(v3(.829f,.983f,1.092f)*ambience),inside);
        v3 gate=origin-146.f*ex-266.f*ey+10.f*ez;
        v3 g=gate-p;
        float fog=1.f-.5f*smooth(-224.f,-163.f,loc.y);
        float light=dot(s.n,unit(g));
        float shadow=light>0?horizon10(view,p,s.n,g,52.f):.4f;
        color+=v3(.92f,1.012f,1.254f)*s.albedo*(fmaxf(0.f,light)*shadow*(.87f-.56f*s.metal)*inside*fog*.366f);
        v3 top=brass10::local(s.n,ex,ey,ez);
        v3 from=brass10::local(s.eye,ex,ey,ez);
        color+=brass10::rails(loc,top,from,s.albedo,s.rough,s.metal,u.stamp.y)*(.24f*inside);
        fixture=brass10::rectangle10(loc,top,from,s.albedo,s.rough,s.metal,
            u.stamp.y,floorplate?1.f:0.f,unsigned(u.randoms.z),pixel,inside*.79f);
        fixture.source=ex*fixture.source.x+ey*fixture.source.y+ez*fixture.source.z;
        color+=fixture.radiance;
        // The bright aperture illuminates the treadways on either side of
        // the jet, including the edge of the newly lifted deck.
        float open=inside*aperture*(.41f+.59f*spill);
        color+=v3(.83f,.947f,1.128f)*s.albedo*(open*(.138f-.083f*s.metal));
        // Two moving lights per nozzle, following the jet rather than the rails.
        if(u.stamp.y>=952.f&&u.stamp.y<1175.f){
            #pragma unroll 1
            for(int j=67;j<71&&j<stage.cfg.ne;j++){
                const Engine& m=stage.gas[j];float k=m.gain;
                if(k<.003f)continue;
                v3 d=m.p-p;
                if(dot(d,d)>1100.f)continue;
                float size=m.r;
                v3 source=m.p+m.d*fminf(2.2f,.25f*m.len);
                v3 jetLight=v3(1.f,.486f,.187f)*(2.1f+7.61f*sqrtf(k))*smooth(0.f,.26f,k);
                if(bodyID==20u&&j<69)jetLight*=.092f;
                received+=area10(view,s,source,1.53f*size,jetLight,true);
                received+=area10(view,s,source+m.d*(.28f*m.len),size*2.7f,jetLight*v3(.31f,.42f,.58f),false);
            }
        }
    }
    for(u32 i=0;i<u.counts.y;i++){
        const Event10& e=u.events[16+i];
        int kind=int(e.info.z+.25f),num=int(e.info.x+.25f);
        if(kind==12&&num==43){
            // Two finite sources in the open hoist. Feed RT4's fixture ray
            // only where the actual hangar lights are absent. Their shadows
            // then include the back of the coaming and passing fragments.
            float age=e.b.w;
            float live=e.rgbGain.w*smooth(1.857f,2.079f,age)*(1.f-smooth(4.25f,8.75f,age));
            v3 v=p-from4(e.a);
            if(live>.001f&&dot(v,v)<9604.f){
                float t=age-1.853f;
                float gust=1.f+.17f*sinf(8.7f*t)+.08f*sinf(14.71f*t+.3f);
                v3 amber=v3(1.f,.244f,.067f)*(live*gust);
                v3 mainFire=from4(e.a)+ey*16.f+ex*.41f+ez*(6.72f+1.57f*sinf(9.31f*t));
                v3 portFire=from4(e.a)+ey*14.f-ex*10.4f+ez*(2.68f+.96f*sinf(13.13f*t+.29f));
                v3 a=area10(view,s,mainFire,7.56f,amber*19.4f,true);
                v3 b=area10(view,s,portFire,5.86f,amber*15.3f,true);
                received+=a+b;
                float wa=dot(a,v3(.2126f,.7152f,.0722f));
                float sum=wa+dot(b,v3(.2126f,.7152f,.0722f));
                if(sum>.001f&&fixture.weight<=.001f){
                    unsigned seed=pixel*0x3a9d8b27u+unsigned(u.randoms.z)*439621u;
                    v3 target=brass10::random10(seed)*sum<wa?mainFire:portFire;
                    target+=ex*(4.4f*brass10::random10(seed+79u)-2.2f)+ez*(5.f*brass10::random10(seed+91u)-2.5f);
                    fixture.source=target-p;
                    fixture.radiance=a+b;
                    fixture.weight=sum;
                }
            }
            continue;
        }
        if(kind==13&&num>=145&&num<=148){
            auto vent=brass10::leak(e);
            received+=area10(view,s,vent.pos,vent.radius,vent.flux,true);
            continue;
        }
        if(kind==3&&num==43){
            v3 toDeck=p-from4(e.a);
            if(dot(toDeck,toDeck)>147456.f||e.b.w<0.f||e.b.w>1.18f)continue;
            if(e.b.w<.198f){
                auto plug=brass10::scar(origin,ex,ey,ez,e.b.w);
                received+=area10(view,s,plug.pos,plug.radius,plug.flux*e.rgbGain.w,true);
            }
            if(e.b.w>.092f){
                auto flare=brass10::chamber(origin,ex,ey,ez,e.b.w);
                received+=area10(view,s,flare.pos,flare.radius,flare.flux*e.rgbGain.w,true);
            }
            continue;
        }
        if(kind==16&&num==360&&(bodyID==56u||(bodyID>=82u&&bodyID<=165u)))
            color=brass10::entryLip(color,p,e);
        if(kind>=14){
            float radius=fmaxf(.60f,e.a.w);
            float scale=kind==14?7.53f:kind==15?4.82f:.99f;
            if(num>=192&&num<=194)scale=9.76f;
            float power=e.rgbGain.w*scale/(radius*radius);
            if(num==201)power*=.27f*smooth(1101.f,1107.f,u.stamp.y);
            if(kind==16&&num==181)power*=.52f;
            v3 lamps=from4(e.rgbGain)*fminf(54.f,power);
            v3 dif=s.p-from4(e.a);
            float bounce=.022f/(1.f+dot(dif,dif)/(3.21f*radius*radius));
            float reflectivity=(num>=192&&num<=194)?.297f:kind==16?.021f:.296f;
            v3 under=from4(e.a)-ez*fmaxf(0.f,dot(from4(e.a)-origin,ez)+22.81f);
            v3 recycled=lamps*(.842f+.86f*fmaxf(0.f,dot(-ez,s.n)))*v3(1.f,.85f,.71f);
            if(kind!=16||(num>=192&&num<=194))received+=area10(view,s,under,radius*1.46f,recycled*reflectivity,false);
            received+=area10(view,s,from4(e.a),radius,lamps,true)+s.albedo*lamps*bounce;
            continue;
        }
        if(kind<0||kind>6||kind==1||e.rgbGain.w<.006f)continue;
        float life=e.info.w,age=e.b.w;
        if(age<0.f||age>=life)continue;
        v3 delta=p-from4(e.a);
        if(dot(delta,delta)>e.a.w*e.a.w*103.f)continue;
        float f=age/fmaxf(.01f,life);
        v3 source=from4(e.a);
        float size=e.a.w;
        v3 light(1.f,.375f,.095f);
        float amount=0.f;
        if(kind==4){
            float rise=smooth(.001f,.032f,age);
            float head=expf(-age*5.2f);
            float push=1.f-expf(-age*8.46f);
            source+=-ex*(18.9f*push)-ez*(1.9f*push)+ey*(3.28f*push);
            size=(4.6f+9.13f*push);
            amount=rise*(14.f*head+1.93f*(1.f-smooth(.26f,.58f,age)));
            light=mix(v3(1.f,.343f,.092f),v3(1.f,.781f,.476f),head);
        }else if(kind==2){
            float h=expf(-f*13.8f);
            source+=from4(e.b)*(e.a.w*.61f*(1.f-h));
            size*=.33f+.64f*(1.f-h);
            amount=9.4f*h+.96f*expf(-f*5.34f);
            light=mix(light,v3(1.f,.696f,.384f),h);
        }else if(kind==3||kind==5||kind==6){
            float h=smooth(.018f,.068f,f),k=1.f-smooth(.33f,.62f,f);
            if(kind==5)h=smooth(.0f,.031f,f);
            if(num==43){
                float pull=smooth(.105f,.205f,age);
                source+=v3(-29.8f,16.9f,-8.7f)*(1.f-smooth(.127f,.4f,age))*pull;
                light=mix(v3(1.f,.047f,.005f),light,pull);
                h*=pull;
            }
            source.z+=(num==22?-1.f:1.f)*e.a.w*(.093f+.45f*h);
            size*=.12f+.45f*h;
            amount=(1.68f+8.76f*expf(-f*7.42f))*h*k+(kind==3?.76f:3.74f)*expf(-age*21.f);
        }else{
            size*=.73f+.33f*smooth(.012f,.28f,f);
            amount=3.56f*expf(-f*5.26f);
        }
        if(amount<.025f)continue;
        amount*=e.rgbGain.w*(.91f+.19f*grain(v3(7.7f*num,age*18.6f,num*-.21f)));
        received+=area10(view,s,source,size,light*amount,true);
    }
    return color+received;
}
}} // namespace bw::deck10
