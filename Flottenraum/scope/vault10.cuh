#pragma once
#include "action10.cuh"
namespace bw {
// In-scattering inside the torn hangar. The optical path ends at the first
// opaque body, including in the reflected view. Anchor density to the air
// inside the moving hull and integrate the finite light volume along the ray.
__device__ inline v3 vault10(const Scope10 &u,const Event10 *ev,Pose carrier,
                      v3 eye,v3 ray,float limit,v3 scene,cudaTextureObject_t volume){
    float frame=u.stamp.y;
    if(frame<1097.f||frame>=1348.f)return scene;
    v3 origin=v3(carrier.a.w,carrier.b.w,carrier.c.w);
    v3 a=v3(carrier.a.x,carrier.b.x,carrier.c.x);
    v3 b=v3(carrier.a.y,carrier.b.y,carrier.c.y);
    v3 c=v3(carrier.a.z,carrier.b.z,carrier.c.z);
    v3 local=eye-origin;
    v3 o=v3(dot(local,a),dot(local,b),dot(local,c));
    v3 d=v3(dot(ray,a),dot(ray,b),dot(ray,c));
    float2 interval;
    if(!action::slab(o,d,v3(-200.f,-265.f,-23.02f),v3(-97.f,-94.f,5.f),limit,interval))return scene;
    float t0=interval.x,t1=interval.y;
    if(t0>t1||t1-t0<.08f)return scene;
    float age=smooth(1097.f,1111.f,frame)*(1.f-smooth(1273.f,1348.f,frame));
    float collapse=smooth(1170.f,1209.f,frame);
    float lengthPath=t1-t0;

    // The part of the atmosphere reached by the detonation.
    v3 flow=v3(-3.71f,-6.15f,3.8f)*u.stamp.z;
    v3 center=v3(-111.f,-163.f,-10.f);
    float progress=frame<1101.f?(frame-1097.f)*2.21f:8.84f+(frame-1101.f)*.735f+fmaxf(0.f,frame-1179.f)*2.78f;
    float optical=0.f;
    v3 fill=v3(0.f);
    for(int k=0;k<6;k++){
        v3 v=o+(t0+(float(k)+.5f)*lengthPath/6.f)*d;
        v3 w=(v-flow)*v3(.0804f,.067f,.127f);
        float4 a0=billow::micro(volume,w);
        float4 a1=billow::micro(volume,2.38f*w+from4(a0)*.88f);
        float dust=fmaxf(.07f,.46f+.66f*a0.x+.42f*a1.z+.14f*a1.y);
        float reach=smooth(-1.6f,12.f,progress-billow::magnitude(v-center));
        float taper=smooth(-265.f,-246.f,v.y)*(1.f-smooth(-131.f,-95.f,v.y));
        taper*=smooth(-201.f,-186.f,v.x)*(1.f-smooth(-107.f,-96.f,v.x));
        float density=dust*taper*age*(.13f+.87f*reach);
        float god=smooth(.22f,.81f,.46f+.52f*a1.y+.32f*a0.z);
        float outside=smooth(132.f,215.f,-v.y);
        fill+=density*(.27f+.69f*god)*outside*v3(.06f,.085f,.115f);
        optical+=density;
    }
    optical=optical*lengthPath*(.0064f-.001f*collapse)/6.f;
    float tr=expf(-optical);
    v3 illuminated=v3(0.f);
    for(unsigned i=0u;i<u.counts.y;++i){
        Event10 e=ev[16+i];
        int kind=int(e.info.z+.25f);
        if(kind<14)continue;
        v3 v=from4(e.a)-eye;
        float dist=dot(ray,v);
        v3 separation=v-dist*ray;
        float R=fmaxf(2.4f,e.a.w);
        float r2=dot(separation,separation)+R*R;
        if(r2>122.f*R*R||dist<t0-4.1f*R||dist>t1+4.1f*R)continue;
        float target=rsqrtf(r2);
        v3 q=o+d*fmaxf(t0,fminf(t1,dist));
        // Analytic integral of 1/(r²+d²) on a bounded path.
        float solid=target*(atanf((t1-dist)*target)-atanf((t0-dist)*target));
        float vis=smooth(t0-4.f*R,t0,dist)*(1.f-smooth(t1+.26f*R,t1+3.f*R,dist));
        float hit=smooth(-1.f,2.f,(progress-billow::magnitude(q-center))*.11f);
        v3 tint=mix(from4(e.rgbGain),v3(1.f,.82f,.59f),.21f);
        float intensity=fminf(510.f,e.rgbGain.w)*solid*vis*(.12f+.88f*hit);
        intensity*=1.f-smooth(56.f,122.f,r2/(R*R));
        illuminated+=tint*intensity;
    }
    float variation=.71f+.43f*smooth(.184f,.71f,optical/fmaxf(.01f,lengthPath*(.0064f-.001f*collapse)));
    v3 lum=illuminated*(.00252f-.00131f*collapse)*age*(.49f+.51f*tr)*variation;
    return scene*tr+lum+fill*lengthPath*.0014f;
}


} // namespace bw
