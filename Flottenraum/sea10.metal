// Primary water and submerged light transport. Distances are in metres.
// The loaded pressure field and 5 hulls share their time coordinate. Geometric
// waves are separately advected to keep the surface mobile between samples.
#define WATER10
inline float4 tideSample10(texture3d<half> volume,float2 p,float slice){
    constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
    float3 q=float3((p.x+2048.f)*(1.f/4096.f), (p.y+2880.f)*(1.f/4032.f),slice*(1.f/224.f));
    return float4(volume.sample(s,q+float3(.5f/384.f,.5f/288.f,.5f/224.f),level(0)));
}
inline float3 wind10(float2 p,float t){
    // A broad-band uncorrelated swell, gravity dispersion and analytic slopes.
    float3 res=0;
    float2 d=float2(.501f,-.8655f);
    float len=144.f,amp=.748f;
    float ch=1.f;
    float2 local=p;
    for(int k=0;k<6;k++){
        float w=2.f*M_PI_F/len;
        float phase=w*dot(local,d)-t*sqrt(9.81f*w)+k*1.713f;
        float s=sin(phase),c=cos(phase);
        res+=amp*float3(s+.149f*s*s,d*(w*c*(1.f+.298f*s)));
        local-=d*(amp*c*.75f);
        float m=.345f+sin(7.21f*k)*.97f;
        ch=-ch;
        d=float2(cos(m*ch+1.314f),-sin(m*ch+1.314f));
        len*=.638f;amp*=.708f;
    }
    return res;
}
inline float2 ripple10(float2 p,float t,float radius,float2 current){
    float2 res=0;
    float f=1.338f,steep=.074f;
    float2 q=p-current*(.8f+.17f*sin(t*.71f));
    for(int j=0;j<9;j++){
        float k=float(j);
        float angle=1.09f+.73f*sin(k*9.711f)+.67f*cos(k*7.58f);
        float2 n=float2(cos(angle),-sin(angle));
        float r=f*radius;
        float phase=f*dot(q,n)-t*sqrt(9.81f*f)+k*2.15f;
        float s=sin(phase),c=cos(phase);
        float a=steep*rsqrt(1.f+r*r*.385f);
        res+=n*a*c*(.75f+.395f*s);
        q+=n*(.078f/f*c);
        steep*=.91f;f*=1.619f;
    }
    return res;
}
inline float plane10(float3 eye,float3 r){
    if(r.z>=-.00001f)return 1.e15f;
    float q=r.z*r.z-eye.z*(1.f/3185500.f)*(1.f-r.z*r.z);
    if(q<0)return 1.e15f;
    return 2.f*eye.z/(sqrt(q)-r.z);
}
inline float3 submerge10(constant Uniform10 &u,float3 eye,float3 ray,float limit,float3 body,float localHeight){
    float t=u.stamp.z;
    float d=max(.1f,localHeight-eye.z);
    float fade=.34f*smoothstep(49.f,142.f,t)+.66f*smoothstep(77.f,183.f,t);
    float upward=smoothstep(-.86f,.57f,ray.z);
    float surface=exp(-d*.0054f);
    float3 blue=mix(float3(.003,.022,.038),float3(.036,.163,.232),upward*upward*surface);
    float3 waterLight=float3(.0009f,.008f,.016f)+blue*(.34f+.654f*surface);
    float sun=pow(saturate(dot(ray,u.sun.d_power.xyz)),13.f);
    waterLight+=float3(.051,.149,.158)*sun*surface;
    float3 pp=eye+ray*min(limit,2020.f);
    float shaft=noise10(float3(pp.xy*.006f-pp.z*float2(.004f,-.003f),t*.064f));
    waterLight*=.837f+.31f*shaft;
    // Diffuse shafts projected through the moving surface. Accumulation
    // stops at the near hull so the background never shines through steel.
    float range=min(1930.f,limit);
    float bands=0.f;
    float3 sunAxis=float3(.413f,-.351f,0.f);
    for(int k=0;k<4;k++){
        float3 o=eye+ray*(range*(.085f+.243f*k));
        o=o-sunAxis*o.z;
        float3 u=float3(o.x*.0094f+t*.012f,o.y*.0072f-t*.0026f,t*.013f);
        float broad=noise10(u),fine=noise10(u*3.1f+float3(.63f*broad,.19f*t,-.28f));
        bands+=smoothstep(.41f,.84f,broad*.729f+fine*.271f)*.25f;
    }
    float veil=(.385f+.615f*upward)*smoothstep(16.f,115.f,d);
    waterLight*=.92f+.08f*shaft+.087f*bands;
    waterLight+=float3(.0019f,.015f,.024f)*(.18f+bands)*veil*smoothstep(0.f,1020.f,range);
    float3 color=waterLight;
    if(limit<1.e5f){
        float depth=max(0.f,localHeight*(1.f-smoothstep(58.f,200.f,limit))-pp.z);
        float3 a=exp(-limit*float3(.00126,.00059,.000525));
        float3 c=body*float3(.137,.578,.742)*exp(-depth*.00095f);
        c*=.93f+.13f*bands;
        float3 steel=mix(c,float3(.006,.026,.037),.148f*fade);
        color=waterLight*(1.f-a)+steel*a*1.8f;
        float shine=pow(saturate(1.f-depth*.00216f),2.f);
        color+=float3(.01,.033,.038)*shine*(.5f+.5f*shaft);
    }
    // Suspended particulate at fixed world positions on several depth shells.
    for(int i=0;i<4;i++){
        float dist=17.f+18.52f*i*i;
        float3 p=eye+ray*dist;
        float3 sp=p*(1.f/(.56f+.5f*i));
        sp.z+=t*(.09f+.02f*i);
        sp.x-=.22f*sin(t*.34f+float(i));
        uint2 ij=uint2(int2(floor(sp.xy)));
        uint h=ij.x*31571u+ij.y*112579u;
        float r=rnd10(h+9037u);
        float2 v=fract(sp.xy)-float2(.173f+.613f*rnd10(h),.173f+.613f*rnd10(h+371u));
        float air=exp(-dot(v,v)*(195.f+i*55.f))*(1.f-smoothstep(.32f,.92f,abs(sin(sp.z+r*431.f))));
        color+=float3(.008,.025,.03)*air*(.19f+.81f*r)*float(r>.93f);
    }
    return color*(1.16f-.632f*fade);
}
// Wind-shredded surface of the aerated bore. Both the intersection
// and its refinement use the same local elevation. The extra relief stays
// below two metres and fades into the undisturbed FFT spectrum.
inline float shortCap10(float2 p,float h,float t){
    if(t<5.7f || h<19.f)return 0.f;
    float2 q=float2(p.x-5.67f*t,p.y+t*(66.81f-.157f*t));
    float low=noise10(float3(q*.052f,t*.613f));
    float high=noise10(float3(q.x*.196f+.98f*low,q.y*.145f,t*1.263f));
    return smoothstep(5.7f,9.3f,t)*smoothstep(19.f,52.f,h)*(2.68f*low+1.23f*high-1.955f);
}
inline float4 surfaceSample10(texture3d<half> volume,float3 p,float slice,float t,bool wet){
    float4 a=wet?tideSample10(volume,p.xy,slice):float4(0);
    float3 w=wind10(p.xy,t);
    a.x+=w.x+shortCap10(p.xy,a.x,t);
    return a;
}
// Begin BOREWATER. These isolated footprints are kilometres beyond the
// principal flood. The closest point on the moving, wetted strip sets the
// phase of the outgoing gravity wave and the lifetime of entrained air.
namespace barrelWave10 {
struct Strip {
    float first,mid,dt,x,y,ux,uy,halfLength,breadth,mass,vx,vy;
};
constant Strip paths[11]={
    {10.464125f,10.844483f,0.005443f,-3817.920936f,-51.296561f,-0.974608f,-0.223919f,63.463417f,10.608263f,1.f,-3.663435f,0.318693f},
    {9.052021f,9.159542f,0.002696f,-3393.693068f,-58.992472f,-0.903539f,0.428506f,33.718641f,3.269247f,0.39f,-3.599787f,0.445546f},
    {9.234616f,9.373783f,0.003026f,-3223.798747f,-80.881382f,-0.995055f,0.099328f,39.626279f,4.159876f,0.34f,-3.344464f,0.434163f},
    {9.409373f,9.485499f,0.004911f,-3600.148345f,-391.418467f,-0.022485f,0.999747f,13.506882f,3.297312f,0.22f,-3.826147f,-0.186532f},
    {9.509343f,9.618083f,0.001671f,-3385.737187f,14.976664f,-0.3636f,0.931555f,15.185446f,15.f,0.41f,-3.494806f,0.638145f},
    {9.727783f,9.858468f,0.002681f,-3469.519491f,220.648219f,-0.847815f,-0.530292f,30.633394f,15.f,0.47f,-3.503771f,0.803357f},
    {10.113273f,10.215283f,0.003409f,-3488.078048f,-6.556139f,-0.95477f,0.297345f,16.144662f,15.f,0.42f,-3.447743f,0.520961f},
    {10.337199f,10.405126f,0.002462f,-3573.496845f,122.424741f,-0.373945f,-0.927451f,23.022789f,11.807699f,0.33f,-3.759312f,0.783432f},
    {11.98619f,11.992805f,0.000019f,-4022.383195f,-169.241844f,-0.761449f,-0.648225f,21.568111f,3.819007f,0.29f,-4.0676f,0.263533f},
    {12.540185f,12.625181f,0.001578f,-3828.317441f,-59.913259f,0.003651f,0.999993f,13.688262f,15.f,0.63f,-3.601397f,0.38612f},
    {17.195954f,17.280975f,0.000868f,-4979.600549f,53.619314f,-0.995151f,0.098363f,75.667223f,12.795614f,1.04f,-4.426076f,0.599699f},
};
struct Wash {float height,foam,gx,gy,shade;};
inline bool inFootprints(float x,float y,float t){
    return t>9.052f && t<25.f && y>-614.f && y<451.f &&
           ((t<20.25f && x>-4250.f && x<-2920.f) ||
            (t>17.195f && x>-5330.f && x<-4620.f));
}
// A ray samples at most a handful of strips. Build a conservative mask
// only once for all the steps, so untouched water takes its normal path.
inline unsigned candidates(float x,float y,float t,float margin){
    if(!inFootprints(x,y,t))return 0u;
    int start=x<-4490.f?10:0;
    int stop=start==10?11:10;
    unsigned mask=0u;
    for(int k=start;k<stop;k++){
        Strip s=paths[k];
        float age=t-s.first;
        if(age<=0.f || age>7.5f)continue;
        float px=x-s.x-s.vx*age,py=y-s.y-s.vy*age;
        float arc=px*s.ux+py*s.uy;
        float reach=s.breadth+34.f+age*16.f+margin;
        if(abs(arc)<=s.halfLength+reach&&abs(px*s.uy-py*s.ux)<=reach)mask|=1u<<k;
    }
    return mask;
}
inline Wash field(float x,float y,float t,unsigned mask){
    Wash w={0.f,0.f,0.f,0.f,0.f};
    while(mask!=0u){
        unsigned k=ctz(mask);
        mask&=mask-1u;
        Strip s=paths[k];
        float age=t-s.first;
        float px=x-s.x-s.vx*age,py=y-s.y-s.vy*age;
        float arc=px*s.ux+py*s.uy;
        float edge=max(-s.halfLength,min(s.halfLength,arc));
        float a=t-s.mid-s.dt*edge;
        if(a<=0.f)continue;
        float dx=px-edge*s.ux,dy=py-edge*s.uy;
        float d=sqrt(dx*dx+dy*dy+2.25f);
        float mass=s.mass;
        float radius=.63f*s.breadth+(7.4f+5.7f*mass)*a+(3.6f+6.9f*mass)*(1.f-exp(-4.3f*a));
        float spread=2.76f+1.93f*mass+.46f*a;
        if(d>radius+4.f*spread)continue;
        // Erode the fronts along the strip rather than drawing a circular ring.
        float fold=sin(.184f*px-.116f*py+.88f*a);
        float rag=sin(.068f*px+.273f*py+.7f*fold-1.42f*a);
        float corr=.46f*fold+.54f*rag;
        float q=(d-radius+2.41f*corr)/spread;
        float fade=smoothstep(0.f,.174f,a)*(1.f-smoothstep(3.45f,7.44f,age));
        float core=1.f-smoothstep(-1.25f,.54f,q);
        float front=exp(-q*q*.78f);
        float trough=exp(-(q+1.89f)*(q+1.89f)*.76f);
        float back=exp(-(q+3.68f)*(q+3.68f)*1.13f);
        float gain=mass*fade*(1.9f+.35f*corr)*exp(-.242f*a);
        w.height+=gain*(front-.51f*trough+.35f*back-.22f*core);
        float derivative=gain*(-1.56f*q*front+.775f*(q+1.89f)*trough-.791f*(q+3.68f)*back)/(spread*d);
        w.gx+=dx*derivative;
        w.gy+=dy*derivative;
        float air=fade*(.37f+.63f*mass)*exp(-.278f*a)*(.88f+.22f*corr);
        w.foam=max(w.foam,air*(.59f*core+.59f*front+.36f*back));
        w.shade=max(w.shade,fade*mass*(.28f*core+.11f*front)*exp(-1.36f*a));
    }
    return w;
}
inline Wash sampleWash(float x,float y,float t){
    return field(x,y,t,candidates(x,y,t,0.f));
}
// Tear persistent froth into filaments with the current. Avoid steering
// the ocean's colour, reflectance or tide vector outside of the wake.
inline float froth(float3 p,float t,float foam){
    if(foam<.009f)return 0.f;
    float px=p.x+3.46f*t,py=p.y-.73f*t;
    float3 pos(.128f*px,.137f*py,.095f*p.z+.37f*t);
    float eddy=noise10(pos);
    float3 bent(.52f*px+.095f*py+2.6f*eddy,.44f*py-.094f*px+1.88f*eddy,.12f*p.z+.77f*t);
    float curl=noise10(bent);
    float lace=noise10(bent*2.35f+float3(1.2f*curl));
    float bubbles=.41f*(eddy-.5f)+.41f*(curl-.5f)+.27f*(lace-.5f);
    return foam*(.22f+1.49f*smoothstep(-.21f,.164f,bubbles));
}
} // namespace barrelWave10
// Diffracted contact waves tied to the same sampled drum as the primary hit.
// Work in the tilted drum frame. Short wind waves scatter off the rim, then
// drift downwind. Wetting vanishes as the pressure front clears the deck.
namespace bellRipple10 {
struct Water {float h,u,v;};
inline Water sample(float x,float y,float z,float t,float4 bell,float4 axis){
    Water empty={0.f,0.f,0.f};
    x-=bell.x;y-=bell.y;z-=bell.z;
    if(abs(x)>5.5f||abs(y)>5.5f||abs(z)>1.87f||axis.z<.39f)return empty;
    float height=x*axis.x+y*axis.y+z*axis.z;
    float hwet=smoothstep(-1.01f,-.351f,height)*(1.f-smoothstep(.57f,.96f,height));
    if(hwet<.0005f)return empty;
    float r=sqrt(max(.002f,x*x+y*y+z*z-height*height));
    float off=r-1.566f;
    if(off>3.64f||off<-.56f)return empty;
    float d=max(0.f,off);
    float ax=x/r,ay=y/r;
    float gust=.55f*ax-.84f*ay;
    float head=.18f+.65f*smoothstep(-.9f,.61f,-gust)+.17f*smoothstep(.1f,1.35f,abs(bell.w));
    float crossWind=.844f*ax+.53f*ay;
    float swell=sin(t*3.925f+4.31f*crossWind+gust*.86f);
    float sm=sin(t*5.841f+.87f*swell-9.17f*gust+3.19f*crossWind);
    float run=1.f+.77f*gust-.15f*crossWind;
    float phase=d*(11.7f-.61f*gust)-10.71f*t+3.61f*gust+1.11f*swell;
    float wave=.7f*cos(phase)+.3f*sin(phase*1.72f-t*2.7f+1.45f*sm);
    float closeRate=1.f-smoothstep(.27f,3.54f,d);
    float slide=hwet*(.75f+.25f*sm)*(.89f+.11f*swell);
    float caress=.061f*exp(-d*10.18f)*(.75f+.47f*head);
    float ridge=(.0119f+.0287f*head)*wave*exp(-d*(1.46f-.58f*gust))*closeRate;
    float edge=exp(-d*(4.12f+.91f*sm-.82f*run));
    Water outv={(ridge+caress)*slide,slide*edge*head,edge*hwet*.35f};
    return outv;
}
inline barrelWave10::Wash detail(float3 p,float t,float4 bell,float4 axis,float pixel){
    barrelWave10::Wash outv={0.f,0.f,0.f,0.f,0.f};
    if(pixel>.29f)return outv;
    Water g=sample(p.x,p.y,p.z,t,bell,axis);
    if(g.u<=0.f)return outv;
    float e=max(.018f,pixel*.73f);
    float fx=sample(p.x+e,p.y,p.z,t,bell,axis).h-sample(p.x-e,p.y,p.z,t,bell,axis).h;
    float fy=sample(p.x,p.y+e,p.z,t,bell,axis).h-sample(p.x,p.y-e,p.z,t,bell,axis).h;
    float cover=1.f-smoothstep(.067f,.28f,pixel);
    float3 flow=float3(p.x-bell.x-.22f*t,p.y-bell.y+.49f*t,(p.z-bell.z)*.58f+t*.42f);
    float foam=.58f*noise10(flow*4.85f)+.29f*noise10(flow*14.63f)+.13f*noise10(flow*33.1f);
    float norm=.5f*cover/e;
    outv.gx=fx*norm;
    outv.gy=fy*norm;
    outv.foam=cover*smoothstep(.414f,.716f,foam)*smoothstep(.021f,.43f,g.u)*.695f;
    // Short tangential wakes and the thin, broken aerated seam.
    float lead=.61f*noise10(flow*8.15f)+.39f*noise10(flow*2.7f);
    float pearls=noise10(flow*67.32f+float3(1.38f*lead,.91f*foam,.16f*t));
    float surf=smoothstep(.0081f,.12f,g.u)*smoothstep(.21f,.65f,.4f*lead+.28f*foam+.32f*pearls);
    float line=smoothstep(.062f,.316f,g.v)*(.46f+.54f*lead);
    float rim=cover*(.667f*surf+.37f*line)*smoothstep(.28f,.61f,.54f*pearls+.46f*foam);
    outv.foam=max(outv.foam,rim);
    outv.gx+=(pearls-.5f)*.38f*surf;
    outv.gy+=(lead-.5f)*.43f*surf;
    outv.shade=cover*g.v*(.93f+.6f*lead);
    return outv;
}
} // namespace bellRipple10

// End BOREWATER.
inline float locate10(float3 eye,float3 r,float end,float slice,float clock,texture3d<half> volume,bool wet,float4 bell,float4 axis){
    float len=plane10(eye,r);
    float high=wet?164.f:3.74f;
    // Find the first visible crossing. The slope bound is the measured one
    // of the half-height grid plus the maximum wind-wave gradient.
    if(eye.z<1550.f || wet){
        float lo=0.f,hi=min(4.8e4f,end);
        if(eye.z>high){if(r.z>=0)return len;lo=(high-eye.z)/r.z;}
        if(r.z<0.f)hi=min(hi,(-36.f-eye.z)/r.z);
        else if(r.z>.0001f)hi=min(hi,(high-eye.z)/r.z);
        if(wet){
            float2 inv=1.f/select(copysign(float2(.00001f),r.xy),r.xy,abs(r.xy)>.00001f);
            float2 aa=(float2(-2049.f,-2881.f)-eye.xy)*inv;
            float2 bb=(float2(2049.f,1153.f)-eye.xy)*inv;
            float2 near=min(aa,bb),far=max(aa,bb);
            float enter=max(lo,max(near.x,near.y)),leave=min(hi,min(far.x,far.y));
            // An oblique lens outside the pressure grid can already be
            // under the water where the ray enters. The atlas has no side
            // wall. Include the analytic wind band in the first bracket.
            float windLo=eye.z>3.74f && r.z<0.f ? (3.74f-eye.z)/r.z:0.f;
            if(leave<=enter || (r.z<0.f && eye.z+r.z*enter < -3.74f)){
                wet=false;lo=windLo;
            }else{
                lo=r.z<0.f || eye.z<=3.74f ? min(enter,windLo):enter;
                if(r.z>=0.f || eye.z+r.z*leave < -3.74f)hi=leave;
            }
        }
        // The extra strip is offshore. Include its freeboard, then sample
        // the same height at the bracket and during root refinement.
        unsigned rail=0u;
        if(clock>9.05f&&clock<25.f&&r.z<-.00001f&&eye.z>0.f){
            float3 crossing=eye-r*(eye.z/r.z);
            rail=barrelWave10::candidates(crossing.x,crossing.y,clock,-6.6f/r.z);
            float top=(6.6f-eye.z)/r.z;
            if(rail&&top<lo)lo=top>0.f?top:0.f;
        }
        float x=lo,prev=x,lastGap=0.f;
        float denom=1.f/max(.11f,(wet?3.29f:.377f)*length(r.xy)+abs(r.z));
        // Crossing a long, flat reach with a low eye used to exhaust the
        // march before it reached the bore. Use the resolved scale of the
        // 10.67 by 14 m pressure grid until close to the displaced surface.
        float reach=wet?smoothstep(5.7f,9.3f,clock)*(1.f-smoothstep(52.f,172.f,eye.z)):0.f;
        if(wet)reach=max(reach,smoothstep(-.48f,-.26f,clock)*(1.f-smoothstep(1.25f,2.5f,clock))*
                         smoothstep(8.f,24.f,eye.z)*(1.f-smoothstep(95.f,240.f,eye.z)));
        int budget=88+int(36.f*reach);
        // A grazing lens can see hundreds of metres through the trough
        // before the bore. Do not stop at the old 124 m wind-only limit.
        if(wet && clock>26.f && clock<39.f && eye.z<17.f && r.z<.14f)budget=701;
        if(hi>lo)for(int j=0;j<budget;j++){
            float3 p=eye+r*x;
            float z=wet?tideSample10(volume,p.xy,slice).x:0.f;
            if(rail)z+=barrelWave10::field(p.x,p.y,clock,rail).height;
            z+=bellRipple10::sample(p.x,p.y,p.z,clock,bell,axis).h;
            float gap=p.z-z;
            if(gap<4.2f || (clock>5.7f && z>19.f && gap<5.5f))
                gap-=wind10(p.xy,clock).x+shortCap10(p.xy,z,clock);
            if(gap<0.f){
                float a=prev,b=x,fa=lastGap,fb=gap;
                for(int k=0;k<6;k++){
                    float m=(a+b)*.5f;
                    float3 q=eye+r*m;
                    float fm=q.z-surfaceSample10(volume,q,slice,clock,wet).x;
                    if(rail)fm-=barrelWave10::field(q.x,q.y,clock,rail).height;
                    fm-=bellRipple10::sample(q.x,q.y,q.z,clock,bell,axis).h;
                    if(fm>0.f){a=m;fa=fm;}else{b=m;fb=fm;}
                }
                // At the waterline even a centimetre of quantization is
                // visible. Refine within the last positive/negative bracket.
                if(reach>0.f)return mix(a,b,saturate(fa/max(.000001f,fa-fb)));
                return .5f*(a+b);
            }
            prev=x;lastGap=gap;
            float step=max(wet?(gap>5.f?4.f:1.f):.47f,denom*max(.001f,gap-(gap>4.2f?2.82f:0.f)));
            if(reach>0.f && p.z>3.32f && gap>2.65f && x>32.f){
                // Keep the short march for nearby silhouettes and let a
                // shallow crossing actually reach the object depth.
                float margin=reach*smoothstep(3.32f,5.f,p.z)*smoothstep(2.65f,4.6f,gap);
                margin*=smoothstep(32.f,68.f,x)*smoothstep(20.f,75.f,hi-x);
                step=max(step,margin*(18.f-12.3f*smoothstep(1.7f,5.6f,z)));
            }
            // The final partial step matters at a floating hull. Otherwise
            // the quantized march leaves dry horizontal shelves in the keel.
            // If the entire interval to the first opaque hit was dry, never
            // let the flat-sea fallback overwrite that known foreground.
            if(x>=hi){if(end==hi)return 1.e9f;break;}
            x=min(hi,x+step);
        }
    }
    if(len<5.e4f&&len<end+405.f){
        float3 p=eye+r*len;
        float h=wind10(p.xy,clock).x;
        return max(.001f,len-h/max(.05f,-r.z));
    }
    return len;
}
inline float3 water10(constant Uniform10 &u,float3 eye,float3 r,thread float &end,float3 c,
                     depth2d<float> depth,texture2d<half> sky,texture3d<half> volume,texture2d_array<half> wind,const device Event10 *events,thread float4 &mirror,thread float4 &incident){
    float slice=u.stamp.w,t=u.stamp.z;
    bool wet=u.counts.w>0 && slice>.001f&&slice<222.99f;
    float level=wet?tideSample10(volume,eye.xy,slice).x:0.f;
    // The rays through a port can already be in the entrained foam
    // while the centre of the lens is still above the free surface.
    // Keep the first opaque hit for transmission and for the bubble pass.
    const bool bore=wet && u.randoms.w>-.58f && u.randoms.w<1.98f && eye.z-level<6.f;
    float clearance=eye.z-level;
    const float solid=end;
    const float3 solidColor=c;
    if(bore){
        clearance-=wind10(eye.xy,t).x+shortCap10(eye.xy,level,t);
        if(clearance<=.055f)return submerge10(u,eye,r,end,c,level);
    }else if(eye.z<level-1.6f)return submerge10(u,eye,r,end,c,level);
    float hit=locate10(eye,r,end,slice,t,volume,wet,u.bell,u.axis);
    float3 haze=float3(.436,.564,.67);
    if(hit>end || hit>=1.e9f){
        if(end>1.e6f){
            float angle=r.z+sqrt(max(0.f,eye.z)/3185500.f);
            c=mix(haze,c,smoothstep(-.035f,.138f,angle));
        }else if(end>22000)c=mix(c,haze,1.f-exp(-(end-22000)*.00007f));
    }else{
        end=hit;
        float3 p=eye+hit*r;
        float pixel=max(.01f,hit/u.camera.r_focal.w);
        float4 a=wet?tideSample10(volume,p.xy,slice):float4(0.f);
        float2 windSlope=oceanSlope10(wind,p.xy,t,pixel,a.zw);
        float2 grad=windSlope;
        if(wet && abs(p.x)<2051.f && p.y>-2890.f && p.y<1161.f){
            float2 dx=float2(6.6,0),dy=float2(0,7.5);
            grad.x+=(tideSample10(volume,p.xy+dx,slice).x-tideSample10(volume,p.xy-dx,slice).x)/13.2f;
            grad.y+=(tideSample10(volume,p.xy+dy,slice).x-tideSample10(volume,p.xy-dy,slice).x)/15.f;
        }
        barrelWave10::Wash spray=barrelWave10::sampleWash(p.x,p.y,t);
        barrelWave10::Wash collar=bellRipple10::detail(p,t,u.bell,u.axis,pixel);
        spray.gx+=collar.gx;spray.gy+=collar.gy;spray.shade+=collar.shade;
        grad.x+=spray.gx;grad.y+=spray.gy;
        spray.foam=barrelWave10::froth(p,t,spray.foam);
        if(spray.foam>a.y)a.y=spray.foam;
        float2 litGrad=grad;
        if(t>5.7f && a.x>19.f){
            // Extra normal variance on the overturning sheet. A true
            // finite difference carries the eroding lip into reflected sky.
            float2 dx=float2(1.35f,0),dy=float2(0,1.35f);
            float2 slope=float2(
                shortCap10(p.xy+dx,a.x,t)-shortCap10(p.xy-dx,a.x,t),
                shortCap10(p.xy+dy,a.x,t)-shortCap10(p.xy-dy,a.x,t));
            litGrad+=slope*.37f;
        }
        float3 n=normalize(float3(-litGrad,1.f));
        float nv=saturate(dot(n,-r)),nl=saturate(dot(n,u.sun.d_power.xyz));
        float3 refl=reflect(r,n);
        float openWater=smoothstep(.018f,.123f,refl.z)*smoothstep(.6f,3.8f,eye.z-level);
        refl.z=abs(refl.z);
        float3 env=skies10(refl,u.sun,sky,.65f);
        float shift=noise10(float3((p.xy-float2(t,-t)*3.9f)*.0061f,13.8f));
        env=mix(env,u.sun.haze_ambient.yzw,.18f+.36f*smoothstep(2.f,24.f,pixel));
        // The tall breaker hides the strip of bright sky reflected by
        // the nearer ripples. Trace the specular direction in the sampled
        // sea. A cone widens with distance so no atlas cell becomes a step.
        if(wet && t>26.f && t<39.f && hit<700.f && refl.y>-.11f && refl.z<.92f && a.x<11.f){
            float cover=0.f;
            float drift=4.f;
            float snow=0.f;
            for(int j=0;j<22;j++){
                float3 probe=p+refl*drift;
                float4 layer=tideSample10(volume,probe.xy,slice);
                float w=smoothstep(-1.f,.96f,(layer.x-probe.z)/(.81f+.046f*drift));
                w*=smoothstep(2.5f,14.f,layer.x);
                float best=max(w-cover,0.f);
                snow+=best*layer.y;
                cover+=best;
                drift=drift*1.112f+5.9f;
                if(probe.z>81.f||cover>.999f)break;
            }
            float ao=cover*(1.f-smoothstep(417.f,700.f,hit))*smoothstep(-.11f,.28f,refl.y)*(1.f-smoothstep(.71f,.918f,refl.z))*(1.f-smoothstep(6.f,11.f,a.x));
            float3 face=float3(.018f,.062f,.091f)*(.77f+.47f*shift)+float3(.13f,.181f,.206f)*snow;
            env=mix(env,face,(.718f+.125f*shift)*ao);
        }
        float F=.022f+.87f*P510(1.f-nv);
        float3 H=normalize(u.sun.d_power.xyz-r);
        float rough=.117f+.115f*smoothstep(1.f,16.f,pixel);
        float q=rough*rough;
        float gloss=q/(M_PI_F*square10(1.f+(q-1.f)*square10(saturate(dot(n,H))))+.000001f);
        float lit=visibility10(depth,u,p,n,nl);
        float3 sea=float3(.013,.054,.072)*(.63f+.31f*nl+.28f*shift);
        float v=.612f+.388f*lit;
        sea=mix(sea,env,F)*v;
        sea+=u.sun.color_sky.xyz*(gloss*lit*F*.32f);
        sea*=1.f-spray.shade;
        float dam=wet?smoothstep(4.14f,9.3f,t)*smoothstep(.72f,4.6f,a.x)*
                         smoothstep(.44f,1.90f,-a.w+.23f*abs(a.z)):0.f;
        float3 water=sea;
        if(dam<.999f){
            float3 drift=float3(p.xy-a.zw*1.7f-float2(3.1,-3.66)*t,p.z+t*2.88f);
            float q1=noise10(drift*.076f);
            float q2=noise10(drift*.213f);
            float q3=noise10(drift*.577f);
            float mod=.48f*q1+.32f*q2+.2f*q3;
            float crest=smoothstep(.203f,.405f,length(litGrad));
            float local=a.y*(.67f+.81f*mod);
            float coverage=smoothstep(.11f,.86f,local+.69f*(mod-.47f)*a.y);
            float abroad=smoothstep(.29f,.485f,length(grad))*smoothstep(.44f,.76f,mod);
            float foam=max(abroad*.8f,max(coverage,.235f*crest*mod));
            foam=max(foam,collar.foam);
            // Use the same warped coordinates as the long FFT band. Fade this
            // distant detail over the impact field and when subpixel at the horizon.
            float capView=smoothstep(.071f,.238f,-r.z)*smoothstep(971.f,2580.f,hit);
            float agitated=a.y+.083f*abs(a.x)+.065f*(abs(a.z)+abs(a.w));
            capView*=(1.f-smoothstep(.026f,.31f,agitated))*(1.f-smoothstep(10.f,23.f,pixel));
            if(capView>.001f){
                float2 axis=float2(.46f,-.8879f);
                float2 sh=float2(noise10(float3(p.xy*.00283f,t*.037f)),noise10(float3(p.xy*.00383f,19.f+t*.0151f)))-.5f;
                float2 offset=sh*98.f;
                float2 at=p.xy+offset;
                float footprint=pixel*.85f;
                float3 peak=oceanMode10(wind,0,at,footprint);
                float3 lee=oceanMode10(wind,0,at+axis*12.f,footprint);
                float3 rear=oceanMode10(wind,0,at-axis*12.f,footprint);
                // A rise and fall 12 m either side of the wind axis locates
                // a crest. The downwind slope biases foam toward its steep face.
                float ridge=peak.x-.5f*(lee.x+rear.x);
                float steep=dot(rear.yz-lee.yz,axis);
                float face=dot(peak.yz,axis);
                float cresting=.49f*ridge+.11f*peak.x+1.17f*steep-1.42f*face;
                // Break the line with the second FFT band, filtering out the
                // shortest ripples before they can flicker over a single pixel.
                float2 chopAt=p.xy+offset*.67f-a.zw*.46f+peak.yz*11.f;
                float3 ripple=oceanMode10(wind,1,chopAt,max(2.05f,pixel*.84f));
                float chop=ripple.x-.74f*dot(ripple.yz,axis);
                float fray=1.f-smoothstep(2.f,8.f,pixel);
                float gust=.81f*(shift-.5f)+.53f*sh.x-.29f*sh.y;
                float rip=1.11f*chop+fray*.31f*(q1-.5f);
                float sharp=smoothstep(.245f,.74f,cresting+.86f*rip+.38f*gust);
                float edge=smoothstep(-.06f,.56f,cresting+.64f*rip+.18f*gust);
                // White water drawn off the preceding crest, spread over the rear face.
                float3 nextWave=oceanMode10(wind,0,at+axis*24.f,footprint);
                float trail=.60f*lee.x-.245f*(peak.x+nextWave.x)
                           +1.17f*dot(peak.yz-nextWave.yz,axis)-1.42f*dot(lee.yz,axis);
                float spent=smoothstep(.08f,.69f,trail+.35f*rip+.22f*gust);
                float fleck=saturate(.78f+1.34f*gust+1.56f*rip);
                fleck*=1.f+.77f*(q2-.5f)*(1.f-smoothstep(.71f,3.8f,pixel));
                // Bound the apparent path length through the foam at grazing angles.
                float path=.49f/max(.556f,-r.z);
                float cap=(1.f-exp(-path*(.273f*sharp+.046f*edge+.068f*spent)*fleck))*capView;
                foam=max(foam,cap);
            }
            float3 froth=mix(float3(.214,.304,.334),float3(.716,.798,.811),.64f*nl+.335f*q1);
            sea=mix(sea,froth*v,saturate(foam));
            openWater*=1.f-saturate(foam);
        }
        if(dam>.001f){
            // Distinguish the spilling lip from fast but unbroken water.
            // Positive profile faces the oncoming eye, negative trails it.
            float2 dir=a.zw*rsqrt(dot(a.zw,a.zw)+.07f);
            float profile=-dot(dir,grad-windSlope);
            float h=a.x;
            // The upstream face carries relatively clear water until it
            // bends over. Air injected at the fold persists on the lee side.
            float high=smoothstep(21.f,50.f,h);
            float lip=high*(1.f-smoothstep(.14f,1.04f,profile));
            float spilling=smoothstep(10.f,41.f,h)*smoothstep(-.69f,.18f,profile);
            float x=p.x-5.67f*t;
            float y=p.y+t*(66.81f-.157f*t);
            float z=p.z;
            float broad=noise10(float3(.018f*x-.009f*y,.017f*y+.012f*x,.011f*z+.35f*t));
            float bend=24.f*(broad-.5f)+windSlope.x*1.12f;
            float3 q1=float3(.105f*(x+bend+.173f*z),.044f*y+.006f*z,.05f*z+.64f*t);
            float shear=noise10(q1);
            float3 q2=float3(.425f*(x+.152f*z+.43f*bend+4.82f*shear),
                              .202f*y+.061f*z+2.7f*broad,.175f*z+.89f*t+.94f*shear);
            float ribbon=noise10(q2);
            float3 axis=float3(.56f*windSlope,.74f*shear);
            float broken=noise10(q2*float3(3.21f,3.349f,4.742f)+1.4f*ribbon+axis);
            float detail=1.f-smoothstep(.23f,1.41f,pixel);
            float fleck=(broken-.5f)*detail;
            // Advect bright filaments with the turbulent subcell flow.
            float2 wrinkle=windSlope+.43f*(litGrad-grad);
            float edgeMist=(saturate(dot(wrinkle,float2(1.1f,1.43f))+.38f)-.38f);
            float folds=.38f*(shear-.5f)+.42f*(ribbon-.5f)+.51f*fleck+.22f*edgeMist;
            float white=smoothstep(.079f,.89f,lip*(.51f+.49f*broad)+spilling*
                (.19f*a.y+.46f*(broad-.5f)+.59f*folds+.027f));
            float lace=smoothstep(.11f,.36f,folds+.18f*(shear-.5f)+.08f*(broad-.5f));
            float foam=saturate(white*(.31f+.22f*ribbon+.29f*fleck+.36f*edgeMist)+.135f*lace*spilling+.023f*spilling);
            float3 froth=mix(float3(.182,.297,.326),float3(.745,.844,.853),
                saturate(.12f+.63f*nl+.29f*shear+.23f*fleck));
            float3 blue=mix(water,float3(.018f,.119f,.144f)*v,
                smoothstep(6.f,35.f,h)*(.19f+.23f*lip+.21f*broad));
            blue*=.864f+.19f*shear+.19f*fleck;
            blue+=float3(.031f,.072f,.081f)*spilling*max(.14f,(.36f+folds+.225f*broad+.29f*edgeMist));
            sea=mix(sea,mix(blue,froth*v,foam),dam);
        }
        float fog=1.f-exp(-pow(hit*(1.f/21400.f),1.511f));
        c=mix(sea,haze,fog);
        float visible=F*v*(1.f-fog)*openWater*(1.f-dam)*(1.f-spray.shade);
        incident=float4(env+u.sun.color_sky.xyz*(gloss*lit*.32f/v),1.f);
        mirror=float4(refl,visible);
    }
    if(bore){
        // Attenuate the surface inside the near focus of an immersed lens.
        // Transmission uses unmodified triangle depth. Nearer geometry still
        // occludes the moving suspended layer when fully submerged.
        float ext=smoothstep(.055f,1.76f,clearance)*smoothstep(.34f,3.8f,hit);
        if(ext<1.f){
            float3 through=submerge10(u,eye,r,solid,solidColor,level);
            c=mix(through,c,ext);
            mirror.w*=ext;
            if(ext<.99999f)end=min(solid,max(end,6.52f));
        }
    }else if(eye.z<level+2.5f)c=mix(submerge10(u,eye,r,end,c,level),c,smoothstep(-1.6f,2.5f,eye.z-level));
    return c;
}
