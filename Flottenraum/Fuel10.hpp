#pragma once
#include <cmath>
#include <algorithm>
// Five hot pockets on the two corvette sections. The two primary lamps
// track the advected gas parcel instead of following the projectile.
namespace fuel10 {
struct Tank{int part;float x,y,z,t,phase,r;};
constexpr Tank tanks[]={
    {14,-1.42f,-3.3f,1.38f,21.4f,3.57f,3.466f},
    {15,19.516f,1.35f,-1.4f,23.f,.86f,3.94f},
    {14,-4.7f,3.1f,-3.f,27.32f,-3.12f,2.684f},
    {15,24.361f,-3.48f,1.64f,50.47f,7.27f,3.134f},
    {14,2.421f,-6.786f,-.821f,16.78f,11.31f,2.54f}
};
inline float ramp(float x){x=std::clamp(x,0.f,1.f);return x*x*(3.f-2.f*x);}
template<class P,class E>
inline void stoke(const P* pose,float frame,float now,E *row,unsigned& count) {
    if(frame<685.f||frame>1296.f)return;
    const unsigned start=count;
    for(int j=0;j<5&&count<32u;j++){
        const auto& g=tanks[j];
        const float h=now-g.t;
        if(h<=0.f)continue;
        // Form a broad refractory glow at the rim and a moving, brighter
        // pocket a fraction of a second farther into the ejected fuel.
        float fuel=ramp(h/4.16f)*ramp((109.16f-5.f*j-h)/38.f);
        float pop=std::exp(-std::pow((h-2.987f)/3.113f,2.f));
        float ips=.893f+.171f*std::sin(.286f*h+g.phase)+.129f*std::cos(.44f*h-2.1f*g.phase);
        float glow=fuel*ips+.68f*pop;
        float x=g.x+(10.f-g.x)*(.75f*ramp(h/5.67f));
        auto tr=[&](auto v){return v.w+x*v.x+g.y*v.y+g.z*v.z;};
        auto &body=pose[g.part];
        float px=tr(body.a),py=tr(body.b),pz=tr(body.c);
        float gain=j<2?1.f:.46f;
        float size=g.r*(j<2?1.32f:1.04f);
        if(j<2)for(unsigned i=0u;i<start;i++){
            const auto &e=row[16u+i];
            if(int(e.info.z+.25f)!=11||int(e.info.x+.25f)!=370+j)continue;
            float swept=.44f+.115f*ramp((h-3.f)*.052f)+.031f*std::sin(.71f*h+g.phase);
            px=e.a.x+swept*e.rgbGain.x;
            py=e.a.y+swept*e.rgbGain.y;
            pz=e.a.z+swept*e.rgbGain.z;
            float tail=ramp((h-87.f)/51.f);
            glow=.64f*glow+.72f*e.rgbGain.w*(1.f-.78f*tail);
            break;
        }
        float flicker=.947f+.117f*std::sin(h*1.287f+g.phase)+.091f*std::sin(h*2.319f-2.f*g.phase);
        float heat=glow*gain*ramp((pz-.25f)*.23f)*ramp(h*.5f);
        if(heat<.003f)continue;
        float power=heat*size*size*15.37f*flicker;
        float hot=ramp((heat-.31f)*.71f);
        auto &light=row[16u+count++];
        light.a={px,py,pz,size};
        light.b={0.f,0.f,1.f,h/24.f};
        light.rgbGain={1.f,.201f+.145f*hot,.029f+.064f*hot,power};
        light.info={float(372+j),float(g.part),16.f,1.f};
    }
}
}

