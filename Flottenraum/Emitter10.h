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
// Anvil. The hot spall train is sampled through an oblique volume. Its
// transmittance stops at the actual steel surface, also along mirrored rays.
#ifdef __METAL_VERSION__
LAMP10 float grainCrown(P x){return noise10(x);}
#else
LAMP10 float grainCrown(P x){return grain(x);}
#endif
LAMP10 P entry10(P eye,P ray,float stop,Slot e){
    int id=int(e.info.x+.25f);
    if(id!=360&&id!=362&&id!=366)return P(0.f);
    bool top=id==366,entry=id==360;
    float age=e.b.w*24.f;
    float hot=e.rgbGain.w;
    float energy=hot/(entry?4220.f:top?27760.f:5929.f);
    float radius=e.a.w;
    if(entry)energy*=1.f-sw(1.48f,3.47f,age);
    P center=xyz(e.a);
    P d=normalized(xyz(e.b));
    P a=center-eye;
    P across=normalized(cross(d,P(.127f,.076f,1.f)));
    P up=cross(across,d);
    float line=dot(a,ray);
    if(line<0.f||line>stop+radius*5.f)return P(0.f);
    P r=ray*line-a;
    if(dot(r,r)>radius*radius*26.f)return P(0.f);
    float inv=1.f/radius;
    float sides=entry?.85f:top?2.54f:1.04f;
    float axial=entry?1.31f:top?1.86f:1.81f;
    P q=local(r,across,up,d)*P(inv/sides,inv/sides,inv/axial);
    P w=local(ray,across,up,d)*P(inv/sides,inv/sides,inv/axial);
    float scale=1.f/dot(w,w);
    float place=-dot(q,w)*scale;
    q+=w*place;
    float gap=dot(q,q);
    if(gap>3.74f)return P(0.f);
    float chord=root((3.75f-gap)*scale);
    float t=line+place;
    float visible=clip(.5f+.5f*(stop-t)/chord);
    if(visible<=0.f)return P(0.f);
    float dt=.25f*chord*visible;
    P fall(0.f);
    for(int k=0;k<8;++k){
        float z=(float(k)+.5f)*dt-chord;
        P p=q+w*z;
        P s=p*P(3.71f,5.86f,6.51f)+P(-.157f*age,.153f*age,.421f*age);
        float n=.68f*grainCrown(s)+.32f*grainCrown(s*2.39f);
        float density=dot(p,p);
        float roll=1.f-sw(1.47f,3.54f,density);
        float c=ex(-density*(top?.91f:1.19f))*roll;
        float mist=c*(.48f+1.17f*n)*(top?.081f:entry?.43f:.274f);
        float inner=c*c*sw(.317f,.743f,n);
        float gas=top?0.f:inner*(entry?7.04f:1.14f);
        float core=top?0.f:ex(-density*8.f)*roll*(entry?15.6f:1.92f);
        fall+=P(1.f,.566f,.243f)*mist+P(1.f,.383f,.108f)*gas+P(1.f,.84f,.631f)*core;
    }
    return fall*(dt*inv*energy);
}
// Incandescent lip at the leading skin. The two shot headings cross
// different armour panels. Only the occupied metal in the first few metres
// of the flight receives this narrow, cooling mark.
LAMP10 P entryLip(P color,P p,Slot e){
    float age=e.b.w*24.f;
    if(age<=-.04f||age>=6.96f)return color;
    P d=normalized(xyz(e.b));
    P a=p-(xyz(e.a)+d*7.13f);
    if(dot(a,a)>123.f)return color;
    float along=dot(a,d);
    P v=a-d*along;
    P tangent=normalized(cross(d,P(.0f,0.f,1.f)));
    P b=local(v,tangent,cross(tangent,d),d);
    b.z=along;
    float grit=grainCrown(b*1.72f)*.29f+grainCrown(b*.416f)*.71f;
    float rho=root(dot(v,v)+.0001f)+2.21f*(grit-.51f);
    float gate=sw(-.04f,.3f,age)*(1.f-sw(3.21f,6.96f,age));
    float lip=(1.f-sw(3.36f,5.08f,rho))*sw(-2.87f,-1.73f,along)*(1.f-sw(3.f,10.f,along))*gate;
    float hot=sw(.75f,1.96f,rho)*(1.f-sw(2.34f,3.83f,rho))*(2.73f+.88f*grit)+.27f;
    float core=ex(-.32f*age);
    P hue=mix(P(1.f,.039f,.0015f),P(1.f,.398f,.07f),core*core);
    return color*(1.f-.92f*lip)+hue*(hot*lip*(1.12f+4.31f*core));
}
} // brass10
#ifndef __METAL_VERSION__
}
#endif
#undef LAMP10

