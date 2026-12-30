// The same physical light locations are used by both surface shaders and
// by the shadow selector. Dimensions are in metres, ages in simulation time.
#ifdef __METAL_VERSION__
#define LAMP10 inline
namespace brass10 {
using P=float3;
using Slot=Event10;
LAMP10 P xyz(float4 p){return p.xyz;}
LAMP10 float sw(float a,float b,float x){return smoothstep(a,b,x);}
LAMP10 float abs0(float x){return abs(x);}
LAMP10 P normalized(P d){return norm10(d);}
LAMP10 float ex(float x){return exp(x);}
LAMP10 float clip(float x){return saturate(x);}
LAMP10 float base(float x){return floor(x);}
LAMP10 float root(float x){return sqrt(x);}
#else
#define LAMP10 __device__ __forceinline__
namespace bw {namespace brass10{
using P=v3;
using Slot=Event10;
LAMP10 P xyz(float4 p){return from4(p);}
LAMP10 float sw(float a,float b,float x){return smooth(a,b,x);}
LAMP10 float abs0(float x){return fabsf(x);}
LAMP10 P normalized(P d){return unit(d);}
LAMP10 float ex(float x){return expf(x);}
LAMP10 float clip(float x){return sat(x);}
LAMP10 float base(float x){return floorf(x);}
LAMP10 float root(float x){return sqrtf(x);}
#endif
struct Lamp{P pos; float radius; P flux;};
LAMP10 P local(P v,P x,P y,P z){return P(dot(v,x),dot(v,y),dot(v,z));}
LAMP10 P socket(P origin,P x,P y,P z){
    return origin-x*231.f-y*158.f+z*68.155f;
}
// S2 first loses one plug, then the magazine vents through the bearing.
// The right and left runs are on different shutter samples.
LAMP10 Lamp scar(P origin,P x,P y,P z,float age){
    float flash=ex(-age*18.6f);
    P hot=origin-x*189.23f-y*182.54f+z*82.07f;
    float power=(27.6f+73.3f*flash)*(1.f-sw(.065f,.198f,age));
    return Lamp{hot,8.1f+3.1f*flash,P(1.f,.018f+.032f*flash,.0018f+.007f*flash)*power};
}
LAMP10 Lamp chamber(P origin,P x,P y,P z,float age){
    float up=sw(.094f,.39f,age);
    float first=sw(.092f,.172f,age);
    float t=age-.113f;
    P hot=socket(origin,x,y,z)+z*(15.1f+41.83f*up)-y*(11.7f+up*4.8f)+x*(9.f-14.9f*up);
    float power=first*(7.7f+23.5f*ex(-3.74f*t))*(1.f-sw(.319f,1.18f,age));
    P c=mix(P(1.f,.36f,.118f),P(1.f,.146f,.025f),sw(.125f,.48f,age));
    return Lamp{hot,11.f+17.4f*first+6.78f*up,c*power};
}
LAMP10 Lamp leak(Slot e){
    float t=e.b.w;
    float r=sw(0.f,.097f,t);
    P hot=xyz(e.a)+xyz(e.b)*(e.a.w*(.82f+1.94f*r));
    float liftoff=sw(.0f,.026f,t)*(1.f-sw(.171f,.391f,t));
    return Lamp{hot,e.a.w*(1.07f+.76f*r),P(1.f,.291f,.052f)*((18.16f+18.47f*ex(-18.51f*t))*liftoff*e.rgbGain.w)};
}
// Integrate the long, repeated recessed lights on the two catapult rails.
// Their actual illuminated bounds are taken from material 44 in the mesh.
// Local view directions keep the highlight attached to moving wings.
LAMP10 P rails(P loc,P normal,P eye,P albedo,float rough,float metal,float stamp){
    if(loc.z> -2.57f||loc.z< -23.15f||abs0(loc.x+151.25f)>49.f)return P(0.f);
    float cut=(1.f-sw(1105.f,1133.f,stamp))+.195f*sw(1108.f,1111.5f,stamp)*(1.f-sw(1112.5f,1119.f,stamp));
    if(cut<=0.f)return P(0.f);
    float nv=clip(dot(normal,eye));
    P mirror=normal*(2.f*nv)-eye;
    float roof=-2.77f-loc.z;
    float open=sw(-.13f,1.4f,roof);
    float turn=1.f-nv;
    P fresnel=mix(mix(P(.043f),albedo,metal),P(.76f),turn*turn*turn*turn*turn);
    P result(0.f);
    for(int side=0;side<2;side++){
        float x=(side?-142.08f:-160.42f)-loc.x;
        float z=roof;
        float distance=root(x*x+z*z+.013f);
        float glide=clip(.5f+.5f*mirror.y);
        float target=loc.y+distance*mirror.y/(.34f+root(.063f+4.f*(1.f-glide)*glide));
        float row=base(clip((-target-88.62f)/140.4f)*8.f+.5f);
        float center=-88.62f-17.55f*row;
        float y=center+11.48f*(clip(.5f+(target-center)/11.48f)-.5f)-loc.y;
        P line=normalized(P(x,y,z));
        float sigma=.020f+.36f*rough*rough;
        float width=sigma*sigma+.145f/(1.f+distance*distance+y*y);
        float spec=clip(dot(line,mirror));
        float streak=ex(-.927f*(1.f-spec)/width)*clip(.49f/(.34f+distance*root(width)));
        float weight=clip(dot(normal,normalized(P(x,y*.15f,z))));
        float horizon=sw(-241.f,-219.f,loc.y)*(1.f-sw(-96.f,-78.f,loc.y));
        float fill=horizon*weight/(1.f+.183f*distance);
        result+=fresnel*(2.37f*streak*.56f)+albedo*((1.28f-.516f*metal)*fill);
    }
    return result*P(1.f,.821f,.589f)*(cut*open);
}
} // brass10
#ifndef __METAL_VERSION__
}
#endif
#undef LAMP10

