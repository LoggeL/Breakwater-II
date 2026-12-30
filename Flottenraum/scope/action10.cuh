#pragma once
#include "common10.cuh"
#include "billow10.cuh"

namespace bw {
#include "../Pulse10.h"
namespace action {
using billow::yzx;
using billow::zxy;
using billow::magnitude;
DEVICE float signedInv(float x){return 1.f/copysignf(fmaxf(fabsf(x),1.e-7f),x);}
DEVICE unsigned boundSteps(unsigned count,unsigned high){return count<5u?5u:(count>high?high:count);}
DEVICE bool slab(v3 p,v3 w,v3 lo,v3 hi,float limit,float2& interval){
    v3 inv(signedInv(w.x),signedInv(w.y),signedInv(w.z));
    v3 a=(lo-p)*inv,b=(hi-p)*inv;
    v3 m(fminf(a.x,b.x),fminf(a.y,b.y),fminf(a.z,b.z));
    v3 M(fmaxf(a.x,b.x),fmaxf(a.y,b.y),fmaxf(a.z,b.z));
    interval=make_float2(fmaxf(0.f,vmax(m)),fminf(limit,fminf(M.x,fminf(M.y,M.z))));
    return interval.y>interval.x;
}
// Reuse the preintegrated gas and small eddy table. Every reconstruction
// is a pure function of the pose history, camera and story clock.
DEVICE v3 project(v3 v,v3 x,v3 y,v3 z){
    return v3(dot(v,x),dot(v,y),dot(v,z));
}
__device__ inline v3 residue(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,
                      v3 bg,uint2 xy,cudaTextureObject_t atlas){
    float radius=e.a.w;
    v3 f=from4(e.b),r=unit(cross(v3(0,0,1),f)),h=cross(f,r);
    v3 p=project((eye-from4(e.a))/radius,f,r,h),w=project(ray,f,r,h);
    float t=e.b.w;
    float slip=e.rgbGain.x;
    float shear=1.f-expf(-.61f*slip),sweep=.53f*shear;
    // Hot upper wisps roll upwind as the cooler ash beneath them settles.
    p.z=p.z*(1.f-.24f*shear)+.423f*shear;
    w.z*=1.f-.24f*shear;
    p.y-=sweep*p.z;w.y-=sweep*w.z;
    p.x-=shear*.29f*p.z;w.x-=shear*.29f*w.z;
    float2 hit;
    if(!slab(p,w,billow::lower(0u)-v3(.27f*shear),billow::upper(0u)+v3(.27f*shear),limit/radius,hit))return bg;
    // At great distance the volume is only a few dozen pixels across.
    float px=u.camera.focal/fmaxf(1.f,(hit.x+hit.y)*.5f);
    float fidelity=smooth(42.f,276.f,px);
    unsigned maxSteps=unsigned(blend(12.f,u.plan.y>2?36.f:27.f,fidelity));
    unsigned steps=boundSteps(unsigned((hit.y-hit.x)*blend(4.f,10.f,fidelity)+1.f),maxSteps);
    float ds=(hit.y-hit.x)/float(steps);
    float jitter=.053f+.894f*random01(xy.x+xy.y*u.dim.x+398921u*unsigned(u.randoms.z));
    v3 q=p+w*(hit.x+jitter*ds),color=v3(0.f);
    float tr=1.f;
    float age=e.info.w;
    float decay=e.rgbGain.w;
    float shift=1.f-expf(-.61f*t);
    #pragma unroll 1
    for(unsigned i=0;i<steps;i++,q+=w*ds){
        // Large-scale entrainment carries older material farther across the
        // wake. Vary the distorted parcel position, never the atlas identity.
        v3 adv=q+v3(-.25f*t,.13f*t,-.21f*t);
        float4 curl=billow::micro(atlas,adv*2.39f);
        v3 v=q+shift*(.251f*from4(curl)+.104f*yzx(from4(curl)));
        float4 cloud=billow::look(atlas,v,age,0u,13u);
        if(cloud.x<.00075f)continue;
        float den=cloud.x*decay*(1.f+.56f*shift*curl.w);
        float absorb=1.f-expf(-7.38f*den*ds);
        float top=cloud.z*(.67f+.33f*cloud.w);
        v3 smoke=mix(v3(.003f,.0036f,.0048f),v3(.118f,.132f,.155f),top);
        color+=tr*absorb*smoke;
        tr*=1.f-absorb;
        if(tr<.005f)break;
    }
    return bg*tr+color;
}
__device__ inline v3 wisp(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,
                   v3 bg,uint2 xy,cudaTextureObject_t atlas){
    v3 o=eye-from4(e.a);
    float span=magnitude(from4(e.b));
    if(span<1.e-6f)return bg;
    v3 axis=from4(e.b)/span,side=unit(cross(v3(0,0,1),axis)),up=cross(axis,side);
    v3 p=project(o,side,up,axis),w=project(ray,side,up,axis);
    float2 arc=make_float2(dot(from4(e.rgbGain),side),dot(from4(e.rgbGain),up));
    float r0=e.a.w,r1=e.info.w;
    float pad=1.71f*r1;
    float2 hit;
    v3 lo(fminf(arc.x,0.f)-pad,fminf(arc.y,0.f)-pad,-.67f*r0);
    v3 hi(fmaxf(arc.x,0.f)+pad,fmaxf(arc.y,0.f)+pad,span);
    if(!slab(p,w,lo,hi,limit,hit))return bg;
    float px=r0*u.camera.focal/fmaxf(1.f,(hit.x+hit.y)*.5f);
    if(px<.27f)return bg;
    float detail=smooth(1.5f,19.f,px);
    unsigned maxSteps=unsigned(blend(8.f,u.plan.y>2?25.f:19.f,detail));
    unsigned steps=boundSteps(unsigned((hit.y-hit.x)*1.79f/r0+1.f),maxSteps);
    float ds=(hit.y-hit.x)/float(steps);
    float jitter=.083f+.823f*random01(xy.y*u.dim.x+xy.x+398921u*unsigned(u.randoms.z)+1933u);
    v3 q=p+w*(hit.x+jitter*ds);
    float tr=1.f;
    v3 color=v3(0.f);
    float age=e.b.w,seed=e.info.x;
    float duration=e.info.y;
    #pragma unroll 1
    for(unsigned k=0;k<steps;k++,q+=w*ds){
        float s=sat(q.z/span);
        v3 local=v3(q.x,q.y,0.f)-v3(arc.x,arc.y,0.f)*(4.f*s*(1.f-s));
        float r=blend(r0,r1,s*(1.29f-.29f*s));
        if(dot(local,local)>2.98f*r*r)continue;
        v3 uv=local/r;
        float time=age-duration*(.68f*s+.32f*sqrtf(s));
        float turn=seed*3.13f+time*4.63f;
        uv+=v3(.37f*sinf(turn)+.28f*cosf(turn*2.03f),.36f*cosf(turn*1.63f),0.f)*smooth(0.f,.42f,s);
        v3 parcel=v3(uv.x*1.21f,uv.y*1.21f,-time*5.11f)+seed*v3(7.43f,19.1f,11.13f);
        float4 large=billow::micro(atlas,parcel);
        float4 mid=billow::micro(atlas,zxy(parcel)*2.65f+from4(large)*1.04f);
        float4 grit=billow::micro(atlas,yzx(parcel)*6.37f+from4(mid)*.89f);
        uv.x+=(.49f+.37f*s)*large.x+.23f*mid.x+.095f*grit.y;
        uv.y+=(.49f+.37f*s)*large.y+.23f*mid.y+.095f*grit.z;
        float radial=dot(uv,uv);
        float rag=.52f*large.z+.33f*mid.z+.26f*grit.x;
        float coverage=sat((.71f+rag-radial)*1.43f);
        float taper=smooth(-.66f,.42f,q.z/r0)*(1.f-smooth(.55f,1.f,s));
        float soot=coverage*taper*(1.f-.56f*s)*(.78f+.45f*large.w+.31f*mid.w+.20f*grit.w);
        float alpha=1.f-expf(-fmaxf(0.f,soot)*1.49f*e.rgbGain.w*ds/r);
        float top=sat(.34f+.41f*uv.y+.19f*grit.x+.26f*s);
        v3 pigment=mix(v3(.006f,.007f,.009f),v3(.132f,.149f,.174f),top*top);
        color+=tr*alpha*pigment;
        tr*=1.f-alpha;
        if(tr<.008f)break;
    }
    return bg*tr+color;
}
// Exposure-time fire control. Round trails terminate at the recorded target.
// The same ray limit clips plumes and moving impact volumes against opaque steel.
DEVICE float distanceLine10(v3 eye,v3 dir,v3 a,v3 b,float &u,float &dist){
    v3 q=a-eye,d=b-a;
    float den=dot(d,dir),s=dot(q,dir);
    v3 dr=d-dir*den,dc=q-dir*s;
    u=sat(-dot(dr,dc)/fmaxf(1.e-7f,dot(dr,dr)));
    dist=s+den*u;
    return magnitude(dc+dr*u);
}
__device__ inline v3 trail10(v3 eye,v3 ray,float limit,Event10 e,v3 bg,float focal){
    v3 tip=from4(e.b),a=from4(e.a),d=unit(tip-a);
    float span=magnitude(tip-a);
    float along,z;
    v3 tail=tip-d*(e.b.w+.61f*span);
    float r=distanceLine10(eye,ray,tail,tip,along,z);
    if(z<0.f||z>limit+1.f)return bg;
    float radius=fmaxf(.3f*e.a.w,.62f*z/focal);
    float v=r/radius;
    if(v>6.f)return bg;
    float head=expf(-1.04f*v*v)*(.08f+1.23f*along*along);
    float haze=expf(-.117f*v*v)*(.055f+.026f*along);
    v3 c=mix(from4(e.rgbGain),v3(1),.42f*along);
    return bg+c*((head*8.46f+haze*1.6f)*e.rgbGain.w);
}
// Optional Cycles #14. Distances measured aft of the nose, in body lengths.
// This is the rounds.primer amber mesh profile, including the two gas cones.
// Intersect the actual scene depth so either barrel or the armour hides it.
__device__ inline v3 pitShell14(v3 eye,v3 ray,float limit,v3 bg,v3 tip,
                        v3 d,float span,float radius,v3 sun){
    v3 relative=eye-tip;
    float focus=-dot(relative+d*span,ray);
    v3 ball=relative+d*span+ray*focus;
    if(focus+1.02f*span<=0.f || focus-1.02f*span>=limit ||
       dot(ball,ball)>1.041f*span*span)return bg;
    // Resolve each closed frustum around the closest approach to minimise
    // cancellation across long camera distances. Last two columns are radii.
    const float profile[18][4]={
        {.968f,1.f,.130f,.107f}, {.774f,.968f,.130f,.130f},
        {.733f,.774f,.122f,.130f}, {.695f,.733f,.122f,.122f},
        {.641f,.695f,.123f,.122f}, {.317f,.641f,.123f,.123f},
        {.170f,.317f,.091f,.123f}, {.061f,.170f,.049f,.091f},
        {0.f,.061f,.004f,.049f}, {.977f,1.001f,.126f,.126f},
        {.8855f,.9145f,.132f,.132f}, {.8125f,.8275f,.132f,.132f},
        {.651f,.705f,.129f,.129f}, {.573f,.591f,.128f,.128f},
        {.371f,.385f,.125f,.125f}, {1.002f,1.024f,.111f,.111f},
        {1.0165f,1.4435f,.102f,.049f}, {1.440f,2.002f,.053f,.005f}
    };
    v3 p=relative+ray*focus;
    float h=-dot(p,d),dh=-dot(ray,d),scale=radius/.132f;
    v3 side=p+d*h,dr=ray+d*dh;
    float vr=dot(dr,dr),vx=dot(side,dr),vv=dot(side,side);
    int hit=-1;
    float best=limit;
    v3 normal=v3(0.f);
    for(int i=0;i<18;i++){
        float lo=profile[i][0]*span,hi=profile[i][1]*span;
        float r=profile[i][2]*scale,q=profile[i][3]*scale;
        float k=(q-r)/(hi-lo),r0=r+(h-lo)*k,s=k*dh;
        float A=vr-s*s,B=vx-s*r0,C=vv-r0*r0,det=B*B-A*C;
        if(det>0.f){
            float disc=sqrtf(det),div=B<0.f?-B+disc:A;
            if(fabsf(div)>1.e-10f){
                float at=(B<0.f?C:-B-disc)/div;
                float z=h+at*dh,t=focus+at;
                if(t>0.f&&t<best&&z>=lo-.000025f&&z<=hi+.000025f){
                    best=t;hit=i;
                    normal=unit(side+dr*at+d*(k*(r0+at*s)));
                }
            }
        }
        if(fabsf(dh)>.000001f){
            float at=((dh>0.f?lo:hi)-h)/dh,t=focus+at,cap=dh>0.f?r:q;
            v3 xy=side+dr*at;
            if(t>0.f&&t<best&&dot(xy,xy)<=cap*cap){
                best=t;hit=i;normal=dh>0.f?d:-d;
            }
        }
    }
    if(hit<0)return bg;
    // Amber driving rings and heel. Only this prop, no additional muzzle or
    // impact light, synthetic streak, procedural fume or world-space flare.
    if(hit==9||hit==15)return v3(1.f,.62f,.259f)*(31.f*.63f);
    if(hit==10||hit==16)return v3(1.f,.276f,.033f)*(13.9f*.76f);
    if(hit==11||hit==14||hit==17)return v3(1.f,.139f,.076f)*(2.191f*.87f);
    float axial=(h+(best-focus)*dh)/span;
    v3 paint=v3(.058f,.069f,.082f);
    if(hit==1||hit==12)paint=v3(.442f,.191f,.082f);
    if(hit==2||hit==7||hit==13)paint=v3(.145f,.165f,.177f);
    if(hit==3||hit==8)paint=v3(.183f,.209f,.222f);
    if(hit==4)paint=v3(.042f,.047f,.051f);
    if(hit==6)paint=v3(.081f,.094f,.107f);
    float fres=powf(1.f-sat(dot(-ray,normal)),5.f);
    float glint=powf(sat(dot(ray-normal*(2.f*dot(ray,normal)),sun)),33.f);
    float sky=sat(.49f+.51f*normal.z);
    // A broad overcast highlight follows the cylindrical shoulder.
    v3 strip=unit(d*dot(ray,d)-ray+v3(0.f,0.f,.183f));
    float sheen=powf(sat(dot(normal,strip)),21.f)*((hit>=6&&hit<=8)?.31f:1.f);
    float turning=.98f+.019f*sinf(253.f*axial);
    v3 key=v3(.168f,.216f,.275f)+sky*v3(.541f,.608f,.665f);
    // Short-range colour reflected by the two narrow luminous bands.
    float ring0=(axial-.378f)*61.f,ring1=(axial-.82f)*59.f;
    float reflected=.46f*(expf(-ring0*ring0)+expf(-ring1*ring1));
    return paint*turning*(key+.445f*sat(dot(normal,sun))*v3(1.f,.914f,.815f))
           +v3(.252f,.278f,.301f)*sheen
           +v3(1.f,.133f,.043f)*reflected
           +v3(.141f,.167f,.196f)*fres+glint*v3(.48f,.41f,.36f);
}
// An actual shell inside the trail. Intersect its moving axisymmetric
// silhouette and shade in object coordinates, so a chase lens sees a
// rotating copper base while a wide lens still sees a brief streak.
__device__ inline v3 flight10(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,v3 bg){
    v3 tip=from4(e.b),tail=from4(e.a),d=unit(tip-tail);
    float rad=e.a.w,span=e.b.w;
    if(e.info.x==14.f&&e.info.w==-14.f)
        return pitShell14(eye,ray,limit,bg,tip,d,span,rad,u.sun.d);
    v3 base=tip-d*span,o=eye-base;
    float f=u.camera.focal;
    float pixels=rad*f/fmaxf(1.f,magnitude(o));
    if(pixels<2.1f || span<.01f || dot(d,d)<.01f)return trail10(eye,ray,limit,e,bg,f);
    float spin=u.stamp.y*.737f+e.info.x;
    float z=dot(o,d),b=dot(ray,d);
    v3 v=o-z*d,dr=ray-b*d;
    float den=fmaxf(1.e-10f,dot(dr,dr));
    float l=-dot(v,dr)/den;
    v3 close=v+l*dr;
    float delta=rad*rad-dot(close,close);
    float limit0=limit,zpos=0,rim=0;
    v3 normal=v3(0.f);
    v3 travel;
    bool cap=false;
    // Optional tracking-prop profile. Work in a ray frame close to the
    // shoulder to keep the conic roots stable even from a distant camera.
    bool rd13=e.info.x==13.f && e.info.w==-13.f;
    if(rd13){
        float src13=(u.stamp.y-672.f)*(5.f/13.f);
        spin=.0174532925f*(u.stamp.y<671.5f ? 71.f+(u.stamp.y-608.4f)*(864.f/62.6f)
            : 999.46f+src13*12.47f);
    }
    if(rd13 && delta>=0.f){
        const float h13[13]={0.f,.036f,.068f,.135f,.253f,.352f,.774f,2.642f,3.43f,4.022f,4.659f,5.161f,5.416f};
        const float r13[13]={.269f,.537f,.561f,.579f,.575f,.579f,.574f,.552f,.515f,.417f,.247f,.097f,.006f};
        float focus=-dot(o,ray);
        v3 side=v+dr*focus;
        float height=z+focus*b;
        float vx=dot(side,dr),vv=dot(side,side),vr=dot(dr,dr);
        float size=span/5.416f,rs=rad/.579f;
        for(int i=0;i<12;i++){
            float lo=h13[i]*size,hi=h13[i+1]*size;
            float slope=rs*(r13[i+1]-r13[i])/(hi-lo);
            float r0=rs*r13[i]+slope*(height-lo),s=slope*b;
            float A=vr-s*s,B=vx-s*r0,C=vv-r0*r0;
            float det=B*B-A*C;
            if(det<=0.f)continue;
            float root=sqrtf(det);
            float den13=B<0.f ? -B+root : A;
            if(fabsf(den13)<1.e-10f)continue;
            float u13=(B<0.f ? C : -B-root)/den13;
            float t=focus+u13,h=height+b*u13;
            if(t<=0.f||t>=limit0||h<lo-.00008f||h>hi+.00008f)continue;
            limit0=t;
            normal=unit(side+dr*u13-d*(slope*(r0+s*u13)));
        }
        // Close both ends of the solid with real discs.
        if(fabsf(b)>.00001f){
            float plane=b>0.f?-z/b:(span-z)/b;
            float radius13=rs*(b>0.f?.269f:.006f);
            v3 p=v+dr*plane;
            if(plane>0.f&&plane<limit0&&dot(p,p)<=radius13*radius13){
                cap=b>0.f;limit0=plane;normal=cap?-d:d;
            }
        }
        // The small primer disc and the next bevel share the end stamp.
        cap=cap||(limit0<limit && z+limit0*b<.037f*size);
    }else if(delta>=0.f){
        float a=l-sqrtf(delta/den),h=z+a*b;
        if(a>0.f && a<limit0 && h>=0 && h<=span-rad){
            limit0=a;normal=unit(v+a*dr);
        }
        float plane=b>0.f?-z/b:-1.f;
        if(plane>0.f&&plane<limit0&&b>0.f&&magnitude(v+dr*plane)<=rad){
            cap=true;limit0=plane;normal=-d;
        }
        v3 v2=o-d*(span-rad);
        float centre=-dot(v2,ray);
        v3 dist=v2+ray*centre;
        float offset=sq(rad)-dot(dist,dist);
        float t=centre-sqrtf(fmaxf(0.f,offset));
        if(offset>0.f && t>0.f && t<limit0){
            cap=false;limit0=t;normal=unit(v2+ray*t);
        }
    }
    v3 result=bg;
    float strength=e.rgbGain.w;
    if(limit0<limit){
        travel=o+ray*limit0;zpos=dot(travel,d);
        v3 off=(travel-d*zpos)/rad;
        v3 x=unit(cross(d,v3(0,0,1))),y=cross(x,d);
        float co=cosf(spin),si=sinf(spin),h=dot(off,x),k=dot(off,y);
        v3 q(co*h+si*k,co*k-si*h,0.f);
        float angle=atan2f(q.y,q.x);
        rim=magnitude(q);
        v3 uv=v3(q.x,q.y,zpos/rad);
        float rough=grain(uv*31.f);
        float scratch=grain(uv*v3(127,127,7));
        float bands=1.f-smooth(.04f,.065f,fminf(fabsf(zpos/rad-.4f),fabsf(zpos/rad-.63f)));
        if(rd13){
            float along=zpos*5.416f/span;
            float bevel=fminf(fabsf(along-.135f),fminf(fabsf(along-.352f),fabsf(along-.762f)));
            bands=1.f-smooth(.017f,.039f,bevel);
        }
        float scrape=.55f+.286f*rough+.162f*scratch;
        v3 paint=mix(v3(.044f,.059f,.067f),v3(.313f,.104f,.029f),fmaxf(bands,float(cap||zpos/rad<.18f)));
        if(rd13 && !cap){
            float along=zpos*5.416f/span;
            float copper=1.f-smooth(.785f,.86f,along);
            paint=mix(v3(.034f,.048f,.061f),v3(.307f,.104f,.032f),copper);
            paint*=1.f-.54f*bands;
        }
        if(cap){
            float outerRing=smooth(.68f,.71f,rim)*(1.f-smooth(.86f,.88f,rim));
            float lip=fabsf(rim-.779f)-.048f;
            float scratchRing=1.f-smooth(.004f,.02f,fabsf(rim-.452f));
            float stamp=cosf(17.f*angle+sinf(angle*10.f))*.5f+.5f;
            float lathe=sinf(rim*147.f)*.5f+.5f;
            paint*=.82f+.222f*lathe-.637f*outerRing*(.36f+.64f*stamp)-.32f*scratchRing;
            paint*=.86f+.14f*rough-.26f*(1.f-smooth(-.05f,.012f,lip));
            paint+=v3(.075f*scratch*scratch*scratch);
            paint=mix(paint,v3(.094f,.043f,.021f),1.f-smooth(.177f,.212f,rim));
            normal=unit(-d+off*(1.17f*smooth(.87f,1.f,rim)+.16f*lathe+.9f*outerRing*cosf(38.f*rim))+
                y*rough*.14f);
        }else{
            v3 tangent=unit(cross(d,normal));
            float helical=sinf(angle*61.f+zpos*2.f);
            paint*=.76f+.287f*scratch+.147f*helical-.32f*expf(-sq((zpos/rad-2.22f)*9.f));
            normal=unit(normal+tangent*(helical*.016f+scratch*.05f));
        }
        float fres=.03f+.97f*pow5(1.f-sat(dot(-ray,normal)));
        float glint=powf(sat(dot(ray-normal*(2.f*dot(ray,normal)),u.sun.d)),19.f);
        v3 light=v3(.28f,.321f,.41f)*(.82f+.5f*normal.z)+u.sun.color*(.98f*sat(dot(normal,u.sun.d)));
        v3 surface=paint*scrape*light+v3(.29f,.374f,.416f)*fres*(.641f+.49f*rough)+glint*v3(2.5f,1.9f,1.5f);
        float glow=cap?(.044f+.077f*rim+.066f*grain(uv*5.f)):(.047f*bands+.016f);
        if(cap){
            surface+=v3(.617f,.06f,.008f)*smooth(.72f,.81f,rim)*(1.f-smooth(.82f,.855f,rim))*(.21f+scratch*.4f);
            surface+=v3(1.05f,.133f,.012f)*expf(-sq(rim*7.9f));
        }
        surface+=v3(.72f,.143f,.025f)*glow;

        if(rd13){
            float along=zpos*5.416f/span;
            float patina=smooth(.036f,.88f,rough);
            float turning=.5f+.5f*sinf(along*366.f+scratch*2.7f);
            float ring=1.f-smooth(.008f,.026f,fminf(fabsf(along-2.505f),fabsf(along-3.237f)));
            float grain13=(.65f+.31f*patina+.08f*turning)*(1.f-.52f*ring);
            float edge=smooth(.41f,1.f,fres);
            float sky13=smooth(-.84f,.77f,normal.z);
            surface*=grain13*(cap?.58f:.79f);
            if(!cap){
                float heel=1.f-smooth(.74f,.85f,along);
                v3 fill=mix(v3(.018f,.032f,.041f),v3(.171f,.064f,.022f),heel);
                surface+=fill*grain13*(.29f+sky13+.126f*edge);
            }
        }
        result=mix(bg,surface,strength);
    }
    float streak=smooth(2.f,9.f,pixels);
    v3 distant=trail10(eye,ray,limit,e,bg,f);
    if(limit0>=limit){
        float along,dist;
        v3 aft=base-d*fminf(span*4.f,.5f*magnitude(o));
        float q=distanceLine10(eye,ray,base,aft,along,dist);
        if(dist>0.f&&dist<limit&&q<rad*4.f){
            v3 q3=(o+ray*dist)/rad;
            float turbulence=grain(q3*1.24f+v3(u.stamp.y*.258f,0.f,.148f*u.stamp.y));
            float halo=expf(-sq(q/rad)*.724f)*(1.f-along)*(turbulence+.06f)*.34f;
            float flare=(e.info.x==13.f?1.f:0.f)*(1.f-smooth(674.f,678.9f,u.stamp.y));
            // Narrow tracer inside the wider luminous wake. The tracer
            // terminates at the recessed cap, even in a full profile shot.
            float tracer=expf(-sq(q/rad)*184.f)*(1.f-.35f*along);
            float hotbase=expf(-sq(q/rad)*13.2f)*expf(-along*7.f);
            result+=halo*from4(e.rgbGain)*strength;
            result+=v3(1.f,.624f,.31f)*flare*strength*(1.71f*tracer+1.94f*hotbase);
        }
    }
    return mix(distant,result,streak);
}
__device__ inline v3 cannon10(v3 eye,v3 ray,float limit,Event10 e,v3 bg){
    float age=e.b.w,part=sat(age/fmaxf(.001f,e.info.w)),r=e.a.w;
    v3 d=from4(e.b),mouth=from4(e.a);
    float z,a;
    v3 head=mouth+d*r*(1.71f+1.45f*part);
    float dx=distanceLine10(eye,ray,mouth,head,a,z);
    if(z<=0||z>=limit+r*2.f||dx>2.4f*r)return bg;
    v3 p=(eye+z*ray-mouth)/r;
    float haze=grain(3.83f*p+v3(e.info.x,12,-age*6.71f));
    float size=r*(.33f+.427f*sinf(a*2.7f)+.44f*part);
    float core=expf(-sq(dx/size)*(1.79f+1.94f*haze))*(1.f-.63f*a);
    float glow=expf(-sq(dx/r)*.61f)*.1f;
    float active=e.rgbGain.w*expf(-2.87f*part);
    float occlude=1.f-smooth(limit-r,limit+2.f*r,z);
    v3 flame=mix(v3(1,.31f,.06f),v3(1,.831f,.54f),sat(core*2.f));
    return bg+flame*active*(core*14.f+glow*1.27f)*occlude;
}
__device__ inline float plumeNoise10(v3 x,float time){
    float p1=grain(x*1.83f+v3(0,time*.25f,-time*.83f));
    float p2=grain(x*4.953f+v3(2*time,2.4f,-time*1.44f));
    float p3=grain(x*12.69f+v3(11.13f,-time*2.6f,-time*2.47f));
    float p4=grain(x*29.12f+v3(1.7f,-time*3.1f,-time*3.7f));
    return p1*.501f+p2*.273f+p3*.15f+p4*.076f;
}
__device__ inline v3 volumeFire10(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 event,v3 background){
    float age=event.b.w;
    float part=sat(age/fmaxf(.01f,event.info.w));
    int kind=int(event.info.z+.25f);
    bool vent=kind==8,gun=kind==3||kind==6;
    v3 push=unit(from4(event.b));
    float rad=fmaxf(2.f,event.a.w);
    float grow=1.f-expf(-age*(gun?6.f:8.f));
    float strength=event.rgbGain.w;
    float scale=vent?rad:rad*(.261f+grow*.871f+.62f*part);
    v3 direction=gun?unit(push*.29f+v3(.12f,-.21f,.971f)):push;
    if(kind==5)direction=unit(v3(-.14f,-.27f,1.f));
    if(kind==4)direction=unit(v3(-.2f,-1.f,.22f));
    if(vent)direction=unit(push);
    v3 origin=from4(event.a);
    v3 axis=direction*scale*(vent?1.07f:.79f*grow);
    v3 lift=v3(.03f,-.1f,.45f)*scale*(vent?1.f:part);
    v3 eyeLocal=eye-origin;
    v3 v=axis+lift-eyeLocal;
    float mid=dot(ray,v);
    v3 dv=v-mid*ray;
    float diameter=vent?scale*2.65f:scale*2.37f;
    float spacing=diameter*diameter-dot(dv,dv);
    if(spacing<=0 || mid+diameter<0)return background;
    float halfChord=sqrtf(spacing),nearT=fmaxf(.1f,mid-halfChord),farT=fminf(limit,mid+halfChord);
    v3 c=background;
    if(limit<1.e5f){
        v3 w=eyeLocal+limit*ray;
        float falloff=sat(1.f-magnitude(w)/fmaxf(rad*2.11f,scale*1.76f));
        float incident=(vent?.09f:1.75f*expf(-part*4.9f))*strength;
        if(int(event.info.x+.25f)==6)incident*=smooth(0.f,.93f,spacing/(diameter*diameter));
        c+=v3(1.1f,.254f,.052f)*falloff*falloff*incident;
    }
    if(farT<=nearT)return c;
    int count=u.plan.y>2?30:24;
    float step=(farT-nearT)/count;
    v3 local=(eyeLocal+ray*nearT-axis-lift)/scale;
    v3 delta=ray*(step/scale);
    float jitter=.34f+.32f*random01(unsigned(u.plan.x*32839u)+unsigned(event.info.x*4721.f));
    local+=delta*jitter;
    v3 emission=v3(0.f);
    float trans=1.f;
    float seed=event.info.x*.93821f;
    float early=vent?.026f:expf(-age*2.57f);
    #pragma unroll 1
    for(int k=0;k<count;k++,local+=delta){
        float h=dot(local,direction);
        v3 coord=local-direction*h*(vent?.59f:.36f);
        float dst=magnitude(coord);
        if(dst>=1.48f)continue;
        v3 cloud=coord+v3(seed,3.f*seed+4.9f,-age*.38f);
        float n=plumeNoise10(cloud,age);
        float core=(1.03f-dst)+1.4f*(n-.5f);
        float density=smooth(.04f,.59f,core);
        if(density<.001f)continue;
        float fade=vent?.85f:1.f-smooth(.7f,1.f,part);
        float extinction=density*(4.32f+5.52f*n)*strength*fade;
        float absorb=1.f-expf(-extinction*(step/scale));
        float lambert=sat(.51f+.42f*dot(coord,u.sun.d));
        v3 smoke=mix(v3(.003f,.004f,.005f),v3(.097f,.109f,.133f),lambert*(.29f+.71f*(1.f-density)));
        float flame=core+.59f*early-.517f*part-.16f*h-.18f;
        if(vent)flame=core-.46f-.452f*h-.2f*part;
        float heat=smooth(.39f,1.08f,flame);
        v3 glow=mix(v3(1.1f,.089f,.009f),v3(1.04f,.49f,.108f),heat);
        glow=mix(glow,v3(1,.86f,.61f),smooth(.76f,1.f,heat));
        float light=vent?(1.8f*heat*heat):(15.f*early+3.3f)*(1.f-.804f*part)*heat*heat;
        emission+=trans*absorb*(smoke+glow*light);
        trans*=1.f-absorb;
        if(trans<.005f)break;
    }
    return c*trans+emission;
}
__device__ inline v3 contact10(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,v3 bg){
    float a=u.stamp.y-672.0505f;
    if(a<0.f||a>=14.9f)return bg;
    v3 pos=from4(e.a),n=from4(e.b),w=eye-pos;
    float dist=-dot(ray,w);
    if(dist<0.f || dist>limit+32.f)return bg;
    v3 nearT=w+dist*ray;
    if(dot(nearT,nearT)>29.f*29.f)return bg;
    v3 tangent=unit(cross(n,v3(0,0,1)));
    v3 bit=cross(n,tangent);
    v3 c=bg;
    float fade=smooth(.04f,1.9f,a)*(1.f-smooth(8.f,14.9f,a));
    v3 vapour=pos+n*fminf(8.7f,.69f*a)+bit*(.017f*a*a)-tangent*(.28f*a);
    float d0=dot(vapour-eye,ray);
    v3 q=eye+ray*d0-vapour;
    float f=grain(q*.8f+v3(0,.29f*a,-.14f*a));
    float haze=expf(-dot(q,q)/sq(1.34f+.77f*a));
    if(d0<=limit+1.f)c=mix(c,v3(.158f,.129f,.114f)*(.51f+.91f*f),fade*.64f*haze*(.49f+.71f*f));
    float pulse=smooth(0.f,.44f,a)*(1.f-smooth(1.9f,5.641f,a));
    v3 dab=eye+ray*fminf(dist,limit)-pos;
    float spill=expf(-dot(dab,dab)*.115f);
    c+=v3(1.0f,.586f,.215f)*pulse*(1.57f*spill+.29f*spill*spill);
    // The projected embers now come from the simulated contact.
    return c;
}
// Combustion around the torn S2 hoist. Coordinates in metres relative to
// Cast10's socket, in the moving carrier basis. The cable runs behind the
// lift are exposed, but the centre and the forward half have no fuel.
__device__ inline v3 stack20(const Scope10 &u,Pose carrier,v3 eye,v3 ray,float limit,
                      Event10 e,v3 bg,uint2 xy,cudaTextureObject_t atlas){
    float age=e.b.w;
    float live=e.rgbGain.w*smooth(1.857f,2.079f,age)*(1.f-smooth(4.25f,8.75f,age));
    if(live<.001f)return bg;
    v3 ex=v3(carrier.a.x,carrier.b.x,carrier.c.x);
    v3 ey=v3(carrier.a.y,carrier.b.y,carrier.c.y);
    v3 ez=v3(carrier.a.z,carrier.b.z,carrier.c.z);
    v3 p=project(eye-from4(e.a),ex,ey,ez),w=project(ray,ex,ey,ez);
    float2 hit;
    if(!slab(p,w,v3(-51.f,-9.f,-21.f),v3(30.f,37.f,46.f),limit,hit))return bg;
    // The first opaque face caps the integration, including metal inside the hoist.
    // Fix the sample positions to the entrance of the volume. A moving
    // girder behind the fire can shorten only the last interval in front of it.
    float travel=hit.y-hit.x;
    float stride=u.plan.y>2?.7042f:.941f;
    unsigned steps=unsigned(1.f+travel/stride);
    float jitter=.053f+.894f*random01(xy.x+xy.y*u.dim.x+398921u*unsigned(u.randoms.z)+811u);
    v3 first=p+w*hit.x;
    v3 color=v3(0.f);
    float tr=1.f;
    float t=age-1.853f;
    float gust=1.f+.17f*sinf(8.7f*t)+.08f*sinf(14.71f*t+.3f);
    float pulse=.14f*sinf(9.31f*t),leak=.19f*sinf(13.13f*t+.29f);
    #pragma unroll 1
    for(unsigned k=0;k<steps;k++){
        float flown=stride*float(k);
        float ds=fminf(stride,travel-flown);
        if(ds<=0.f)break;
        v3 q=first+w*(flown+jitter*ds);
        // Below the coaming flames rise along the cable trunks. Only above
        // the break do they catch the crosswind that carries the main column.
        float lift=smooth(-3.f,31.f,q.z);
        v3 v=q+v3(fmaxf(0.f,q.z+5.f)*(.084f+.346f*lift),lift*3.1f,0.f);
        // Keep the outer support soft even when a gust stretches a tip.
        if(dot(v,v)>2450.f||v.x>25.f||v.x< -26.f||v.y< -4.f||v.y>34.f)continue;
        v3 parcel=v*v3(.145f,.163f,.077f)+v3(.43f*t,-.14f*t,-3.22f*t);
        float4 roll=billow::micro(atlas,parcel);
        float4 fold=billow::micro(atlas,parcel*2.25f+from4(roll)*.78f);
        float4 tip=billow::micro(atlas,parcel*5.61f+from4(fold)*1.12f);
        float4 mist=billow::micro(atlas,parcel*10.79f+from4(tip)*.83f);
        v3 a=v+(from4(roll)*5.16f+from4(fold)*2.72f+from4(tip)*1.35f+from4(mist)*.78f)*(.82f+.94f*lift);
        v3 l=(a-v3(-10.4f,14.f,1.f))*v3(.147f,.183f,.047f);
        v3 m=(a-v3(1.f,17.f,7.f))*v3(.128f,.131f,.036f);
        v3 r=(a-v3(12.6f,11.8f,1.f))*v3(.175f,.17f,.051f);
        float fuel=fmaxf(1.14f+leak-dot(l,l)+.21f*roll.x,fmaxf(1.03f+pulse-dot(m,m)+.18f*fold.y,1.04f-.57f*leak-dot(r,r)+.23f*roll.z));
        float rag=.74f*roll.w+.68f*fold.w+.48f*tip.w+.29f*mist.w;
        float mixIn=fuel+rag-.23f*lift;
        float body=smooth(-.46f,.58f,mixIn);
        if(body<.0005f)continue;
        float hot=smooth(.014f,1.39f,mixIn+.29f*tip.y-.23f*mist.x);
        float heat=hot*hot;
        float fuelBed=smooth(-20.9f,-13.8f,q.z);
        float fade=(1.f-smooth(1850.f,2430.f,dot(v,v)))*(1.f-smooth(37.f,45.f,q.z));
        fade*=smooth(-26.f,-20.f,v.x)*(1.f-smooth(21.f,25.f,v.x));
        fade*=smooth(-4.f,2.f,v.y)*(1.f-smooth(27.f,34.f,v.y));
        float density=body*fuelBed*(.078f+.143f*hot)*fade;
        float alpha=1.f-expf(-density*ds*live);
        v3 flame=mix(v3(1.f,.049f,.006f),v3(1.f,.251f,.064f),heat);
        flame=mix(flame,v3(1.f,.611f,.31f),smooth(.84f,1.f,hot));
        v3 soot=v3(.031f,.033f,.042f)*(.76f+.59f*roll.w+.36f*mist.x);
        color+=tr*alpha*(soot+flame*(4.92f*gust*heat));
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}

// Continuous fire and advected soot. The curved centreline is reconstructed
// from pose history on the host. Distort it in a co-moving parcel frame.
__device__ inline v3 column10(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,
                       v3 bg,uint2 xy,cudaTextureObject_t atlas){
    v3 o=eye-from4(e.a);
    float span=magnitude(from4(e.b));
    v3 axis=from4(e.b)/span;
    int id=int(e.info.x+.25f);
    bool inner=id==120,bay=id==20,fan=id==22;
    float vented=id==43?smooth(1.922f,2.148f,e.b.w):0.f;
    bool magazines=id>=340&&id<=342;
    bool picket=id==6,vent=id==25||id==32,spent=id==130||id==131;
    v3 right=unit(cross(axis,inner?v3(1,0,0):v3(0,1,0)));
    v3 top=cross(right,axis);
    v3 p=project(o,right,top,axis),w=project(ray,right,top,axis);
    v3 arc(dot(from4(e.rgbGain),right),dot(from4(e.rgbGain),top),0.f);
    float r0=e.a.w,r1=e.info.w;
    float age=e.b.w,seed=e.info.x;
    float duration=e.info.y;
    v3 phase=seed*v3(.1731f,.4237f,.7021f);
    phase=(phase-v3(floorf(phase.x),floorf(phase.y),floorf(phase.z)))*31.f;
    float flicker=.86f+.12f*sinf(age*7.23f+seed)+.08f*cosf(age*14.23f-seed*.87f);
    // The local soot patch follows the same socket as the flame. Keep it
    // off the sea surface once the opening reaches the waterline.
    if(!spent&&limit<1.e5f&&eye.z+ray.z*limit>4.f){
        v3 v=(o+ray*limit)/r0;
        float d2=dot(v,v);
        if(d2<21.f){
            v3 zone=v;
            if(bay)zone=(zone+v3(.88f,0.f,-.46f))*v3(.61f,1.f,.89f);
            float4 soot=billow::micro(atlas,v*1.72f+phase);
            float4 fleck=billow::micro(atlas,v*6.37f+from4(soot)*1.28f);
            float stain=1.f-smooth(.49f,2.38f,magnitude(zone)+.77f*soot.w+.48f*fleck.z);
            float shade=stain*(1.f-smooth(14.f,21.f,d2))*e.rgbGain.w;
            if(id==43)shade*=1.f-.87f*vented;
            bg=bg*(v3(1.f)-sat(shade)*v3(.86f,.91f,.93f));
            float reflection=sq(sat(1.f-sqrtf(d2)/(inner?2.67f:2.43f)))*e.rgbGain.w*flicker;
            if(id==43)reflection*=1.f-vented;
            // The unbroken lower race shields the socket from the
            // first wash of fire. Ease back into the ordinary wake.
            if(id==14)reflection*=.38f+.62f*smooth(2.21f,5.94f,age);
            if(vent||picket){
                // Surface-locked spall, irregular oxide edge and a cooling lip.
                v3 face=v*v3(.78f,1.f,1.f);
                float bevel=magnitude(face)+.45f*soot.x+.53f*fleck.y;
                float rim=expf(-sq((bevel-.77f)*4.84f));
                float temp=fmaxf(0.f,.51f+.5f*fleck.w+.32f*soot.w)*expf(-age*(picket?.74f:.55f));
                bg*=1.f-.93f*shade*(1.f-smooth(.22f,.84f,bevel));
                bg+=v3(3.9f,.51f,.037f)*rim*temp*shade*flicker;
                reflection*=temp;
            }
            if(id==43||id==14||id==340||id==341){
                // The cavity stays bright, the thin outer lip cools quickly.
                reflection*=.326f+.688f*expf(-2.41f*d2);
                // Oxide flakes along the internal ring catch light from below.
                float openFace=magnitude(v)+.23f*soot.w+.22f*fleck.y;
                float gleam=expf(-sq((openFace-.79f)*5.84f));
                float glow=smooth(.22f,.69f,fleck.x+.38f*soot.w+.16f);
                float cooling=expf(-.51f*fmaxf(0.f,age-1.6f));
                bg+=v3(2.6f,.87f,.21f)*gleam*glow*shade*flicker*cooling;
                bg+=v3(1.f,.343f,.094f)*reflection*(.21f+fminf(.48f,3.64f*lum(bg)));
            }else bg+=v3(1.f,.190f,.025f)*reflection*(.24f+fminf(.52f,3.8f*lum(bg)));
        }
    }
    float pad=1.69f*r1;
    float2 hit;
    v3 lo(fminf(1.16f*arc.x,0.f)-pad,fminf(1.16f*arc.y,0.f)-pad,-.81f*r0);
    v3 hi(fmaxf(1.16f*arc.x,0.f)+pad,fmaxf(1.16f*arc.y,0.f)+pad,span);
    if(!slab(p,w,lo,hi,limit,hit))return bg;
    float px=r0*u.camera.focal/fmaxf(1.f,(hit.x+hit.y)*.5f);
    if(px<.24f)return bg;
    float detail=smooth(2.f,23.f,px);
    float closeup=smooth(32.f,112.f,px);
    unsigned maxSteps=unsigned(blend(15.f,u.plan.y>2?49.f:37.f,detail)+37.f*closeup);
    float budget=(.54f*r0+.097f*r1)*(1.f-.57f*closeup);
    unsigned desired=unsigned((hit.y-hit.x)*(1.47f+1.48f*detail)/budget+1.f);
    unsigned steps=desired<7u?7u:(desired>maxSteps?maxSteps:desired);
    float ds=(hit.y-hit.x)/float(steps);
    float jitter=.08f+.84f*random01(xy.y*u.dim.x+xy.x+398921u*unsigned(u.randoms.z)+unsigned(id)*2153u);
    float dist=hit.x+jitter*ds;
    v3 q=p+w*dist;
    float tr=1.f;
    v3 color;
    #pragma unroll 1
    for(unsigned k=0;k<steps;k++,dist+=ds,q+=w*ds){
        float z=eye.z+ray.z*dist;
        if(z<0.f)continue;
        float s=sat(q.z/span);
        v3 local=v3(q.x,q.y,0.f)-arc*(4.f*s*(1.f-s)*(1.78f-1.56f*s));
        float r=blend(r0,r1,s*(1.39f-.39f*s));
        if(dot(local,local)>2.85f*r*r)continue;
        v3 uv=local/r;
        float elapsed=duration*(s+.23f*s*(1.f-s)/(.182f+s));
        float born=age-elapsed;
        // Bound the axial gradient at the source. Tilt the eddies through
        // the flow, avoiding sheets when the lens crosses the release plane.
        float inlet=fminf(0.f,q.z/r0);
        float4 roll=billow::micro(atlas,v3(.3f*born+.53f*uv.x,-.45f*born+.53f*uv.y,1.42f*born-inlet)+zxy(phase));
        uv+=(.078f+.34f*s)*v3(roll.x,roll.y,0.f);
        float rate=magazines?(id==342?12.61f:9.51f):spent?10.2f:picket?10.7f:vent?7.2f:inner?8.3f:3.58f;
        float advect=-born*rate+1.55f*inlet+.73f*roll.z+.27f*uv.x-.43f*uv.y;
        v3 parcel=v3(uv.x*1.73f,uv.y*1.73f,advect)+phase;
        float4 large=billow::micro(atlas,parcel);
        float4 mid=billow::micro(atlas,zxy(parcel)*2.35f+from4(large)*1.31f);
        float4 grit=billow::micro(atlas,yzx(parcel)*5.79f+from4(mid)*1.08f);
        float4 fine=billow::micro(atlas,parcel*12.69f+zxy(from4(grit))*1.36f);
        uv.x+=(.37f+.24f*s)*large.x+.24f*mid.x+.115f*grit.y+.062f*fine.z;
        uv.y+=(.37f+.24f*s)*large.y+.24f*mid.y+.115f*grit.z+.062f*fine.y;
        if(magazines){
            float eddy=.41f+.11f*roll.z;
            uv.x+=eddy*(mid.z-.48f*grit.y+.27f*fine.w);
            uv.y+=eddy*(large.x+.53f*roll.y-.66f*grit.x);
        }
        float radial=dot(uv,uv);
        float rag=.26f*roll.w+.69f*large.z+.43f*mid.z+.31f*grit.x+.18f*fine.w;
        float coverage=sat((.69f+rag-radial)*1.61f);
        if(coverage<.001f)continue;
        float taper=smooth(-.8f,.17f,q.z/r0)*(1.f-smooth(.57f,1.f,s));
        float soot=coverage*taper*(1.f-.48f*s)*(.97f+.58f*large.w+.48f*mid.w+.23f*grit.w);
        if(id==43)soot*=1.f-vented*(.973f-.918f*smooth(.53f,2.69f,q.z/r0));
        if(id==14)soot*=.64f+.36f*smooth(2.84f,5.94f,age);
        if(magazines)soot*=(id==342?.90f:1.43f)+.67f*s;
        if(picket)soot*=1.92f+1.64f*s;
        if(bay)soot*=1.f-.58f*smooth(.54f,1.82f,age)+1.55f*smooth(8.f,16.f,age);
        float alpha=1.f-expf(-fmaxf(0.f,soot)*2.21f*e.rgbGain.w*ds/r*smooth(0.f,7.f,z));
        float level=sat(.51f+.38f*(right.z*uv.x+top.z*uv.y)+.21f*grit.x+.16f*s-.29f*coverage);
        v3 pigment=mix(v3(.004f,.005f,.007f),v3(.151f,.165f,.194f),level*level);
        if(spent)pigment=mix(v3(.073f,.062f,.054f),v3(.45f,.439f,.401f),level);
        float burn=elapsed/(picket||vent?.39f:inner?.41f:bay?.56f:fan?.68f:1.13f);
        float heat=smooth(.07f,1.22f,1.02f-.92f*burn+.71f*rag+.29f*mid.y+.24f*fine.z+.23f*grit.w-.84f*radial);
        if(id==43){
            // Short relight as fuel catches on the broken hoist.
            float lick=.906f*expf(-sq((age-1.927f)*6.13f));
            heat*=expf(-elapsed*5.48f)*(.126f+lick)*(1.f-.98f*vented*vented);
        }
        if(magazines){
            // Short hot lobes from exposed fuel. Oxygen runs out rapidly in
            // this space. Successive gusts merge in a single cooler wake.
            float lick=id==342?.83f:.51f;
            float pressure=expf(-elapsed*(id==342?2.54f:4.83f));
            float supply=.78f+.16f*sinf(8.81f*born+seed)+.12f*mid.x+.25f*roll.z;
            float mixIn=smooth(.082f,.74f,rag+.51f-.31f*radial+.34f*fine.y);
            heat*=fminf(1.09f,pressure*lick*(.46f+.93f*mixIn)*supply+.078f);
            heat*=1.f-.61f*smooth(.75f,5.74f,age);
        }
        if(id==14){
            float after=1.f-smooth(1.44f,1.84f,age);
            float release=smooth(2.84f,5.94f,age);
            heat*=blend(expf(-2.48f*elapsed)*(.064f+.811f*after),1.f,release);
        }
        if(spent)heat=0.f;
        if(picket||vent)heat*=expf(-age*(picket?.282f:.253f));
        if(bay)heat*=(.78f+.13f*smooth(.71f,2.1f,age))*(1.f-.34f*smooth(.64f,1.38f,age));
        v3 flame=mix(v3(1.27f,.062f,.007f),v3(1.f,.394f,.054f),heat*heat);
        if(id==43||id==14||id==340||id==341){
            float ignition=smooth(.094f,.64f,heat);
            flame=mix(v3(.79f,.314f,.117f),v3(1.f,.426f,.091f),heat*heat)*(.28f+.72f*ignition);
        }
        flame=mix(flame,v3(1.f,.743f,.41f),smooth(.83f,1.f,heat));
        float light=(inner?1.25f:bay?2.86f:3.76f)*heat*heat*flicker;
        color+=tr*alpha*(pigment+flame*light);
        tr*=1.f-alpha;
        if(tr<.006f)break;
    }
    return bg*tr+color;
}
// Short directed blowback before the slower fire fills the opening.
// Project the finite streaks into each ray, preserving hull occlusion.
__device__ inline v3 wound10(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,v3 bg){
    bool gun=int(e.info.x+.25f)==43;
    float age=e.b.w;
    if(age<0.f||age>=(gun?.14f:.40f))return bg;
    float r=gun?9.8f:e.a.w;
    v3 pos=from4(e.a),n=gun?unit(v3(.51f,-.72f,.42f)):from4(e.b);
    v3 o=pos-eye;
    float depth=dot(o,ray);
    v3 side=o-depth*ray;
    if(depth<0.f||depth>limit+4.8f*r||dot(side,side)>36.f*r*r)return bg;
    v3 tangent=unit(cross(n,v3(0,0,1))),up=cross(n,tangent);
    float phase=age*(gun?40.f:21.5f);
    float amount=expf(-phase)*e.rgbGain.w*(1.f-smooth(3.f,5.f,phase));
    if(gun)amount*=.168f;
    unsigned seed=unsigned(e.info.x)*9827u;
    if(phase<5.f){
        float along,z;
        v3 front=pos+n*r*((gun?2.14f:1.26f)+.30f*phase);
        float dx=distanceLine10(eye,ray,pos,front,along,z)/r;
        v3 q=(eye+z*ray-pos)/r;
        float grit=grain(q*2.7f+v3(e.info.x,17.f,-phase));
        float hot=expf(-sq(dx)*(1.f+2.38f*grit))*(1.f-.7f*along);
        float spill=expf(-sq(dx)*.24f);
        float occlude=1.f-smooth(limit-.3f*r,limit+1.67f*r,z);
        v3 flash=mix(v3(1.f,.26f,.027f),v3(1.f,.741f,.417f),sat(1.97f*hot));
        bg+=flash*(10.f*hot+.46f*spill)*amount*occlude;
        float dist=magnitude(o-ray*limit)/r;
        bg+=v3(2.11f,.54f,.122f)*sq(sat(1.f-dist/3.67f))*amount;
    }
    float d=magnitude(o);
    float life=1.f-smooth(gun?.085f:.146f,gun?.14f:.40f,age);
    #pragma unroll 1
    for(unsigned i=0;i<17u;i++){
        unsigned key=seed+i*1877u;
        float speed=random01(key+8817u),sideways=random01(key+5321u);
        float phi=random01(key+71u)*6.283185f;
        float dt=age+(gun?.042f:.006f)-.018f*random01(key+229u);
        if(dt<0.f)continue;
        v3 radial=tangent*cosf(phi)+up*sinf(phi);
        v3 axis=unit(n*(1.36f-sideways)+radial*(.51f+.77f*sideways));
        v3 vel=axis*r*(7.f+speed*14.f);
        v3 head=pos+radial*r*(.1f+.49f*sideways)+vel*(dt/(1.f+1.66f*dt))-v3(0,0,5.f)*dt*dt;
        float along,z;
        float sep=distanceLine10(eye,ray,head-vel*(.029f-.013f*speed),head,along,z);
        float width=fmaxf(r*(.016f+.027f*sideways),.62f*d/u.camera.focal);
        if(sep>width*3.f||z>limit+.11f*r||z<0.f)continue;
        float glow=expf(-sq(sep/width))*life*expf(-dt*5.f)*e.rgbGain.w;
        bg+=v3(1.f,.386f,.083f)*glow*(.8f+4.1f*along);
    }
    return bg;
}
// S2 opens along its raised ring. Project into the same tilted race as
// the condensation front, then trace the split flow in metres.
__device__ inline v3 raceCloud10(const Scope10 &u,v3 eye,v3 ray,float limit,
                          v3 origin,float age,float gain,v3 bg,uint2 xy,cudaTextureObject_t blast){
    float t=age-.096f;
    if(t<=0.f||gain<=.0001f)return bg;
    v3 z=unit(v3(.099f,.064f,.993f));
    v3 y=unit(cross(z,v3(1.f,0.f,0.f)));
    v3 x=cross(y,z);
    v3 p=project(eye-origin,x,y,z),w=project(ray,x,y,z);
    float spread=1.f-expf(-4.2f*t);
    float rise=1.f-expf(-2.41f*t);
    float extent=23.f+44.f*spread;
    float height=17.f+182.f*rise;
    float2 hit;
    if(!slab(p,w,v3(-extent-46.f*spread,-extent-13.f*spread,-21.f),v3(extent,extent,height),limit,hit))return bg;
    float phase=sat(t/2.48f);
    float first=1.f-smooth(.154f,.342f,t);
    float jet=1.f-smooth(.314f,.912f,t);
    float coal=smooth(.34f,.876f,t);
    float sail=46.f*smooth(.21f,1.12f,t);
    float drift=24.f*smooth(.211f,1.44f,t);
    float stretch=31.4f+21.4f*smooth(.121f,.448f,t);
    float tail=smooth(.512f,.694f,t)*(1.f-smooth(.81f,1.36f,t));
    float scatter=random01(xy.x+xy.y*u.dim.x+317u);
    float jitter=(u.randoms.z+.172f+.656f*scatter)/float(u.plan.y);
    jitter-=floorf(jitter);
    unsigned steps=boundSteps(unsigned((hit.y-hit.x)*.477f+1.f),u.plan.y>2?62u:45u);
    float ds=(hit.y-hit.x)/float(steps);
    v3 q=p+w*(hit.x+jitter*ds);
    float tr=1.f;
    v3 color(0.f);
    #pragma unroll 1
    for(unsigned i=0u;i<steps;i++,q+=w*ds){
        float open=smooth(1.7f,75.f,q.z);
        float flare=.716f+.19f*open+.134f*coal;
        v3 v=v3(q.x+sail*open,q.y+drift*open,q.z-4.f);
        float rho=dot(v,v)-v.z*v.z;
        if(rho>sq(70.f*flare))continue;
        v3 slip=v*v3(.064f,.078f,.033f)+v3(3.13f,4.76f,13.43f-4.91f*t);
        float4 roll=billow::micro(blast,slip);
        float4 tooth=billow::micro(blast,zxy(slip)*2.39f+.82f*from4(roll));
        // Curl the rim into the shear layer. The entrained gas carries
        // folds of unburnt material up through the bright central jet.
        v3 folded=v+(from4(roll)+.52f*from4(tooth))*v3(5.1f,5.6f,12.7f)*spread;
        v3 site=v3(folded.x/(42.f*flare),folded.y/(43.f*flare),folded.z/stretch);
        float4 gas=billow::material(blast,site,phase,1u,43u);
        if(gas.x<.0004f)continue;
        float4 veil=billow::micro(blast,yzx(slip)*6.79f+1.23f*from4(tooth));
        float fuel=.546f+.363f*gas.y+.703f*roll.y+.471f*tooth.z+.406f*veil.w-1.26f*(gas.w-.50f);
        float burn=smooth(.569f,1.054f,fuel+first*.23f);
        float flash=first*burn*(1.f-.63f*open);
        float hot=jet*burn+tail*.448f*smooth(.868f,1.37f,fuel);
        float fleck=smooth(.38f,.97f,fuel+.14f*gas.y);
        float fade=smooth(-21.f,-6.f,q.z)*(1.f-smooth(height-19.f,height,q.z));
        fade*=1.f-smooth(sq(57.f*flare),sq(70.f*flare),rho);
        float density=gas.x*(.151f-.087f*coal+.041f*hot)*(.784f+.505f*fleck)*gain*fade;
        float alpha=1.f-expf(-density*ds);
        float light=gas.z*(.6f+.41f*gas.w);
        v3 soot=mix(v3(.0099f,.0098f,.0104f),v3(.128f,.135f,.154f),light*light);
        // Dim soot below ignition. Keep a warm scattering term from the
        // gas behind it rather than tinting cold smoke saturated red.
        float excitation=smooth(.115f,.807f,hot);
        v3 amber=mix(v3(.79f,.286f,.099f),v3(1.05f,.355f,.105f),hot*hot);
        v3 flame=mix(amber,v3(1.f,.71f,.49f),flash*hot);
        float energy=(1.67f+3.26f*gas.y+4.35f*first)*hot*hot*(.231f+.769f*excitation)+1.02f*flash*flash;
        color+=tr*alpha*(soot+flame*energy);
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}
// Crown A. Coordinates below are metres about the hoist. The recorded
// side hit and the vent on the roof are separate mouths of one event.
__device__ inline v3 crownExit10(const Scope10 &u,v3 p,v3 w,float limit,float age,float gain,
                          v3 bg,float jitter,cudaTextureObject_t blast){
    if(age<=0.f||age>=.906f)return bg;
    v3 lip=v3(-29.709f,57.638f,2.847f);
    v3 a=unit(v3(-.937f,.355f,.038f));
    v3 b=unit(cross(v3(0.f,0.f,1.f),a)),c=cross(a,b);
    v3 o=project(p-lip,a,b,c),d=project(w,a,b,c);
    float flare=smooth(.101f,.308f,age);
    float run=1.f-expf(-6.48f*age);
    float lengthX=10.f+108.f*run;
    float2 hit;
    if(!slab(o,d,v3(-9.f,-26.f,-16.f),v3(lengthX,26.f,29.f),limit,hit))return bg;
    float brief=expf(-19.f*age);
    float phase=.013f+age*.388f;
    float heat=smooth(.0f,.025f,age)*(1.f-smooth(.334f,.871f,age));
    float haze=smooth(.311f,.713f,age);
    float power=(2.12f+3.49f*flare+2.48f*brief)*heat;
    float density=gain*(1.f-smooth(.607f,.903f,age));
    unsigned steps=boundSteps(unsigned((hit.y-hit.x)*.89f+1.f),u.plan.y>2?47u:34u);
    float ds=(hit.y-hit.x)/float(steps);
    v3 q=o+d*(hit.x+jitter*ds);
    float tr=1.f;
    v3 color(0.f);
    #pragma unroll 1
    for(unsigned i=0u;i<steps;i++,q+=d*ds){
        float tail=smooth(0.f,91.f,q.x);
        v3 v=q-v3(0.f,3.8f*tail,haze*tail*7.f);
        // A fork in the lateral shell, splitting the turbulent core
        // into one hot ribbon and a thinner streak above it.
        float split=(1.61f+6.6f*tail)*flare*(1.f-.34f*haze);
        float bow=v.z+.069f*v.y;
        v.z-=split*(2.f*smooth(-1.85f,1.85f,bow)-1.f);
        v3 uv=v3(v.x/(10.2f+34.1f*flare),v.y/(11.f+4.f*tail+4.4f*haze),v.z/(6.7f+2.48f*tail+4.7f*haze));
        float4 gas=billow::material(blast,uv,phase,0u,353u);
        if(gas.x<.0005f)continue;
        float4 strip=billow::micro(blast,v3(v.x*.063f-age*5.61f,v.y*.17f,v.z*.26f));
        float fuel=smooth(.22f,.833f,.46f+gas.y*.881f+.26f*strip.z-.26f*tail-.068f*haze);
        float mask=smooth(-9.f,1.f,v.x)*(1.f-smooth(.68f*lengthX,lengthX,v.x));
        mask*=1.f-.78f*smooth(.42f,1.f,haze)*(1.f-smooth(.16f,.56f,tail));
        mask*=1.f-smooth(14.f,23.f,fabsf(v.y));
        // The air above the fork is carried with the plume, but it no
        // longer glows like hot gas. Break up the cool outer folds.
        float lit=smooth(.031f,.571f,fuel);
        float edge=sat(.31f+.64f*strip.w+.53f*strip.x+.41f*strip.y+.18f*gas.z);
        mask*=lit+(1.f-lit)*(.077f+.49f*edge*edge);
        float alpha=1.f-expf(-.29f*gas.x*density*mask*ds);
        v3 flame=mix(v3(1.11f,.087f,.022f),v3(1.f,.521f,.204f),fuel*fuel*heat);
        v3 soot=v3(.031f,.033f,.037f)*(.43f+gas.z);
        v3 scatter=v3(.053f,.026f,.014f)*edge*(1.f-lit);
        color+=tr*alpha*(soot+power*(flame*(.091f*lit+.91f*fuel*fuel)+scatter));
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}
__device__ inline v3 crownCloud10(const Scope10 &u,v3 p,v3 w,float limit,float age,float gain,
                           v3 bg,float jitter,cudaTextureObject_t blast){
    float t=age-.073f;
    if(t<=0.f)return bg;
    float grow=1.f-expf(-4.64f*t);
    float height=33.f+216.f*(1.f-expf(-2.39f*t));
    // Fit to the rising incandescent centre in the original Crown A
    // volume. Its source clock is 2.622 frames after contact.
    float d=fmaxf(0.f,age*24.f-2.62233f);
    float hotZ=43.5032f+1.53382f*d+13.8918f*(1.f-expf(-.19f*d))+25.2868f*(1.f-expf(-.12f*d));
    float warm=smooth(.018f,.100f,t)*(1.f-smooth(.616f,1.287f,t));
    float along=6.417f+.961f*d;
    float across=16.1f+.093f*d;
    float width=29.f+82.f*grow;
    float2 hit;
    if(!slab(p,w,v3(-width-53.f*grow,-width,-8.f),v3(width,width+24.f,height),limit,hit))return bg;
    float phase=sat(.049f*(1.f-expf(-11.f*t))+.337f*t);
    float first=1.f-smooth(.144f,.426f,t);
    float jet=1.f-smooth(.384f,1.257f,t);
    float tail=smooth(.5f,.88f,t)*(1.f-smooth(1.085f,1.51f,t));
    float spent=smooth(.394f,1.23f,t);
    float rise=34.f+21.5f*smooth(.11f,.52f,t);
    float reach=smooth(.02f,.36f,t);
    float coal=smooth(.693f,1.076f,t)*(1.f-smooth(1.462f,1.839f,t));
    float low=1.f-smooth(.83f,1.292f,t);
    float radius=13.13f+11.64f*reach;
    float entrain=smooth(.123f,.531f,t);
    float drift=smooth(.59f,1.66f,t);
    float opacity=gain*(1.f-.57f*smooth(1.341f,2.041f,t))*(1.f-smooth(1.925f,2.52f,t));
    unsigned steps=boundSteps(unsigned((hit.y-hit.x)*.367f+1.f),u.plan.y>2?68u:48u);
    float ds=(hit.y-hit.x)/float(steps);
    v3 q=p+w*(hit.x+jitter*ds);
    float tr=1.f;
    v3 color(0.f);
    #pragma unroll 1
    for(unsigned i=0u;i<steps;i++,q+=w*ds){
        float open=smooth(15.f,119.f,q.z);
        float flare=.69f+.199f*open+.44f*spent;
        float off=.32f+.68f*smooth(12.f,hotZ,q.z);
        v3 v=q+v3(along*off,-across*off,-17.f);
        float rho=v.x*v.x+v.y*v.y;
        if(rho>sq(80.f*flare))continue;
        v3 slip=v*v3(.058f,.047f,.0235f)+v3(7.31f,8.07f,14.61f-3.98f*t);
        float4 roll=billow::micro(blast,slip);
        float4 tooth=billow::micro(blast,zxy(slip)*2.39f+.82f*from4(roll));
        v3 folded=v+(from4(roll)+.52f*from4(tooth))*v3(14.7f,12.76f,16.9f)*(.26f+.74f*grow);
        v3 site=v3(folded.x/(51.f*flare),folded.y/(46.f*flare),folded.z/rise);
        float4 gas=billow::material(blast,site,phase,1u,143u);
        // Keep feeding the rising channel while the side streams curl
        // back over it. The high tips fragment along cold entrained air.
        float tip=(q.z-hotZ+18.26f*roll.y+12.7f*tooth.z)/(22.f+35.5f*reach);
        float4 veil=billow::micro(blast,yzx(slip)*6.79f+1.23f*from4(tooth));
        float peel=veil.x-.84f*tooth.z+.58f*roll.x;
        v3 plume=v3(folded.x/radius,folded.y/(radius*.754f),tip);
        plume+=v3(tooth.y,-veil.w,peel)*.224f;
        float column=warm*(1.f-smooth(.094f,1.59f,dot(plume,plume)+.327f*peel));
        // Opaque ropes of fuel roll over and intermittently part around
        // the updraft. As the jet decays only these dark folds remain.
        v3 curl=folded*v3(.017f,.016f,.011f);
        curl.z-=.36f+.48f*entrain+.46f*drift;
        float fume=smooth(.15f,.87f,.18f+.91f*roll.z+.78f*tooth.x+.39f*veil.w);
        float fringe=smooth(.07f,.39f,dot(curl,curl));
        float rollup=entrain*(1.f-smooth(.20f,1.41f,dot(curl,curl)))*fume*(.26f+.74f*fringe);
        // Shelter a short-lived flame under the airborne plates. Its
        // upper end is swept away before the fuel at the socket dies.
        v3 swept=q+(folded-v)+v3(4.f*low-5.f,4.7f,-31.f-24.f*low);
        swept+=v3(3.43f*veil.z,4.47f*tooth.w,7.44f*peel);
        swept=swept*v3(.058f,.067f,.028f);
        float wick=coal*(1.f-smooth(.11f,1.36f,dot(swept,swept)));
        if(gas.x+column+rollup+wick<.0004f)continue;
        float fuel=.626f+.36f*gas.y+.65f*roll.y+.51f*tooth.z+.38f*veil.w-1.11f*(gas.w-.5f);
        float burn=smooth(.519f,1.09f,fuel+first*.167f);
        float hot=jet*burn+tail*.421f*smooth(.795f,1.36f,fuel);
        float torch=smooth(.028f,.82f,column*(1.f+.612f*veil.x+.684f*tooth.w));
        float fire=smooth(.054f,.92f,wick*(.976f+.64f*roll.y+.47f*veil.w));
        hot=fmaxf(hot*smooth(.003f,.139f,gas.x),torch);
        hot=fmaxf(hot,.716f*fire);
        float cool=1.f-.81f*rollup;
        hot*=cool;
        float flash=first*fmaxf(torch,hot*(1.f-.56f*open))*cool;
        float fade=smooth(-8.f,9.f,q.z)*(1.f-smooth(height-26.f,height,q.z+11.8f*roll.w));
        fade*=1.f-smooth(sq(67.f*flare),sq(80.f*flare),rho);
        float density=(gas.x*(.119f-.032f*spent+.041f*hot)*(.88f+.56f*burn)+.131f*column+.161f*wick+(.038f+.066f*spent)*rollup)*opacity*fade;
        float alpha=1.f-expf(-density*ds);
        float light=gas.z*(.6f+.41f*gas.w)*(1.f-.58f*rollup);
        v3 soot=mix(v3(.0099f,.0109f,.0123f),v3(.138f,.146f,.158f),light*light);
        float excitation=smooth(.104f,.762f,hot);
        v3 ember=mix(v3(.83f,.263f,.116f),v3(1.06f,.317f,.109f),hot*hot);
        v3 flame=mix(ember,v3(1.f,.587f,.319f),flash*hot);
        float energy=(1.014f+1.46f*gas.y+2.09f*first)*hot*hot*(.253f+.747f*excitation)+.532f*flash*flash+(.87f*torch*torch+.39f*fire*fire)*cool*cool;
        color+=tr*alpha*(soot+flame*energy);
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}
__device__ inline v3 crown10(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,
                      v3 bg,uint2 xy,cudaTextureObject_t blast){
    // Gain ramps over the exposure straddling contact. Account for the
    // unlit fraction before the first crossing of the filmed prop.
    float age=e.b.w;
    float gain=e.rgbGain.w;
    if(age<.035514f)age-=.006153f*(1.f-gain);
    if(age<=0.f)return bg;
    // First-order AV attitude over the shot. Recover the socket from
    // the host's blend between exact entry point and turret pivot.
    v3 x=unit(v3(-.99873f,.045745f-.000145f*age,-.021319f));
    v3 y=unit(cross(v3(-.021777f-.00006f*age,-.009516f-.001427f*age,.99971f),x));
    v3 z=cross(x,y);
    v3 offset=-29.709f*x+57.638f*y+2.847f*z;
    v3 socket=from4(e.a)-offset*(1.f-smooth(.047f,.217f,e.b.w/e.info.w));
    v3 p=project(eye-socket,x,y,z),w=project(ray,x,y,z);
    float scatter=random01(xy.x+xy.y*u.dim.x+317u);
    float jitter=(u.randoms.z+.172f+.656f*scatter)/float(u.plan.y);
    jitter-=floorf(jitter);
    bool sideFirst=dot(ray,offset)>=0.f;
    if(sideFirst)bg=crownExit10(u,p,w,limit,age,gain,bg,jitter,blast);
    bg=crownCloud10(u,p,w,limit,age,gain,bg,jitter,blast);
    if(!sideFirst)bg=crownExit10(u,p,w,limit,age,gain,bg,jitter,blast);
    return bg;
}
// Fuel from the lower torn feed flashes once, behind a roll of soot. The
// cloud keeps the world velocity at release, even as the hull turns away.
__device__ inline v3 keelAsh10(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,
                        v3 bg,uint2 xy,cudaTextureObject_t blast){
    float age=e.b.w;
    v3 z=from4(e.b),x=unit(cross(v3(0.f,1.f,0.f),z)),y=cross(z,x);
    v3 p=project((eye-from4(e.a))/e.a.w,x,y,z),w=project(ray,x,y,z);
    p.x*=.91f;w.x*=.91f;
    float2 hit;
    if(!slab(p,w,billow::lower(1u),billow::upper(1u),limit/e.a.w,hit))return bg;
    float px=u.camera.focal/fmaxf(1.f,.5f*(hit.x+hit.y));
    float detail=smooth(18.f,169.f,px);
    unsigned maxSteps=unsigned(15.f+37.f*detail);
    unsigned steps=boundSteps(unsigned((hit.y-hit.x)*(6.14f+11.63f*detail)+1.f),maxSteps);
    float ds=(hit.y-hit.x)/float(steps);
    float shade=random01(xy.x+xy.y*u.dim.x+398741u*unsigned(e.info.x));
    float jitter=(u.randoms.z+.131f+.738f*shade)/float(u.plan.y);
    jitter-=floorf(jitter);
    float tr=1.f;
    v3 color(0.f);
    v3 q=p+w*(hit.x+jitter*ds);
    float live=1.f-smooth(.438f,1.554f,age);
    #pragma unroll 1
    for(unsigned i=0u;i<steps;i++,q+=w*ds){
        float4 fluid=billow::look(blast,q,e.info.w,1u,377u);
        if(fluid.x<.0004f)continue;
        float density=fluid.x*e.rgbGain.w;
        float alpha=1.f-expf(-density*ds*5.48f);
        float heat=0.f;
        if(live>.0001f&&fluid.y>.002f){
            // A strip of still-burning fuel curls under the darker roll.
            v3 drift=v3(1.47f*q.x+2.18f*age,3.8f*q.y,6.2f*q.z-3.75f*age);
            float4 fault=billow::micro(blast,drift);
            float belt=q.z+.16f*fault.z-.11f*q.x;
            float breakup=sat(.58f+.81f*fault.y+.69f*fault.w+.69f*(fluid.w-.5f));
            heat=sat(fluid.y*1.38f)*live*(1.f-smooth(.04f,.51f,belt))*(.33f+.83f*breakup);
        }
        float gloss=fluid.z*(.85f+.25f*fluid.w);
        v3 soot=mix(v3(.0202f,.0235f,.027f),v3(.152f,.171f,.184f),gloss*gloss);
        v3 flame=mix(v3(1.f,.030f,.007f),v3(1.f,.197f,.036f),heat*heat);
        color+=tr*alpha*(soot+flame*(2.62f*heat*heat));
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}
// Short hot stream anchored at an opening on one moving hull. A second,
// slower segment carries soot from the older gas parcels into the wind.
__device__ inline v3 keel10(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,
                     v3 bg,uint2 xy,cudaTextureObject_t blast){
    if(e.info.x==377.f)return keelAsh10(u,eye,ray,limit,e,bg,xy,blast);
    bool aft=e.info.x==370.f;
    float age=e.b.w;
    v3 lip=from4(e.a),tip=from4(e.rgbGain),tail=from4(e.b);
    float r=e.a.w,stretch=fminf(age,aft?2.48f:2.17f);
    float wash=sat((e.info.w-r-stretch*(aft?13.72f:13.21f))/4.8f);
    v3 old=tail-tip;
    float sootGain=smooth(.19f,.89f,age)*smooth(-52.f,0.f,lip.z);
    float gain=e.rgbGain.w;
    if(fmaxf(gain,sootGain)<.0002f)return bg;
    // Cull the whole wake before testing its two bent volumes.
    v3 rel=eye-lip;
    float along=-dot(rel,ray);
    float extent=magnitude(tail)+magnitude(tip)+2.f*e.info.w;
    if(along+extent<0.f||along-extent>limit)return bg;
    v3 offset=rel+ray*along;
    if(dot(offset,offset)>extent*extent)return bg;
    float seed=aft?3.57f:.86f;
    float young=1.f-smooth(.49f,1.58f,age);
    v3 phase=aft?v3(5.03f,8.48f,11.31f):v3(19.01f,7.36f,26.4f);
    float shade=random01(xy.x+xy.y*u.dim.x+398741u*unsigned(e.info.x));
    float jitter=(u.randoms.z+.131f+.738f*shade)/float(u.plan.y);
    jitter-=floorf(jitter);
    // Overlapping lobes exchange depth continuously in the lateral view.
    v3 ember(0.f);
    float clear=1.f;
    for(unsigned pass=0u;pass<2u;pass++){
        bool plume=pass==1u;
        if(plume&&stretch<=.551f)continue;
        v3 spine=plume?old:tip;
        float span=magnitude(spine);
        if(span<=.013f)continue;
        v3 axis=spine/span;
        v3 side=unit(cross(v3(0.f,0.f,1.f),axis));
        v3 sky=cross(axis,side);
        v3 origin=plume?lip+tip:lip;
        v3 p=project(eye-origin,side,sky,axis),w=project(ray,side,sky,axis);
        float r0=plume?(2.42f+.86f*young)*r:r;
        float width=plume?e.info.w:r*2.67f;
        v3 bend=plume?.273f*(tip-old*(.55f/(stretch-.55f))):v3(0.f,0.f,-.87f);
        float a=dot(bend,side),b=dot(bend,sky);
        float pad=1.77f*width;
        v3 low=v3(fminf(a,0.f)-pad,fminf(b,0.f)-pad,-.94f*r0);
        v3 high=v3(fmaxf(a,0.f)+pad,fmaxf(b,0.f)+pad,span+(plume?.64f:1.04f)*width);
        float2 hit;
        if(!slab(p,w,low,high,limit,hit))continue;
        float px=r*u.camera.focal/fmaxf(1.f,.5f*(hit.x+hit.y));
        if(px<.13f)continue;
        float detail=smooth(1.4f,29.f,px);
        float fidelity=1.f+detail*.874f;
        unsigned maxSteps=unsigned((plume?19.f:21.f)+(plume?32.f:44.f)*detail);
        unsigned steps=boundSteps(unsigned((hit.y-hit.x)*fidelity*(plume?2.16f:4.71f)/r+1.f),maxSteps);
        float ds=(hit.y-hit.x)/float(steps);
        float distance=hit.x+jitter*ds,tr=1.f;
        v3 q=p+w*distance,color(0.f);
        #pragma unroll 1
    for(unsigned i=0u;i<steps;i++,distance+=ds,q+=w*ds){
            float alt=eye.z+ray.z*distance;
            if(alt<0.f)continue;
            float s=sat(q.z/span);
            float curve=4.f*s*(1.f-s);
            float x=q.x-a*curve,y=q.y-b*curve;
            float radius=plume?blend(r0,width,s*(1.551f-.551f*s)):r*(1.157f+1.18f*s);
            if(x*x+y*y>sq(1.768f*radius))continue;
            float elapsed=plume?.55f+(stretch-.55f)*s*(1.442f-.442f*s):q.z/fmaxf(17.f,span/.55f);
            float born=age-elapsed;
            v3 parcel=v3(1.71f*x/radius,1.71f*y/radius,-5.56f*born)+phase;
            float4 roll=billow::micro(blast,parcel);
            float4 tooth=billow::micro(blast,zxy(parcel)*2.66f+.844f*from4(roll));
            float4 veil=billow::micro(blast,yzx(parcel)*6.37f+1.23f*from4(tooth));
            float4 fleck=billow::micro(blast,parcel*13.49f+.818f*from4(veil));
            v3 warp=.527f*from4(roll)+.324f*from4(tooth)+.178f*from4(veil)+.093f*from4(fleck);
            float twist=seed+7.13f*born;
            float twistWeight=plume?.525f:.261f;
            warp.x+=s*twistWeight*(sinf(twist)+.75f*cosf(1.68f*twist));
            warp.y+=s*twistWeight*cosf(.72f*twist+.45f*tooth.z);
            float u0=x/radius+warp.x,v0=y/radius+warp.y;
            float radial=u0*u0+v0*v0;
            float edge=.48f*roll.w+.31f*tooth.z+.224f*veil.x+.17f*fleck.w;
            float rag=.21f*roll.x+.42f*tooth.w+.36f*veil.y+.22f*fleck.x;
            float pressure=smooth(-.91f,.04f,q.z/r0);
            float coverage=sat((.721f+edge-radial)*1.61f);
            float fuel=0.f,coal=0.f,gloss=0.f;
            if(plume){
                float out=1.f-smooth(.573f,1.f,q.z/span+.103f*warp.z);
                float carry=smooth(.535f,.88f,stretch);
                coal=coverage*pressure*out*carry*sootGain*(1.55f-.69f*s);
                coal*=fmaxf(0.f,1.19f+.91f*rag+.47f*roll.z);
                if(wash>.001f){
                    // Two displaced lobes peel off the crossing jet. The
                    // outside of each roll remains darker than its centre.
                    v3 course=unit(v3(-.88f,-.2f,.43f));
                    v3 lateral=unit(cross(course,axis));
                    v3 lift=cross(lateral,course);
                    v3 d=side*x+sky*y+axis*(q.z-e.info.y*span);
                    float normal=dot(d,lateral)+4.13f*rag;
                    float delta=dot(d,lift)+3.46f*warp.z;
                    float wake=sq(normal/24.43f)+sq(delta/20.72f);
                    float aperture=1.f-smooth(.27f,1.43f,wake);
                    float edgeShell=1.f-smooth(.0f,1.1f,fabsf(wake-1.42f));
                    coal*=1.f+wash*(.22f*edgeShell-.986f*aperture);
                }
                gloss=sat(.54f+.34f*v0+.21f*tooth.y-.281f*coverage+.21f*s);
            }else{
                float along=(q.z+.39f*r*warp.z)/fmaxf(r,span);
                float out=1.f-smooth(.821f,1.26f+.71f*r/fmaxf(r,span),along);
                float growth=smooth(.02f,.521f,age);
                float lift=smooth(.09f,.95f,s);
                float melt=smooth(.01f,.53f,.427f+.65f*edge-.75f*radial+.35f*rag);
                // Short tongues ride individual packets of hot gas. The advected
                // phase gives the rim and the core different lifetimes.
                float pulse=.68f+.22f*sinf(8.412f*born+seed)+.12f*cosf(13.71f*born-3.1f*seed);
                float ripple=sinf(21.33f*born+seed+warp.z*1.41f+1.23f*roll.x);
                float breakup=.61f*tooth.w+.47f*veil.y+.62f*roll.y+.43f*ripple+.32f*fleck.z;
                float live=smooth(-.354f,.395f,breakup);
                // Denser knots briefly interrupt the stream. Stagger the
                // advancing pressure pulses across the two sides of the vent.
                float wave=23.79f*born+seed+warp.z*1.42f+.66f*tooth.x;
                float limb=sinf(wave+1.43f*u0-.88f*v0)+.41f*sinf(1.71f*wave+2.42f*v0);
                float nozzle=smooth(-.41f,.59f,limb);
                float response=(.25f+.83f*live)*(.491f+.69f*nozzle);
                response*=(1.f-.47f*young)*(1.f-.211f*smooth(1.87f,2.77f,age));
                float flame=melt*pressure*out*gain*(.638f+.53f*pulse);
                float torch=(1.f-smooth(.72f,1.32f,along+.19f*rag+.14f*warp.z))*(.791f+.26f*edge);
                float fire=flame*torch*response;
                float smoke=coverage*pressure*out*fmaxf(.001f,gain)*(.57f+.67f*lift);
                coal=((.742f+.77f*young+.43f*(1.f-nozzle))*smoke+1.56f*fire)*growth;
                fuel=sat((.841f+.41f*pulse+.26f*rag)*fire);
                gloss=sat(.49f+.38f*v0+.28f*tooth.x-.23f*coverage);
            }
            if(coal<.0004f)continue;
            float absorb=(plume?2.26f:2.86f)*coal*smooth(.0f,2.4f,alt);
            float alpha=1.f-expf(-absorb*ds/radius);
            v3 smoke=mix(v3(.0038f,.0047f,.0057f),v3(.136f,.146f,.158f),gloss*gloss);
            v3 flame=mix(v3(1.18f,.076f,.019f),v3(1.f,.427f,.123f),fuel*fuel);
            flame=mix(flame,v3(1.f,.722f,.419f),smooth(.852f,1.f,fuel));
            color+=tr*alpha*(smoke+flame*(6.11f*fuel*fuel));
            tr*=1.f-alpha;
            if(tr<.004f)break;
        }
        if(plume){
            float mixed=smooth(-width,width,dot(tail,ray));
            v3 over=color+tr*ember;
            v3 under=ember+clear*color;
            ember=mix(over,under,mixed);
            clear*=tr;
        }else{
            ember=color;
            clear=tr;
        }
    }
    return bg*clear+ember;
}
__device__ inline v3 expulsion10(const Scope10 &u,v3 eye,v3 ray,float limit,Event10 e,v3 bg,uint2 xy,cudaTextureObject_t blast){
    unsigned kind=unsigned(e.info.z+.25f);
    if(kind==16u)return bg;
    // The fold passes along the trusses, breaking fuel lines as it goes.
    if(kind==14u||kind==15u){
        float age=e.b.w;
        if(age<0.f)return bg;
        float offset=random01(unsigned(e.info.x*1737.f));
        float angle=offset*6.283185f;
        v3 across=v3(cosf(angle),sinf(angle),0.f);
        float heat=fminf(.88f,sqrtf(e.rgbGain.w*.0021f))*smooth(.0f,.039f,age);
        if(heat<.013f)return bg;
        if(kind==15u){
            float h=e.a.w;
            v3 axis=from4(e.b);
            e.a.w=h*(.34f+.13f*offset);
            e.b=with4(h*(axis*(1.59f+.37f*offset)+v3(.06f,.48f+.26f*offset,0.f)),e.b.w);
            e.rgbGain=with4(h*(across*.163f+v3(-.14f,.155f,0.f)),e.rgbGain.w);
            e.rgbGain.w=heat*1.21f;
            e.info.w=h*(.68f+.17f*offset);
            e.info.y=.86f;
            e.info.z=12.f;
            return column10(u,eye,ray,limit,e,bg,xy,blast);
        }
        float life=1.38f+.24f*offset;
        if(age>life)return bg;
        e.a.w*=.682f+.313f*offset;
        e.b=with4(across,e.b.w);
        e.info.z=5.f;
        e.info.w=life;
        e.rgbGain.w=heat*1.22f*(1.f-smooth(.71f*life,life,age));
        kind=5u;
    }
    if(kind==12u)return column10(u,eye,ray,limit,e,bg,xy,blast);
    if(kind==10u)return residue(u,eye,ray,limit,e,bg,xy,blast);
    if(kind==11u&&(e.info.x==370.f||e.info.x==371.f||e.info.x==377.f))return keel10(u,eye,ray,limit,e,bg,xy,blast);
    if(kind==11u)return wisp(u,eye,ray,limit,e,bg,xy,blast);
    if(kind==13u)return wound10(u,eye,ray,limit,e,bg);
    if(kind==9u)return contact10(u,eye,ray,limit,e,bg);
    int id=int(e.info.x+.25f);
    // Exposure samples before initial contact must not light the hull.
    if((id==43||(id>=23&&id<=33))&&e.b.w<=0.f&&e.rgbGain.w<.5f)return bg;
    if(kind==0u&&id==6&&e.b.w<.24f){
        if(u.stamp.y<559.624f)return bg;
        e.rgbGain.w*=.44f+.56f*smooth(0.f,.24f,e.b.w);
    }
    if(kind==0u&&id>=23&&id<=33){
        bool vent=id==25||id==32;
        e.a.w*=vent?1.48f:.92f+.35f*random01(unsigned(id)*8069u);
        e.b=with4(unit(v3(.24f+.61f*random01(unsigned(id)*8923u),id==24||id==28||id==32?-.86f:-.22f,-.69f-.48f*random01(unsigned(id)*823u))),e.b.w);
        bg=volumeFire10(u,eye,ray,limit,e,bg);
        return wound10(u,eye,ray,limit,e,bg);
    }
    float raceAge=e.b.w;
    v3 race=from4(e.a);
    if(kind==3u&&id==43){
        race+=v3(-37.36f,20.40f,-12.37f)*(1.f-smooth(.018f,.16f,raceAge/e.info.w));
        if(e.b.w<.14f)bg=wound10(u,eye,ray,limit,e,bg);
        // Detonation in the turret follows the short, dry entry flash.
        // Match the vent at the race, with a different moving origin for
        // the first few samples while the gas runs down the hoist.
        float lift=smooth(.092f,.19f,e.b.w);
        if(lift<=.0f)return bg;
        e.rgbGain.w*=lift;
        e.a=with4(from4(e.a)+v3(-29.8f,16.9f,-8.7f)*(1.f-smooth(.127f,.40f,e.b.w)),e.a.w);
        e.b.w-=.071f*(1.f-smooth(.18f,.76f,e.b.w));
    }
    if(kind==8u||kind<2u)return volumeFire10(u,eye,ray,limit,e,bg);
    unsigned mode=(kind==3u||kind==5u||kind==6u)?1u:0u;
    v3 d=from4(e.b);
    if(kind==4u)d=unit(v3(-.942f,.056f,-.276f));
    v3 right=unit(cross(v3(0,0,1),d));
    if(dot(right,right)<.01f)right=v3(0,1,0);
    v3 forward=mode?unit(cross(right,v3(0,0,1))):unit(d);
    v3 up=unit(cross(forward,right));
    // The upper vent and lower stator eject opposite one another.
    bool underside=kind==5u&&int(e.info.x)==22;
    if(underside)up=-up;
    float r=e.a.w*(kind==2u?1.13f:kind==3u?.713f:kind==4u?.807f:kind==5u?.883f:.91f);
    float age=e.b.w;
    float phase=sat(age/fmaxf(.012f,e.info.w)),exposure=e.rgbGain.w;
    v3 offset=(eye-from4(e.a))/r;
    float start=(kind==2u?.020f:underside?.013f:0.f);
    phase+=start*expf(-phase*9.f);
    if(kind==4u){
        offset.z-=.96f*smooth(.123f,.475f,phase);
        exposure*=.86f-.75f*smooth(.113f,.356f,phase);
        phase-=.026f*smooth(0.f,.1f,phase)*(1.f-smooth(.15f,.28f,phase));
    }
    if(underside)offset=offset-v3(.047f,-.21f,-.235f);
    v3 p=v3(dot(offset,forward),dot(offset,right),dot(offset,up));
    v3 w=v3(dot(ray,forward),dot(ray,right),dot(ray,up));
    if(kind==4u){p.x*=1.47f;w.x*=1.47f;}
    float2 hit;
    bool intersects=slab(p,w,billow::lower(mode),billow::upper(mode),limit/r,hit);
    if(limit<1.e5f){
        float dist=magnitude(offset+ray*(limit/r));
        if(kind==3u){
            float core=expf(-sq(dist/.124f))*(1.f-smooth(.012f,.064f,phase));
            bg+=v3(3.1f,.128f,.004f)*core*exposure;
        }
        float coupling=sq(sat(1.f-dist/(kind==2u?1.32f:1.75f)));
        float light=(kind==3u?.59f*smooth(-.008f,.047f,phase):1.04f)*expf(-phase*7.7f)
                   +(kind==3u?0.f:.83f)*expf(-phase*19.f)+.067f*(1.f-smooth(.22f,.8f,phase));
        bg+=v3(1,.225f,.038f)*coupling*light*exposure*(.178f+fminf(.89f,fmaxf(0.f,lum(bg)*3.2f)));
    }
    if(kind==3u&&id==14)return crown10(u,eye,ray,limit,e,bg,xy,blast);
    if(kind==3u&&id==43)return raceCloud10(u,eye,ray,limit,race,raceAge,e.rgbGain.w,bg,xy,blast);
    if(kind==3u)exposure*=smooth(-.008f,.047f,phase);
    if(!intersects)return bg;
    float beg=hit.x,end=hit.y;
    unsigned steps=u.plan.y>2?54u:39u;
    float trans=1.f;
    v3 light(0.f);
    float lifetime=1.f-smooth(.81f,1.f,phase);
    float scatter=random01(xy.x+xy.y*u.dim.x+317u);
    float jitter=(u.randoms.z+.172f+.656f*scatter)/float(u.plan.y);
    jitter-=floorf(jitter);
    bool hull=kind==2u&&id==13;
    bool recoil=hull&&phase<.349f;
    // Match the sampling pitch of the residual smoke as the flame dies.
    float settle=hull?smooth(.221f,.509f,phase):0.f;
    float pitch=u.plan.y>2?16.f-6.f*settle:11.f-settle;
    steps-=unsigned((u.plan.y>2?18.f:12.f)*settle);
    bool entryFirst=w.x*.68f+w.y*.73f>0.f;
    float purge=hull?smooth(.067f,.238f,phase)*(1.f-smooth(.264f,.526f,phase)):0.f;
    float dark=1.f-smooth(.32f,.55f,phase);
    float mature=smooth(.31f,.55f,phase);
    float flash=hull?1.f-.398f*smooth(.079f,.24f,phase):1.f;
    #pragma unroll 1
    for(unsigned pass=0u;pass<(recoil?2u:1u);++pass){
        if(trans<.005f)break;
        bool entry=recoil&&(entryFirst==(pass==0u));
        float a=beg,b=end;
        v3 o=p,vdir=w;
        float optical=1.f;
        unsigned seed=unsigned(e.info.x);
        if(hull){
            // A short secondary release at the entry scar. Most of the
            // burning gas vents downrange through the opposite side.
            v3 size;
            if(entry){
                float shoulder=smooth(.016f,.093f,phase);
                size=v3(.133f,.273f,.208f)+v3(.091f,.127f,.097f)*shoulder;
                v3 d=p-v3(-.211f,-.099f,.002f);
                o=v3(-.83f*d.x-.558f*d.y,.558f*d.x-.83f*d.y,d.z);
                vdir=v3(-.83f*w.x-.558f*w.y,.558f*w.x-.83f*w.y,w.z);
                float rise=smooth(.04f,.31f,phase);
                o.z-=.122f*rise;
                optical=1.61f*(1.f-smooth(.122f,.349f,phase));
                seed+=51u;
            }else{
                size=billow::columnSize(phase);
                o=billow::thrust(p-billow::columnPivot(phase));
                vdir=billow::thrust(w);
                optical=1.f+1.03f*(1.f-smooth(.059f,.363f,phase));
            }
            float2 clip;
            v3 inv=billow::reciprocal(size);
            o=o*inv;vdir=vdir*inv;
            // Bound the expanding fuel envelope in emitter space. These
            // extents include the material warp and an interpolation margin.
            float grow=1.f-expf(-16.f*phase);
            float width=.74f+.67f*grow+.59f*phase;
            v3 nearGas=v3(-.871f-.24f*grow,-width,-.646f-.739f*grow);
            v3 farGas=v3(.786f+2.55f*grow+.59f*phase,width,.64f+.891f*grow+.51f*phase);
            if(!slab(o,vdir,nearGas,farGas,limit/r,clip))continue;
            a=clip.x;b=clip.y;
            if(entry)optical*=sqrtf(magnitude(vdir));
        }
        // The breach and its condensation front share a world-space
        // origin and travel metric. Only the hot gas behind it is visible.
        bool bay=kind==4u&&id==20;
        v3 frontEye=v3(0.f),frontRay=v3(0.f);
        float radius=0.f,thickness=0.f;
        if(bay){
            v3 lip=v3(-4.f,.89f,3.f);
            v3 stretch=v3(1.f,.863f,.822f);
            frontEye=(eye-from4(e.a)-lip)*stretch;
            frontRay=ray*stretch;
            float wave=.55f+88.12f*age;
            radius=wave-fminf(1.6f,.197f*wave);
            thickness=fminf(2.4f,.31f*wave);
            float middle=-dot(frontEye,frontRay)/dot(frontRay,frontRay);
            v3 closest=frontEye+middle*frontRay;
            float extent=radius*radius-dot(closest,closest);
            if(extent<=0.f)continue;
            float halfSpan=sqrtf(extent/dot(frontRay,frontRay));
            a=fmaxf(a,(middle-halfSpan)/r);
            b=fminf(b,(middle+halfSpan)/r);
            if(b<=a)continue;
            // The plume fans out after escaping the short wall opening.
            v3 anchor=v3(1.47f*dot(lip,forward),dot(lip,right),dot(lip,up))/r;
            float launch=1.f-smooth(0.103f,0.341f,age);
            float spread=1.f-0.424f*launch;
            float radial=1.f-0.136f*launch;
            o=o-0.240f*launch*anchor;
            v3 inverse=v3(1.f/spread,1.f/radial,1.f/radial);
            o=o*inverse;vdir=vdir*inverse;
            optical=1.f+0.440f*launch;
        }
        // Keep close-up detail on the front and avoid integrating empty
        // gas behind opaque armor. March in the emitter's local units.
        float span=(b-a)*magnitude(vdir);
        unsigned count=boundSteps(unsigned(span*pitch+1.f),steps);
        float ds=(b-a)/count;
        v3 q=o+vdir*(a+ds*jitter);
        float density=exposure*optical*lifetime*ds;
        float power=(kind==4u?17.35f:entry?18.9f:9.78f)*flash;
        #pragma unroll 1
        for(unsigned i=0;i<count;i++,q+=vdir*ds){
            float4 v=billow::material(blast,q,phase,mode,seed);
            if(v.x<.00075f)continue;
            if(bay){
                float contact=magnitude(frontEye+frontRay*(r*(a+ds*(float(i)+jitter))));
                float fringe=1.310f*thickness*(.5f-v.w);
                v.x*=1.f-smooth(radius-thickness,radius,contact+fmaxf(0.f,fringe));
            }
            float heat=v.y,t2=heat*heat;
            // The jet lifts and thins after clearing the torn skin.
            float gap=entry?0.f:purge*(1.f-smooth(.55f,2.52f,q.x+.45f*v.w));
            float shadow=(1.f-smooth(.15f,.84f,heat))*dark;
            float absorb=1.f-expf(-v.x*density*(7.38f+4.87f*shadow)*(1.f-.55f*gap));
            float diffuse=v.z*(.67f+.33f*v.w);
            v3 soot=mix(v3(.003f,.0036f,.0048f),v3(.118f,.132f,.155f),diffuse*blend(diffuse,1.f,mature));
            v3 flame=mix(v3(1.47f,.047f,.004f),v3(1.f,.339f,.048f),t2);
            flame=flame*v3(1.f+.36f*gap,1.f-.71f*gap,1.f-.84f*gap);
            flame=mix(flame,v3(1.f,.722f,.352f),smooth(.828f,.998f,heat)*sq(1.f-.95f*gap));
            float energy=power*t2*t2*(.21f+.79f*heat)*(1.f-.32f*gap);
            light+=trans*absorb*(soot+flame*energy);
            trans*=1.f-absorb;
            if(trans<.005f)break;
        }
    }
    return bg*trans+light;
}

// A wing clips chip 1429 just behind the severed bow. Tiny, ballistic
// flecks cross the camera for only a few exposures, behind opaque metal.
DEVICE v3 skid10(float frame,v3 eye,v3 ray,float limit,v3 bg,float focal){
    if(frame<792.79f||frame>800.f)return bg;
    float age=frame-792.79f;
    v3 src=v3(2267.06f,-543.65f,2078.32f);
    v3 p=src-eye;
    float z=dot(p,ray);
    if(z<0.f||z>limit+1.f+age*7.f)return bg;
    float sep=magnitude(p-ray*z);
    if(sep>1.8f+age*7.5f)return bg;
    if(z<limit+.043f)bg+=v3(9.f,4.76f,1.67f)*(expf(-age*4.85f)*expf(-sep*sep*11.4f));
    for(u32 i=0;i<19u;i++){
        float a=random01(i*781u+1524u),b=random01(i*271u+6601u),w=random01(i*383u+7355u);
        v3 v=v3(-1.6f-4.34f*a,.632f+2.01f*b,2.52f*w-.42f);
        float dt=age/(1.f+age*.166f);
        v3 tip=src+v*dt;
        tip.z-=.00851f*age*age;
        v3 base=tip-v*(fminf(.135f+.052f*b,age)/(1.f+.26f*age));
        float u,d;
        float rr=distanceLine10(eye,ray,base,tip,u,d);
        if(d>limit+.018f||d<0.f)continue;
        float width=fmaxf(.0136f+.015f*w,.54f*d/focal);
        float glow=expf(-rr*rr/(width*width))*expf(-age*(.57f+w*.68f));
        bg+=v3(10.3f,2.45f+b*3.1f,.43f+.41f*b)*(glow*(.21f+.79f*u));
    }
    return bg;
}
// The black mount opens along the projectile-side roof seams. Start the
// airborne sheets there, advecting the released air with the moving carrier.
// Coordinates on a sheet refer to real transverse metres and axial lag.
__device__ inline v3 darkGunAV14(const Scope10 &u,v3 eye,v3 ray,float limit,
                          Event10 e,v3 bg,cudaTextureObject_t blast,
                          float2 *offsetPx,float *frontDistance){
    float age=e.b.w;
    if(age<=.102f||age>=.792f||e.rgbGain.w<=.0001f||e.a.w<=.0001f)return bg;
    float a=age-.102f;
    float pulse=smooth(.102f,.272f,age)*(1.f-smooth(.372f,.792f,age))*e.rgbGain.w;
    // eventList eases e.a from the entry towards the hoist. Recover
    // AV (444,0,65.94) and centre the source on the opening between rails 104 and 108.
    v3 socket=from4(e.a)+v3(-27.f,59.f,-2.89f)*(1.f-smooth(.047f,.217f,age/fmaxf(.01f,e.info.w)));
    v3 ahead=unit(v3(.99873f,-.04568f,.02131f));
    v3 across=unit(cross(v3(-.02179f,-.00998f,.99971f),ahead));
    v3 up=cross(ahead,across);

    v3 roof=socket+2.f*ahead-13.f*across+48.06f*up;
    v3 lip=socket+29.71f*ahead-57.64f*across+2.85f*up;
    v3 roofDir=unit(up+.203f*ahead-.177f*across);
    v3 lipDir=unit(.938f*ahead-.355f*across+.093f*up);
    float rise=199.f*a+14.f*(1.f-expf(-9.f*a));
    float sweep=19.f+156.f*a+28.f*(1.f-expf(-10.f*a));
    bool sideFirst=dot(ray,(lip+lipDir*sweep)-(roof+roofDir*rise))<0.f;
    float tr=1.f;
    v3 scatter=v3(0.f),bend=v3(0.f);
    #pragma unroll 1
    for(int branch=0;branch<2;++branch){
        bool side=(branch==0)==sideFirst;
        if(side&&age>=.614f)continue;
        v3 origin=side?lip:roof;
        v3 axis=side?lipDir:roofDir;
        v3 xdir=unit(cross(side?up:across,axis)),ydir=cross(axis,xdir);
        float lift=side?sweep:rise;
        float xrad=side?17.f+.62f*lift:54.f+1.11f*lift;
        float yrad=side?13.f+.29f*lift:40.f+.87f*lift;
        float thick=side?1.73f+.031f*lift:3.15f+.036f*lift;
        float lag=side?6.f+.24f*lift:12.f+.51f*lift;
        v3 o=eye-origin;
        v3 p=v3(dot(o,xdir),dot(o,ydir),dot(o,axis)-lift);
        v3 w=v3(dot(ray,xdir),dot(ray,ydir),dot(ray,axis));
        // Clip to the actual solid depth. March the same intact chord while
        // the carrier or a piece of ejecta crosses a camera ray.
        v3 box=v3(xrad,yrad,.5f*lag+6.48f*thick);
        v3 center=p+v3(0.f,0.f,.5f*lag+1.26f*thick);
        v3 inv=v3(copysignf(1.f/fmaxf(1.e-7f,fabsf(w.x)),w.x),
                          copysignf(1.f/fmaxf(1.e-7f,fabsf(w.y)),w.y),
                          copysignf(1.f/fmaxf(1.e-7f,fabsf(w.z)),w.z));
        v3 t0=(-box-center)*inv,t1=(box-center)*inv;
        float beg=fmaxf(fminf(t0.x,t1.x),fmaxf(fminf(t0.y,t1.y),fminf(t0.z,t1.z)));
        float end=fminf(fmaxf(t0.x,t1.x),fminf(fmaxf(t0.y,t1.y),fmaxf(t0.z,t1.z)));
        if(end<=fmaxf(0.f,beg)||beg>=limit)continue;
        float path=0.f,mass=0.f;
        int count=side?52:80;
        float dt=(end-beg)/float(count);
        #pragma unroll 1
        for(int i=0;i<count;++i){
            float left=fmaxf(0.f,beg+float(i)*dt);
            float right=fminf(limit,beg+float(i+1)*dt);
            if(left>=limit)break;
            if(left>=right)continue;
            float ds=right-left,t=.5f*(left+right);
            v3 q=p+t*w;
            float x=q.x/xrad,y=q.y/yrad;
            float r2=x*x+y*y;
            if(r2>=1.f)continue;
            float h=dot(q.x*xdir+q.y*ydir+(q.z+lift)*axis,up);
            if(h<=-14.f)continue;
            // Corrugation contributes at most 1.49 thicknesses in
            // either direction, plus 1.37 retardation or 1.08 advance.
            float flat=(q.z+lag*(.91f*x*x+.84f*y*y+.18f*x*y))/thick;
            if(flat>7.19f||flat< -9.51f)continue;
            // An open, raked sheet. Debris leaves two faster lobes above
            // the split. The transverse derivative bends the background too.
            float a0=7.1f*x-2.6f*y+.79f*a;
            float a1=3.8f*x+9.3f*y-1.6f*a;
            float a2=13.7f*x+8.2f*y+2.7f*a;
            float d=flat+.77f*sinf(a0)+.46f*sinf(a1)+.26f*sinf(a2);
            // Raised roof panels divert the leading edge. Two soft
            // delays account for the fast seam and the slower wake of 104.
            float slowX=x-.22f*y+.126f,slowY=y-.169f;
            float fastX=x-.37f,fastY=y+.263f;
            float slow=0.f,fast=0.f;
            if(!side){
                slow=1.37f*expf(-12.f*slowX*slowX-4.1f*slowY*slowY);
                fast=1.08f*expf(-7.f*fastX*fastX-5.3f*fastY*fastY);
                d+=slow-fast;
            }
            if(d>4.61f||d< -6.64f)continue;
            v3 uv=v3(5.78f*x+.92f*a,5.f*y-.86f*a,.083f*q.z+2.58f*a)
                     +(side?v3(3.37f,20.84f,9.81f):v3(9.47f,15.42f,27.28f));
            float4 bulk=billow::micro(blast,uv);
            float4 curl=billow::micro(blast,uv*2.85f+.79f*from4(bulk)+v3(a,.76f*a,2.1f*a));
            float wing=1.f-smooth(.42f,.992f,r2+.21f*bulk.w);
            wing*=1.f-smooth(.76f,1.f,r2);
            wing*=smooth(-2.f,8.f,h+12.f);
            if(side)wing*=1.f-smooth(.319f,.614f,age);
            if(wing<=0.f)continue;
            float s=d+1.03f*bulk.y+.57f*curl.x;
            if(!side)s+=.57f*bulk.y+.34f*curl.w;
            float wet=smooth(-.22f,.58f,.86f*bulk.x+.77f*curl.y+.29f*bulk.z);
            float c0=.77f*cosf(a0),c1=.46f*cosf(a1),c2=.26f*cosf(a2);
            float gx=(lag*(1.82f*x+.18f*y)+thick*(7.1f*c0+3.8f*c1+13.7f*c2))/xrad;
            float gy=(lag*(1.68f*y+.18f*x)+thick*(-2.6f*c0+9.3f*c1+8.2f*c2))/yrad;
            gx+=thick*(-24.f*slowX*slow+14.f*fastX*fast)/xrad;
            gy+=thick*((5.28f*slowX-8.2f*slowY)*slow+10.6f*fastY*fast)/yrad;
            v3 grad=axis+gx*xdir+gy*ydir;
            // Integrate the compact crest through the local tangent slab.
            // Close to a grazing ray the limit is its value at the centre.
            float halfSpan=.5f*fabsf(dot(grad,ray))*ds/thick;
            float crest=sq(sat(1.f-sq(s/.91f)));
            if(halfSpan>.024f){
                float hi=fminf(1.f,fmaxf(-1.f,(s+halfSpan)/.91f));
                float lo=fminf(1.f,fmaxf(-1.f,(s-halfSpan)/.91f));
                float upper=hi*(1.f-hi*hi*(.66666667f-.2f*hi*hi));
                float lower=lo*(1.f-lo*lo*(.66666667f-.2f*lo*lo));
                crest=fmaxf(0.f,(upper-lower)*.455f/halfSpan);
            }
            float tail=smooth(-4.2f,-1.69f,s)*(1.f-smooth(-1.69f,-.18f,s));
            if(crest<=0.f&&tail<=0.f&&(d>1.03f+halfSpan||d< -2.59f-halfSpan))continue;
            float4 grain=billow::micro(blast,uv*7.68f+1.3f*from4(curl)+v3(2.6f*a,1.31f*a,3.8f*a));
            float spray=smooth(-.054f,.55f,.87f*grain.y+.83f*curl.w+.64f*bulk.z);
            // Keep the dry channel above the hoist and break up the outer
            // rarefaction as the low sheets spill over the side plating.
            float vent=.066f+.934f*smooth(.028f,.42f,r2+.123f*bulk.w);
            float fog=crest*(.052f+1.38f*wet)*(.82f+.71f*grain.x);
            float dust=tail*spray*(.077f+.84f*wet);
            // Broken seams impart different flight times. Streaks of
            // entrained grit stretch along the pressure gradient.
            v3 skid=v3(28.f*x+2.68f*bulk.x-1.42f*a,
                                36.f*y+2.56f*bulk.y+.83f*a,1.08f*d-2.67f*a);
            float4 grains=billow::micro(blast,skid+.614f*from4(curl));
            float opening=smooth(-.296f,.43f,.64f*bulk.w+.57f*curl.x+.38f*grains.z);
            float grit=smooth(.146f,.613f,.68f*grains.y+.81f*grain.w+.47f*curl.x);
            float vapor=smooth(-.156f,.533f,bulk.z+.61f*curl.y+.13f*grains.w);
            float halo=(.074f+1.59f*opening)*fog*(1.f-.54f*slow);
            float drift=tail*grit*(.071f+.84f*wet);
            float amount=wing*vent*(halo+.42f*dust+1.04f*drift)*(.37f+1.23f*vapor);
            if(side){
                float slip=1.f-smooth(-6.f,18.f,h);
                float fleck=.47f+.94f*vapor;
                amount=wing*(.16f+.84f*vent)*fleck*(.39f*fog+(.24f+.73f*slip)*dust+.66f*drift);
            }
            float cloud=1.f-expf(-.191f*pulse*amount*ds/thick);
            v3 normal=unit(grad);
            float sky=.567f+.27f*dot(normal,u.sun.d)+.34f*crest;
            float bounce=(.31f+.71f*dust+.75f*drift)*(1.f-smooth(.18f,.61f,age));
            v3 source=v3(.734f,.834f,.942f)*sky+v3(1.63f,.631f,.216f)*bounce;
            if(side)source=source*.66f+v3(.37f,.09f,.012f)*(.23f+dust);
            scatter+=tr*cloud*source;
            tr*=1.f-cloud;
            if(offsetPx||frontDistance){
                float delta=(d-.08f)/.92f,wake=(d+1.09f)/1.47f;
                float dp=-6.f*delta*sq(sat(1.f-delta*delta))/.92f
                         +2.16f*wake*sq(sat(1.f-wake*wake))/1.47f;
                if(halfSpan>.024f){
                    // Charge followed by rarefaction. Average dP over the
                    // same path as extinction to avoid strobing on the rim.
                    float ch=sat(1.f-sq(delta+halfSpan/.92f));
                    float cl=sat(1.f-sq(delta-halfSpan/.92f));
                    float rh=sat(1.f-sq(wake+halfSpan/1.47f));
                    float rl=sat(1.f-sq(wake-halfSpan/1.47f));
                    dp=(ch*ch*ch-cl*cl*cl-.36f*(rh*rh*rh-rl*rl*rl))*(.5f/halfSpan);
                }
                float lever=sat(1.f-t/fmaxf(.0001f,limit));
                float gradWeight=dp*wing*(.58f+.73f*wet)*(ds/thick)*lever;
                bend+=grad*gradWeight;
                float weight=cloud+.029f*fabsf(gradWeight)*pulse;
                path+=t*weight;
                mass+=weight;
            }
        }
        if(frontDistance&&mass>1.e-6f)*frontDistance=fminf(*frontDistance,path/mass);
    }
    if(offsetPx){
        v3 gaze=u.camera.d;
        float z=fmaxf(.01f,dot(ray,gaze));
        v3 image=(bend-ray*(dot(bend,gaze)/z))*(u.camera.focal*.00197f*pulse/z);
        float dx=dot(image,u.camera.r),dy=-dot(image,u.camera.u);
        float bound=fmaxf(.001f,float(u.dim.x)*(3.62f/1920.f));
        float tame=bound/sqrtf(bound*bound+dx*dx+dy*dy);
        offsetPx->x+=tame*dx;
        offsetPx->y+=tame*dy;
    }
    return bg*tr+scatter;
}
// Short-lived condensation on the rarefaction behind a release. All lengths
// are in metres. Only the camera ray and its first solid hit enter
// from the image. Optional outputs use the active shutter sample and camera.
// offsetPx is a gather displacement in current render pixels, +Y down.
// frontDistance is in metres along the unit ray. Pass 0 and limit initially.
__device__ inline v3 front10(const Scope10 &u,v3 eye,v3 ray,float limit,
                      Event10 e,v3 bg,cudaTextureObject_t blast,bool measured,
                      float2 *offsetPx=nullptr,float *frontDistance=nullptr){
    int id=int(e.info.x+.25f),kind=int(e.info.z+.25f);
    if(kind==3&&id==14)return darkGunAV14(u,eye,ray,limit,e,bg,blast,offsetPx,frontDistance);
    bool corvette=(kind==2&&id==13),bay=(kind==4&&id==20),gun=(kind==3&&id==43);
    if(!(corvette||bay||gun))return bg;
    if(!gun&&e.a.w<=.0001f)return bg;
    float age=e.b.w;
    float start=bay?.076f:gun?.096f:.013f;
    float stop=bay?.367f:gun?.401f:.315f;
    if(age<=start||age>=stop||e.rgbGain.w<=.0001f)return bg;

    // The local contact follows the hull. The S2 flash travels down the
    // hoist in the event stream. The vent originates at the race instead.
    v3 origin=from4(e.a);
    v3 up=gun?v3(.099f,.064f,.993f):v3(.007f,-.020f,1.f);
    v3 axis=bay?unit(v3(-.942f,.056f,-.276f)):gun?up:unit(from4(e.b));
    float elapsed=age-start;
    float release=1.f-expf(-elapsed*18.f);
    float ramp=smooth(start,start+(bay?.071f:gun?.065f:.069f),age);
    ramp*=1.f-smooth(bay?.247f:gun?.252f:.171f,stop,age);
    if(bay&&measured)return bg;
    float radius;
    v3 stretch=v3(1.f);
    if(bay){
        // Fit to the slow-motion cell onsets on the 22 moving sections
        // of the Kite, including the vertical offset to the access walk.
        origin+=v3(-4.f,.89f,3.f);
        stretch=v3(1.f,.863f,.822f);
        radius=.55f+88.12f*age;
    }else if(gun){
        origin+=v3(-37.36f,20.40f,-12.37f)*(1.f-smooth(.018f,.16f,age/e.info.w));
        origin+=up*2.52f;
        radius=37.6f+339.f*elapsed+9.f*release;
    }else{
        // The visible condensate trailing the pressure pulse slows
        // as ambient air is entrained through the ruptured flank.
        radius=107.3f*sqrtf(age);
        // Longitudinal frames and the deep keel retard the sideways
        // release while gas drives through both broadside vents.
        stretch=v3(1.f,1.157f,1.249f);
        origin+=axis*(.138f*radius);
    }
    // Transform the view ray into the anisotropic travel metric without
    // normalising it. Its parameter still measures true optical path length.
    float warp=corvette?-.136f:gun?.196f:0.f;
    v3 o=eye-origin;
    v3 p=(o+axis*(warp*dot(o,axis)))*stretch;
    v3 w=(ray+axis*(warp*dot(ray,axis)))*stretch;
    float inv=1.f/fmaxf(1.e-6f,dot(w,w));
    float mid=-dot(w,p)*inv;
    v3 q0=p+w*mid;
    float d2=dot(q0,q0);
    float thick=bay?.349f+.029f*radius:gun?1.19f+.038f*radius:.884f+.032f*radius;
    // Enclose the maximum angular displacement, pressure kernel and
    // porous trailing mist. Keep the existing S2 support and quadrature.
    float outer=radius+(gun?1.4f:2.99f)*thick;
    float h2=outer*outer-d2;
    if(h2<=0.f)return bg;
    float span=sqrtf(h2*inv);
    if(mid+span<=0.f||mid-span>=limit)return bg;
    float inner=fmaxf(0.f,radius-(gun?3.24f:6.31f)*thick);
    float gap=sqrtf(fmaxf(0.f,(inner*inner-d2)*inv));
    v3 seed=corvette?v3(5.58f,16.9f,8.3f):
                bay?v3(12.44f,6.1f,11.06f):v3(9.23f,15.46f,23.1f);
    // Gas axes in the local vent frame used by expulsion10. The main
    // column is sheared in travel. The entry jet vents against that flow.
    v3 lateral=unit(cross(v3(0.f,0.f,1.f),axis));
    v3 stream=corvette?unit(((1.f+warp)*axis+.238f*lateral)*stretch):unit(axis*stretch);
    v3 backflow=unit((-.83f*(1.f+warp)*axis-.558f*lateral)*stretch);
    v3 across=unit(cross(v3(0.f,0.f,1.f),stream));
    v3 vertical=unit(cross(stream,across));
    // Fit a second-order travel correction to first flex on all 22
    // sections. The front slows at the launch rig, then spills past it.
    float delay=smooth(.137f,.194f,age)*(1.f-smooth(.204f,.289f,age));
    float axial=-2.516f+1.932f*delay+.301f*smooth(.19f,.294f,age);
    float skew=-2.021f-1.75f*delay;
    // Sample the material on a streamline upstream of each wet parcel.
    // These are the time and space transforms used by expulsion10.
    v3 gasUp=unit(cross(axis,lateral));
    float gasAge=sat(age/fmaxf(.012f,e.info.w));
    v3 feed=v3(0.f);
    v3 scale=v3(1.f);
    if(bay){
        float gasRise=.96f*smooth(.123f,.475f,gasAge);
        gasAge-=.026f*smooth(0.f,.1f,gasAge)*(1.f-smooth(.15f,.28f,gasAge));
        float opening=1.f-smooth(.103f,.341f,age);
        float lateralScale=1.f/(1.f-.136f*opening);
        scale=v3(1.47f/(1.f-.424f*opening),lateralScale,lateralScale);
        feed=v3(-4.f,.89f,3.f)*((1.f-.240f*opening)/(.807f*e.a.w));
        feed.z-=gasRise;
    }else if(corvette){
        gasAge+=.020f*expf(-gasAge*9.f);
        feed=axis*((.138f*radius)/(1.13f*e.a.w));
    }
    v3 scatter=v3(0.f);
    float tr=1.f;
    v3 bend=v3(0.f);
    float path=0.f,mass=0.f;
    v3 k0=v3(6.32f,-2.61f,3.52f),k1=v3(8.83f,10.05f,-7.7f);
    v3 k2=v3(5.43f,-16.13f,-22.76f);
    float direct=sq(sat(dot(ray,u.sun.d)));
    v3 sky=bay?v3(.871f,.958f,1.1f):v3(.73f,.839f,.963f);
    v3 warm=v3(1.35f,.655f,.249f)*(1.f-.61f*age/stop);
    float ext=ramp*e.rgbGain.w*(bay?.321f:gun?.344f:.289f);
    // Two disjoint intervals if the ray crosses the dry centre. Clip BOTH
    // against the deck, hull or fighter and allow the lens inside the wave.
    #pragma unroll 1
    for(int branch=0;branch<2;++branch){
        float a=branch==0?-span:gap;
        float b=branch==0?-gap:span;
        if(mid+b<=0.f||mid+a>=limit)continue;
        // Anchor quadrature to the full chord in metres. Only the two
        // clipped cells move if an object crosses the line of sight.
        float partPath=0.f,partMass=0.f;
        int n=gun?32:48;
        float step=(b-a)/float(n);
        #pragma unroll 1
        for(int i=0;i<n;++i){
            float left=fmaxf(-mid,a+float(i)*step);
            float right=fminf(limit-mid,a+float(i+1)*step);
            if(right<=left)continue;
            float ds=right-left,t=.5f*(left+right);
            v3 q=q0+w*t;
            float r=sqrtf(fmaxf(1.e-7f,dot(q,q)));
            v3 normal=q/r;
            v3 local=o+ray*(mid+t);
            float along=dot(normal,axis);
            float drive=dot(normal,stream);
            float crossflow=dot(normal,across);
            float air=1.f,skin=1.f,sweep=0.f,apron=0.f,deck=0.f;
            v3 drift=v3(0.f);
            float wet;
            if(bay){
                // The measured lip is 13.74 m above the deck. A service
                // walk cuts across it down 1.6 m, with ribs 6.7 m overhead.
                float h=dot(local,up)+13.74f;
                deck=q.z-.822f*h;
                float floor=1.f-smooth(.88f,5.6f,h);
                float ceiling=smooth(18.9f,20.55f,h);
                float railHeight=12.14f+.116f*(local.x+.8f);
                float walk=expf(-sq((h-railHeight)/1.24f))*smooth(-17.f,-2.1f,local.x);
                float core=smooth(.518f,.872f,drive);
                float fan=smooth(.067f,.626f,drive);
                wet=smooth(.142f,.629f,drive)*smooth(.018f,.66f,h);
                wet*=1.f-.991f*ceiling;
                wet*=1.f-.931f*walk;
                // The fixtures 2.45 m from the wall shadow the low mist.
                float rib=expf(-.082f*sq(local.x+2.45f));
                wet*=1.f-.408f*floor*rib;
                wet*=.742f+.928f*floor;
                // Thin mist from the truss mixes slowly with the hot centre.
                // Outside the plume a few moist clumps run along the deck.
                float falling=smooth(.47f,.87f,-normal.z);
                air=sat(core+(.27f+.325f*falling)*floor*fan);
                apron=(1.f-smooth(.21f,2.38f,h))*fan;
                // Both hot wakes lie just above the deck. Carry the jet
                // origin with the accelerating launch run while it fails.
                float distance=local.y-(16.21f-46.f*age);
                float nozzle=fminf(fabsf(local.x+15.7f),fabsf(local.x+19.2f));
                float wake=expf(-.27f*(sq(nozzle)+sq(h-3.57f)));
                wet*=1.f-.89f*wake*smooth(-1.1f,2.22f,distance);
                // The two warm exhaust trails mix into a broad dry wake
                // behind the launch line, while the sheet races on at deck level.
                float dry=smooth(.35f,.86f,normal.y);
                skin=(.009f+.883f*air+.097f*floor)*(1.f-.78f*dry);
                float upflow=dot(vertical,normal);
                float shear=skew*crossflow+.082f*upflow;
                sweep=1.295f+1.591f*crossflow+(axial*drive+shear)*drive;
                drift=(2.f*axial*drive+shear)*stream+(1.591f+skew*drive)*across+.082f*drive*vertical;
            }else if(gun){
                float h=dot(local,up);
                float vent=dot(normal,v3(-.811f,-.585f,.078f));
                wet=smooth(-1.6f,2.1f,h)*(1.f-smooth(.31f,.81f,along));
                float sling=dot(normal,v3(.623f,.43f,.653f));
                wet*=.019f+1.17f*smooth(.143f,.792f,vent)+.56f*smooth(.7f,.94f,sling);
            }else{
                // The inlet and the forward plume leave separate strips
                // of wet air. The downward wake shelters the hot keel.
                float inlet=dot(normal,backflow);
                float outflow=smooth(.438f,.95f,drive);
                float recoil=smooth(.614f,.959f,inlet);
                float strip=dot(normal,v3(.054f,.701f,-.71f));
                float under=smooth(.658f,.96f,strip);
                float shoulder=dot(normal,v3(-.635f,.402f,.66f));
                float high=smooth(.744f,.977f,shoulder);
                float spill=dot(normal,v3(.705f,-.538f,-.463f));
                float port=smooth(.8f,.979f,spill);
                wet=.803f*outflow+.419f*recoil+1.381f*under+1.091f*high+.619f*port;
                // The keel and broadside plates shelter the air around the
                // opening. Each opaque first hit still clips the chord above.
                v3 hull=local+axis*(.138f*radius);
                float beam=dot(hull,v3(-.927f,-.375f,0.f));
                float solid=fmaxf(fabsf(beam)-14.35f,fabsf(hull.z+.74f)-9.63f);
                wet*=.115f+.885f*smooth(-5.4f,1.3f,solid);
                // The forward jet scours out the hottest part of the cavity.
                float centre=smooth(.645f,.936f,drive);
                wet*=1.f-.884f*centre;
                // The two lift nozzles heat the wake under the keel.
                float bell=fminf(sq(hull.x+11.25f)+sq(hull.y-27.57f),
                               sq(hull.x-17.73f)+sq(hull.y+43.94f));
                float plume=(1.f-smooth(2.f,9.f,sqrtf(bell)))*smooth(8.f,16.f,-hull.z);
                wet*=1.f-.968f*plume;
                air=sat(outflow+recoil+.47f*high+.521f*under+.409f*port);
                skin=.037f+.85f*air;
                // Moisture entrained at the vent edges evaporates quickly.
                float current=1.f-smooth(.079f,.229f,age);
                wet*=.347f+1.197f*current;
                sweep=.886f-1.09f*drive*drive+1.229f*crossflow-.483f*normal.z+1.839f*drive*normal.z;
                drift=(-2.18f*drive+1.839f*normal.z)*stream+1.229f*across+v3(0.f,0.f,-.483f+1.839f*drive);
            }
            if(wet<.001f)continue;
            // Corrugation belongs to the pressure field, independent of
            // the finer advected droplets. Its angular gradient is analytic.
            float a0=dot(normal,k0)+seed.x+age*4.86f;
            float a1=dot(normal,k1)+seed.y-age*3.12f;
            float a2=dot(normal,k2)+seed.z+age*6.39f;
            float fold=.236f*sinf(a0)+.105f*sinf(a1)+.047f*sinf(a2);
            if(!gun)fold=fold*1.47f+sweep;
            float s=(r-radius)/thick+fold;
            if(!gun&&apron<=0.f){
                // All micro samples lie in [-1,1]. Bound the displacement
                // of the veil and crest before any trilinear texture taps.
                // This entire interval also encloses the refractive lobes.
                float spread=.517f+1.197f*(1.f-.61f*air);
                if(s< -3.23f-spread||s>.185f+spread)continue;
            }
            // Advect a coarse moisture field with the wave and shear finer
            // filaments through it. The same 3-D cells appear in every lens.
            v3 uv=normal*3.92f+local*(bay?.063f:.011f)+seed;
            float4 bulk=billow::micro(blast,uv);
            v3 sheet=uv*2.85f+from4(bulk)*.87f-axis*(age*2.17f);
            float4 curl=billow::micro(blast,sheet);
            v3 parcel=sheet*2.99f+from4(curl)*1.23f+normal*(.318f*(r-radius)/thick);
            float4 fleck=billow::micro(blast,parcel);
            float d=s+.301f*bulk.y+.144f*curl.x+.071f*fleck.z;
            if(!gun)d+=(.64f*bulk.y+.39f*curl.x+.166f*fleck.z)*(1.f-.61f*air);
            if(!gun&&apron<=0.f&&(d<=-3.23f||d>=.185f)&&(s<=-1.834f||s>=.846f))continue;
            float crest=smooth(-.478f,-.062f,d)*(1.f-smooth(-.034f,.185f,d));
            float veil=smooth(-2.20f,-.837f,d)*(1.f-smooth(-.837f,.011f,d));
            float mist=.691f*bulk.w+.646f*curl.z+.567f*fleck.y;
            float pocket=smooth(-.356f,.379f,bulk.x+.56f*curl.y+.29f*fleck.x);
            float wetness=smooth(bay?-.421f:-.284f,.55f,mist);
            float film=wet*((bay?.088f:.073f)+wetness)*(.225f+1.49f*pocket);
            float amount=film*(1.34f*crest+.13f*veil);
            if(!gun){
                float jet=smooth(-.071f,.322f,bulk.z+.553f*curl.y+.21f*fleck.y);
                // Detached condensate lags the head of the pressure
                // wave, breaks up in the hot core and rolls in the wake.
                float transfer=1.f;
                if(d>-3.23f&&d<.185f){
                    // Probe upstream, 63.4% of the way from the lip or
                    // 61.6% from the shifted corvette source to this parcel.
                    v3 probe=local*((bay?.634f/.807f:.616f/1.13f)/e.a.w)+feed;
                    v3 pos=v3(dot(probe,axis),dot(probe,lateral),dot(probe,gasUp));
                    float4 density;
                    // Transform the return jet back into its smaller
                    // fuel volume, including its independent rise and seed.
                    if(corvette&&drive<-.284f){
                        float shoulder=smooth(.016f,.093f,gasAge);
                        v3 size=v3(.133f,.273f,.208f)+v3(.091f,.127f,.097f)*shoulder;
                        v3 delta=pos-v3(-.211f,-.099f,.002f);
                        pos=v3((-.83f*delta.x-.558f*delta.y)/size.x,
                                   (.558f*delta.x-.83f*delta.y)/size.y,
                                   (delta.z-.122f*smooth(.04f,.31f,gasAge))/size.z);
                        density=billow::material(blast,pos,gasAge,0u,64u);
                    }else{
                        density=billow::look(blast,pos*scale,gasAge,0u,bay?20u:13u);
                    }
                    float plume=smooth(.022f,.47f,density.x);
                    if(corvette)plume*=smooth(.0f,.26f,fabsf(drive+.284f));
                    float heat=smooth(.21f,.796f,density.y);
                    transfer=1.f+plume*(.57f-1.18f*heat);
                }
                float mistTrail=smooth(-3.23f,-1.85f,d)*(1.f-smooth(-1.85f,-.38f,d));
                float roll=.14f+.53f*air+.93f*jet;
                float starved=1.f-air;
                float plume=(.071f+.969f*jet)*starved+air;
                amount=film*(1.236f*skin*crest*plume+.178f*roll*veil+.283f*jet*mistTrail);
                amount*=transfer*(.166f+.67f*air+.614f*jet);
                if(apron>0.f){
                    // Project to the inclined deck before evaluating the
                    // distance travelled by the thin rolling strip of spray.
                    float rail=sqrtf(q.x*q.x+q.y*q.y+deck*deck);
                    float run=(rail-radius)/thick-.18f+.91f*bulk.w+.68f*curl.x;
                    float slip=smooth(-3.64f,-1.7f,run)*(1.f-smooth(-1.7f,.06f,run));
                    amount+=1.15f*wet*apron*slip*(.13f+jet)*(.32f+pocket);
                }
                float edge=(r-radius)/thick;
                amount*=smooth(-6.31f,-5.65f,edge)*(1.f-smooth(2.43f,2.99f,edge));
            }
            float cloud=1.f-expf(-ext*amount*ds/thick);
            float diffuse=.76f+.24f*dot(normal,u.sun.d)+.16f*direct;
            float rim=sq(1.f-fabsf(dot(normal,ray)));
            float bounce=.19f+.79f*sq(sat(dot(-ray,normal)));
            v3 source=sky*(diffuse+.681f*crest*(.46f+.87f*rim))+warm*bounce;
            scatter+=tr*cloud*source;
            tr*=1.f-cloud;
            if(offsetPx||frontDistance){
                float dist=mid+t;
                float gradient=0.f;
                if(offsetPx){
                    // Compression followed by rarefaction. Both lobes have
                    // compact support and C2 boundaries. The pressure profile
                    // drives refraction even between patches of condensate.
                    float delta=(s-.153f)/.693f;
                    float wake=(s+.743f)/1.091f;
                    float dp=-6.f*delta*sq(sat(1.f-delta*delta))/.693f
                             +2.16f*wake*sq(sat(1.f-wake*wake))/1.091f;
                    v3 angular=k0*(.236f*cosf(a0))+k1*(.105f*cosf(a1))+k2*(.047f*cosf(a2));
                    if(!gun)angular=angular*1.47f+drift;
                    v3 grad=normal+(angular-normal*dot(normal,angular))*(thick/r);
                    grad=grad*stretch;
                    grad+=axis*(warp*dot(axis,grad));
                    // Finite background parallax. A sample on the wall
                    // changes the optical depth but cannot move the wall.
                    float lever=sat(1.f-dist/fmaxf(.0001f,limit));
                    gradient=dp*wet*(ds/thick)*lever;
                    bend+=grad*gradient;
                }
                float weight=cloud+.029f*fabsf(gradient)*ramp;
                partPath+=dist*weight;
                partMass+=weight;
            }
        }
        // Keep the near lobe separate from the opposite side of the cavity.
        // Fade to the far lobe when the near one disappears at a silhouette.
        if(frontDistance){
            float use=1.f-smooth(.0001f,.004f,mass);
            path+=partPath*use;
            mass+=partMass*use;
        }
    }
    if(frontDistance&&mass>1.e-6f)*frontDistance=fminf(*frontDistance,path/mass);
    if(offsetPx){
        // Perspective Jacobian for the actual lens. The longitudinal
        // component cancels even for rays near the edge of a wide shot.
        v3 gaze=u.camera.d;
        float z=fmaxf(.01f,dot(ray,gaze));
        float strength=(bay?.00176f:gun?.00151f:.00145f)*ramp*e.rgbGain.w;
        v3 image=(bend-ray*(dot(bend,gaze)/z))*(u.camera.focal*strength/z);
        float dx=dot(image,u.camera.r),dy=-dot(image,u.camera.u);
        float bound=fmaxf(.001f,float(u.dim.x)*(3.5f/1920.f));
        float tame=bound/sqrtf(bound*bound+dx*dx+dy*dy);
        offsetPx->x+=tame*dx;
        offsetPx->y+=tame*dy;
    }
    return bg*tr+scatter;
}

} // namespace action

// Event slots are grouped by the host. The order matches the Metal compositor.
__device__ inline v3 battle10(const Scope10& u,v3 eye,v3 ray,float limit,v3 bg,uint2 xy,DeviceSoot10 blast,float2& bend,float& front,const Pose *carrier=nullptr){
    if(eye.z<-.1f)return bg;
    if(limit<1.e5f && eye.z+ray.z*limit>4.f && u.stamp.y>899.f){
        v3 surface=eye+ray*limit;
        float depth=0.f;
        #pragma unroll 1
        for(unsigned i=0;i<u.counts.y;++i)
            depth+=stackLight10::density(surface,u.sun.d,u.events[16+i]);
        bg=stackLight10::filterLight(bg,depth);
    }
    #pragma unroll 1
    for(unsigned j=0;j<u.counts.y;j++){
        Event10 e=u.events[16+j];
        if(carrier&&int(e.info.x+.25f)==43&&int(e.info.z+.25f)==12)
            bg=action::stack20(u,carrier[0],eye,ray,limit,e,bg,xy,blast.field);
        bg=action::expulsion10(u,eye,ray,limit,e,bg,xy,blast.field);
    }
    #pragma unroll 1
    for(unsigned j=0;j<u.counts.y;j++){
        Event10 e=u.events[16+j];
        bool field=blast.pulse&&int(e.info.x+.25f)==20&&int(e.info.z+.25f)==4;
        bg=action::front10(u,eye,ray,limit,e,bg,blast.field,field,&bend,&front);
        if(field&&e.a.w>0.f&&e.rgbGain.w>0.f){
            auto air=bayImpulse10::fog(blast.pulse,blast.field,bg,eye,ray,limit,u.camera.r,u.camera.u,u.camera.d,
                u.camera.focal,float(u.dim.x),u.sun.d,from4(e.a)+v3(-4.f,.89f,3.f),e.b.w,e.rgbGain.w,u.randoms.z+.5f);
            bend.x+=air.x;bend.y+=air.y;front=fminf(front,air.depth);bg=air.tint;
        }
    }
    #pragma unroll 1
    for(unsigned j=0;j<u.counts.z;j++)bg=action::cannon10(eye,ray,limit,u.events[48+j],bg);
    #pragma unroll 1
    for(unsigned j=0;j<u.counts.x;j++)bg=action::flight10(u,eye,ray,limit,u.events[j],bg);
    return action::skid10(u.stamp.y,eye,ray,limit,bg,u.camera.focal);
}
} // namespace bw
