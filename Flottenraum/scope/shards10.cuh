#pragma once
#include "action10.cuh"
namespace bw {
// Finite visible swept metal over this aperture sample, binned per 16x16 tile.
// Alpha and light remain in scene-linear space until the second visibility
// segment has been integrated through the intervening smoke and condensation.
struct Fragment10{v3 light;float opacity;float depth;};
__device__ inline Fragment10 flecks10(const unsigned *items,unsigned tile,uint2 xy,float end){
    Fragment10 result={v3(0.f),0.f,end};
    if(!items[0])return result;
    float px=xy.x+.5f,py=xy.y+.5f;
    v3 luminous(0.f);
    float close=end;
    float density=0.f;
    for(unsigned j=items[tile];j<items[tile+1u];j++){
        const float4 *q=reinterpret_cast<const float4*>(items+items[j]);
        float4 a=q[0],b=q[1];
        float dx=b.x-a.x,dy=b.y-a.y;
        float ds=dx*dx+dy*dy;
        float t=sat(((px-a.x)*dx+(py-a.y)*dy)/fmaxf(.0001f,ds));
        float z=a.z*b.z/fmaxf(.01f,blend(b.z,a.z,t));
        if(z>end+.009f)continue;
        float vx=px-blend(a.x,b.x,t),vy=py-blend(a.y,b.y,t);
        float width=blend(a.w,b.w,t);
        if(vx*vx+vy*vy>6.25f*width*width)continue;
        float4 e=q[2],spin=q[3];
        float r=sqrtf(vx*vx+vy*vy)/width;
        if(e.w<.5f){
            float g=expf(-r*r*1.72f)*(.18f+.91f*t)+.042f*expf(-r*r*.41f);
            v3 glow=mix(v3(1,.119f,.011f),v3(1,.581f,.136f),spin.x);
            glow=mix(glow,v3(1,.877f,.56f),smooth(.76f,1.f,spin.x));
            luminous+=glow*(e.x*e.y*g);
            close=fminf(close,z);
        }else if(e.w<1.5f){
            float u=(vy*dx-vx*dy)*rsqrtf(fmaxf(.01f,ds))/width;
            float slope=.63f+.31f*sinf(4.f*t+spin.y*7.2f)-.15f*cosf(t*12.7f+1.92f+e.z*21.f);
            float face=1.f-smooth(.55f*slope,slope+.5f/fmaxf(.46f,width),r);
            if(face<.002f)continue;
            float hot=fminf(1.f,.26f*fmaxf(0.f,e.x))*.86f;
            float edge=smooth(.32f,.92f,r+.21f*u);
            v3 base=mix(v3(.024,.022,.021),v3(.266,.276,.292),edge*.7f+spin.w*.14f);
            base=base*spin.z*(.7f+.36f*u)+v3(1,.095,.006f)*(.79f+edge)*hot;
            float a0=sat(face*e.y);
            density=density+a0*(1.f-density);
            result.light=mix(result.light,base,a0);
            close=fminf(close,z);
        }else{
            float weight=expf(-r*r*1.814f)*e.y;
            v3 hue=mix(v3(.089,.078,.073),v3(.232,.165,.124),e.z);
            density=density+weight*(1.f-density);
            result.light=mix(result.light,hue,weight);
            close=fminf(close,z);
        }
    }
    result.light+=luminous;
    result.opacity=density;
    result.depth=close;
    return result;
}
__device__ inline v3 sparks10(const Scope10 &u,const unsigned *items,unsigned tile,uint2 xy,v3 eye,v3 ray,float limit,
                      const Event10 *events,cudaTextureObject_t blast,v3 color){
    Fragment10 fragmentLight=flecks10(items,tile,xy,limit);
    if(fragmentLight.depth>=limit)return color;
    v3 emission=fragmentLight.light;
    float alpha=fragmentLight.opacity;
    if(fmaxf(fmaxf(emission.x,emission.y),emission.z)<.0008f&&alpha<.004f)return color;
    // Integrate the measured transmittance to the fragment, never to the
    // horizon. Exact ray clipping also works from below in the mirror pass.
    v3 seed=v3(0.f);
    v3 energy=emission;
    for(unsigned j=0;j<u.counts.y;j++){
        Event10 e=events[16+j];
        int kind=int(e.info.z+.25f);
        if(kind<2||kind==9||kind==13||kind==16)continue;
        v3 diff=from4(e.a)-eye;
        float q=dot(diff,ray),r=e.a.w*4.86f;
        if(q-r>=fragmentLight.depth||q+r<=0.f||dot(diff,diff)-q*q>r*r)continue;
        seed=action::expulsion10(u,eye,ray,fragmentLight.depth,e,seed,xy,blast);
        energy=action::expulsion10(u,eye,ray,fragmentLight.depth,e,energy,xy,blast);
    }
    v3 forward=clamp3(energy-seed,0.f,1.e6f);
    v3 T=clamp3(v3(forward.x/fmaxf(.0001f,emission.x),forward.y/fmaxf(.0001f,emission.y),forward.z/fmaxf(.0001f,emission.z)),0.f,1.f);
    v3 scattered=v3(sqrtf(T.x),sqrtf(T.y),sqrtf(T.z))*(v3(1.f)-T)*emission;
    return mix(color,seed,alpha)+forward+v3(.434f,.328f,.184f)*scattered;
}

} // namespace bw
