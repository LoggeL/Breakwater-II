// e.a.xyz + (-4,.89,3) is the moving lip. Distances are local metres,
// sampled in 4D from an obstacle-aware wave solve. Each temporal tile is
// separately clamped to cell centres, so trilinear taps cannot wrap in time.
namespace bayImpulse10 {
#ifdef __METAL_VERSION__
#define PULSE inline
using V=float3;using Tex=texture3d<float>;
PULSE float mn(float a,float b){return min(a,b);}
PULSE float mx(float a,float b){return max(a,b);}
PULSE float root(float x){return sqrt(x);}
PULSE float abs0(float x){return abs(x);}
PULSE float exp0(float x){return exp(x);}
PULSE float sc(float a,float b,float x){return smoothstep(a,b,x);}
PULSE float frac(float x){return fract(x);}
PULSE float4 eddy(Tex t,V p){return bwBillow10::micro(t,p);}
PULSE float2 cell(Tex tex,V uv){
    constexpr sampler lin(coord::normalized,address::clamp_to_edge,filter::linear);
    return tex.sample(lin,uv,level(0)).xy;
}
#else
#define PULSE DEVICE
using V=v3;using Tex=cudaTextureObject_t;
PULSE float mn(float a,float b){return fminf(a,b);}
PULSE float mx(float a,float b){return fmaxf(a,b);}
PULSE float root(float x){return sqrtf(x);}
PULSE float abs0(float x){return fabsf(x);}
PULSE float exp0(float x){return expf(x);}
PULSE float sc(float a,float b,float x){return smooth(a,b,x);}
PULSE float frac(float x){return x-floorf(x);}
PULSE float4 eddy(Tex t,V p){return billow::micro(t,p);}
PULSE float2 cell(Tex tex,V uv){return tex3D<float2>(tex,uv.x,uv.y,uv.z);}
#endif
PULSE float sat0(float x){return mn(1.f,mx(0.f,x));}
PULSE float inv(float x){return (x<0.f?-1.f:1.f)/mx(.000001f,abs0(x));}
PULSE float low(V a){return mn(a.x,mn(a.y,a.z));}
PULSE V tile(int i){return V(float(i&3)*.25f,float((i>>2)&3)*.25f,float(i>>4)*.2f);}
PULSE V localUV(V q){
    return V(mn(79.5f,mx(.5f,2.f*q.x))/320.f,mn(135.5f,mx(.5f,2.f*q.y))/544.f,mn(43.5f,mx(.5f,2.f*q.z))/220.f);
}
struct Pair{V a,b;float w;};
struct Cell{float p,d;};
PULSE Cell field(Tex tex,Pair frame,V x){
    V q=localUV(x);
    float2 a=cell(tex,frame.a+q),b=cell(tex,frame.b+q);
    return Cell{((a.x+(b.x-a.x)*frame.w)*255.f-128.f)/127.f,a.y+(b.y-a.y)*frame.w};
}
struct Plate{V tint;float x,y,depth;};
PULSE Plate fog(Tex tex,Tex gas,V bg,V eye,V ray,float limit,V ri,V up,V gaze,float focal,float width,
                  V sun,V origin,float t,float gain,float sampleTime){
    Plate ret={bg,0.f,0.f,limit};
    float gate=sc(.055f,.104f,t)*(1.f-sc(.314f,.439f,t));
    if(gate<.0001f||limit<.01f)return ret;
    V corner(-37.f,-34.f,-14.75f),span(40.f,68.f,22.f);
    V a=eye-origin-corner;
    V rcp(inv(ray.x),inv(ray.y),inv(ray.z));
    V lo=-a*rcp,hi=(span-a)*rcp;
    float first=mx(0.f,mx(mn(lo.x,hi.x),mx(mn(lo.y,hi.y),mn(lo.z,hi.z))));
    float last=mn(limit,mn(mx(lo.x,hi.x),mn(mx(lo.y,hi.y),mx(lo.z,hi.z))));
    if(last<=first)return ret;
    float z=(t-.050f)*200.f;
    Pair spanTime={tile(int(z)),tile(int(z)+1),frac(z)};
    V tint(0.f);
    float tr=1.f,depthSum=0.f,weight=0.f,gx=0.f,gy=0.f;
    // The high-frequency texture modulates deposition, never the arrival time.
    // Time steps come directly from the shutter and the moving hull clock.
    float ds=mx(.43f,(last-first)/145.f);
    float jitter=.11f+.78f*frac(.5f+sampleTime*.618033989f);
    float k=gate*gain;
    V sky=.543f*V(.729f,.847f,1.005f)*(1.f+.51f*mx(0.f,dot(ray,sun)));
    V fire=V(2.71f,1.13f,.261f)*(1.f-.56f*sc(.16f,.422f,t));
    float sec=inv(mx(.025f,dot(ray,gaze)));
    V tangent=ri-gaze*(dot(ray,ri)*sec);
    V bitangent=up-gaze*(dot(ray,up)*sec);
    for(float s=first;s<last;s+=ds){
        float w=mn(ds,last-s);
        float dist=s+jitter*w;
        V pos=a+ray*dist;
        float bounds=sc(.2f,1.34f,mn(low(pos),low(span-pos)));
        if(bounds<.001f)continue;
        Cell state=field(tex,spanTime,pos);
        float strength=abs0(state.p);
        if(strength<.048f&&state.d<.094f)continue;
        V p=pos+corner;
        float nearGate=sc(.08f,.96f,dist);
        float path=k*w*nearGate*bounds;
        float d2=dot(p,p);
        float range=root(mx(.001f,d2));
        if(strength>.048f){
            // Central finite differences along the image-plane axes give the
            // transverse index gradient. This includes secondary wave fronts.
            V dr=tangent*.3125f,du=bitangent*.3125f;
            float dx=field(tex,spanTime,pos+dr).p-field(tex,spanTime,pos-dr).p;
            float dy=field(tex,spanTime,pos+du).p-field(tex,spanTime,pos-du).p;
            float spanGain=1.6f*path*sat0(1.f-dist/limit)*sc(.048f,.118f,strength);
            gx+=dx*spanGain;gy-=dy*spanGain;
        }
        if(state.p>-.08f&&state.d<.094f)continue;
        float4 puff=eddy(gas,p*.704f+V(.732f,-.335f,-.84f)*t);
        V twist=V(puff.y,puff.z,puff.w);
        float4 fine=eddy(gas,p*3.59f+twist*.568f+V(1.37f,.55f,-2.52f)*t);
        float broken=sc(-.524f,.584f,puff.x+.897f*puff.z+.64f*fine.x+.33f*fine.y);
        float lace=sc(-.46f,.49f,puff.w+.63f*fine.w-.17f*fine.z);
        float speck=.017f+broken*(.345f+1.876f*lace);
        // From the two F0 burner centres at the measured lip crossing.
        float aft=pos.y-34.f-(16.21f-46.f*t);
        float h=p.z+.007f*p.x-.020f*p.y+13.74f;
        float dx=mn(abs0(p.x+15.7f),abs0(p.x+19.2f));
        float taper=1.62f+.096f*mx(0.f,aft);
        float wake=exp0(-(dx*dx+(h-3.57f)*(h-3.57f))/(taper*taper));
        wake*=sc(-.88f,2.4f,aft)*(1.f-sc(.266f,.398f,t));
        float4 cloud=eddy(gas,p*.211f+V(.34f,-.21f,1.04f)*t);
        float cellHumidity=sc(-.424f,.45f,cloud.w+.62f*cloud.y+.229f*puff.x);
        float humidity=sc(6.11f,14.7f,range)*(1.f-.85f*sc(.263f,.369f,t));
        humidity*=(.31f+.77f*sc(.78f,6.53f,dist))*(1.f-.898f*wake);
        humidity*=.16f+1.86f*cellHumidity*cellHumidity;
        float mist=sc(.093f,.344f,-state.p);
        float dust=state.d*sc(.093f,.49f,state.d);
        float m=.128f*humidity*mist*(.124f+.97f*speck);
        float g=.113f*dust*(.097f+1.02f*speck);
        float total=m+g;
        if(total<.00002f)continue;
        float alpha=1.f-exp0(-total*path);
        float sunlit=1.f-.35f*sc(8.f,31.f,range);
        float forward=sat0(.5f-.5f*dot(ray,p)/range);
        V warm=fire*((.082f+.918f*forward*forward)*sunlit);
        V scatter=(sky*1.56f+warm*.797f)*m+(sky*V(.413f,.353f,.326f)+warm*.444f)*g;
        tint+=scatter*(tr*alpha/total);
        depthSum+=dist*tr*alpha;
        weight+=tr*alpha;
        tr*=1.f-alpha;
        if(tr<.002f)break;
    }
    float bound=3.85f*width/1920.f;
    float amp=.00254f*focal*sec;
    float compress=bound/root(bound*bound+amp*amp*(gx*gx+gy*gy));
    ret.x=amp*gx*compress;ret.y=amp*gy*compress;
    ret.depth=weight>.00001f?mn(limit,depthSum/weight):limit;
    ret.tint=bg*tr+tint;
    return ret;
}
#undef PULSE
} // namespace bayImpulse10

// Soft contact shadows below the two gun mounts. Integrate along the
// illumination ray in world space before adding self-emission and scatter.
// The dense first few hundred metres of a wake use the same moving arc
// as column10, so a change of lens doesn't change the light on the steel.
namespace stackLight10 {
using namespace bayImpulse10;
#ifdef __METAL_VERSION__
#define FLUX inline
FLUX V xyz(float4 p){return p.xyz;}
#else
#define FLUX DEVICE
FLUX V xyz(float4 p){return from4(p);}
#endif
FLUX float density(V point,V sun,Event10 e){
    int id=int(e.info.x+.25f),kind=int(e.info.z+.25f);
    bool vent=id==340||id==341,active=kind==3||kind==5;
    if((!active&&kind!=12)||(!vent&&id!=43&&id!=14))return 0.f;
    float age=e.b.w;
    V p=point-xyz(e.a);
    float d2=dot(p,p);
    if(d2>=368640.f || age<=0.f)return 0.f;
    float gain=e.rgbGain.w*(id==14?.235f:1.f)*(1.f-sc(176400.f,368640.f,d2));
    V line=xyz(e.b),arc=xyz(e.rgbGain);
    float radius=e.a.w,cap=e.info.w,run=1.f;
    if(active){
        float t=mx(age-(vent?.008f:id==43?.096f:.051f),0.f);
        float growth=1.f-exp0(-3.17f*t);
        float height=(vent?105.f:id==43?168.f:199.f)*growth;
        line=V((vent?-78.f:-36.f)*growth*growth,(vent?-17.f:-11.f)*growth,height);
        arc=V(6.f,-4.f,3.f)*growth;
        radius=(vent?25.f:id==43?42.f:52.f)*growth+2.f;
        cap=radius*(vent?1.67f:1.55f);
        gain*=sc(0.f,.31f,t)*(1.f-sc(vent?.30f:1.03f,vent?.84f:1.76f,age));
    }else{
        // Ignore the distant thin tail. Keep the four samples concentrated
        // close to the moving socket even when the wake has grown very long.
        run=mn(1.f,(vent?165.f:268.f)/root(mx(dot(line,line),1.f)));
        gain*=id==43?1.f-.35f*sc(1.922f,2.148f,age):1.f;
    }
    if(gain<=.0001f)return 0.f;
    float integral=0.f;
    for(int k=0;k<4;k++){
        float s=(.085f+.227f*float(k))*run;
        V center=line*s+arc*(4.f*s*(1.f-s)*(1.78f-1.56f*s));
        float r=radius+(cap-radius)*(s*(1.39f-.39f*s));
        V delta=center-p;
        float z=dot(delta,sun);
        float dz2=dot(delta,delta);
        // Analytic optical path through softened, overlapping billows.
        // A wider angular lobe handles the skylight under the column.
        float width=1.27f*r+.081f*mx(z,0.f);
        float d=mx(0.f,dz2-z*z)/(width*width);
        float direct=(1.f-sc(.0f,2.65f,d))*sc(-.7f*r,.75f*r,z);
        float sky=(1.f-sc(0.f,8.35f,dz2/(r*r)))*sc(-1.3f*r,.44f*r,delta.z);
        integral+=(.92f*direct+.65f*sky)*(1.f-.40f*s);
    }
    return gain*integral;
}
FLUX V filterLight(V c,float depth){
    if(depth<=0.f)return c;
    // Keep hot metal and tracer returns, quench mostly reflected sunlight.
    float lit=1.f-sc(.84f,4.7f,mx(mx(c.x,c.y),c.z));
    // Multiply only the reflected fraction. A dark surface has
    // relatively more indirect light and self-emission left.
    float litSteel=sc(.007f,.244f,c.y*.72f+c.z*.28f);
    float ember=sc(.01f,.56f,c.x-1.39f*c.y);
    float wash=(1.f-exp0(-depth*1.11f))*lit*(.593f+.407f*litSteel)*(1.f-.61f*ember);
    return c*(V(1.f,1.f,1.f)-V(.863f,.846f,.813f)*wash);
}
#undef FLUX
} // namespace stackLight10


