// Forward integrate only the portions of the exhaust cells visible to the eye.
// Each group of 16x16 pixels shares a CPU-generated vector mask.
// True ray intersections with the recessed 24-sector plasma injectors.
// Each lip is an annular solid, with front, back and cylindrical side
// surfaces. Apparent width is filtered in world space at grazing angles.
inline float rim10(float3 orig,float3 ray,float3 d,float3 u,float radius,float limit,float focal){
    float a=dot(orig,d)/radius,b=dot(ray,d);
    if(b>-.014f||a<-.11f)return 0.f;
    float3 v=cross(u,d);
    float3 oo=orig/radius-d*a,dd=ray-d*b;
    float radial=max(dot(dd,dd),.0000001f);
    float t=-dot(oo,dd)/radial;
    float3 nearest=oo+dd*t;
    float low=dot(nearest,nearest);
    if(low>1.15f)return 0.f;
    float hit=0.f;
    for(int k=0;k<3;++k){
        float large=k==0?.94f:k==1?.537f:.97f;
        float small=k==0?.803f:k==1?.51f:.956f;
        float front=k==0?-.024f:k==1?-.044f:.019f;
        float rear=k==0?-.074f:k==1?-.067f:-.005f;
        float side=sqrt(max(0.f,(large*large-low)/radial));
        float near=(front-a)/b,far=(rear-a)/b;
        float reach=limit/radius;
        float start=max(near,t-side),stop=min(min(t+side,far),reach+.002f);
        float px=clamp(near/focal,.0015f,.16f);
        if(near>reach+.004f||near<0.f||start>stop+px||low>large*large+.85f*px)continue;
        float3 x=oo+dd*start,y=oo+dd*stop;
        float r=max(length(x),length(y));
        float gap=min(large-r,r-small);
        if(gap<-px*1.35f&&stop-start<0.f)continue;
        float strength=smoothstep(-.68f*px,.61f*px,r-small);
        float edge=min(length(oo+dd*near),length(oo+dd*far));
        if(start>near+.00003f&&start<=stop)edge=min(edge,.5f*(large+small));
        strength*=1.f-smoothstep(large-.55f*px,large+.61f*px,edge);
        strength*=min(1.f,(large-small)/px);
        if(k!=2){
            float phi=atan2(dot(x,v),dot(x,u))+6.2831853f;
            float cell=phi*(24.f/6.2831853f);
            float local=cell-floor(cell);
            float aperture=smoothstep(.027f,.061f,local)*(1.f-smoothstep(k?.817f:.914f,k?.882f:.969f,local));
            if(k==1&&int(cell)%3==1)aperture=0.f;
            strength*=mix(aperture,k==1?.531f:.871f,smoothstep(.028f,.127f,px));
        }
        hit=max(hit,strength*(k==0?1.f:k==1?.81f:.61f));
    }
    return hit;
}
// IGNITER10. A local volume in the moving frame of each F0 compressor.
// +q.x is up, +q.y is starboard in the original bay and q.z is travel.
// Distance is in physical metres. Use solver time through the 5x overcrank.
inline float3 igniter10(float3 q,float3 dq,int taps,float stride,float rad,float gain,int j,float source,thread float &sm){
    float side=j==68?-1.f:1.f,seed=j==68?98.9246f:107.6598f;
    float age=source-(j==68?102.05f:103.96f);
    float stalled=smoothstep(-1.12f,1.69f,age);
    float turn=stalled*(-4.72f+.57f*sin(2.94f*age+side));
    float peel=stalled*(1.68f+.46f*cos(3.43f*age+side));
    float pitch=31.6f+1.91f*cos(.475f*source+seed)+3.31f*(gain-.77f);
    // A conservative chord bound follows the bent core. Keep a sample
    // interval no larger than the local cylinder instead of tracing the
    // entire enlarged pressure envelope at a coarse fixed spacing.
    if(stalled>0.f){
        float3 a=q-dq*.5f,b=a+dq*float(taps);
        float3 u=float3(a.x-a.z*a.z*peel,a.y-a.z*a.z*turn,0.f);
        float3 v=float3(b.x-b.z*b.z*peel,b.y-b.z*b.z*turn,0.f)-u;
        float denom=max(1.e-10f,dot(v,v));
        float nearT=-dot(u,v)/denom;
        float3 nearest=u+v*nearT;
        float radius=2.91f+.25f*sqrt(peel*peel+turn*turn)*(b.z-a.z)*(b.z-a.z);
        float disc=radius*radius-dot(nearest,nearest);
        if(disc<=0.f)return float3(0.f);
        float extent=sqrt(disc/denom);
        float l=max(0.f,nearT-extent),r=min(1.f,nearT+extent);
        if(l>=r)return float3(0.f);
        q=a+dq*(l*float(taps));
        dq*=r-l;
        stride*=r-l;
        q=q+dq*.5f;
    }
    // Oversample the compressed cells for very long, near-axial paths.
    if(stride>.255f*rad&&taps<64){
        q=q-.25f*dq;
        dq*=.5f;
        stride*=.5f;
        taps*=2;
    }
    float3 light=float3(0.f);
    float depth=0.f;
    for(int k=0;k<taps;k++,q+=dq){
        float z=saturate(q.z);
        float x=q.y-z*z*turn;
        float y=q.x-z*z*peel;
        if(x*x+y*y>8.41f)continue;
        float3 v=float3(x+seed,y-.376f*seed,.03681f*source-z);
        float shear=noise10(v*float3(2.33f,2.14f,7.88f))-.5f;
        float grain0=noise10(v*float3(6.32f,6.17f,18.86f))-.5f;
        x+=shear*(.192f+1.51f*z);
        y+=grain0*.41f;
        float cell=cos(pow(z,.911f)*pitch)*(1.f-.909f*smoothstep(.103f,.89f,z));
        float r=sqrt(x*x+y*y)/max(.4f,1.017f+.686f*z+.247f*cell+.726f*shear);
        if(r>=1.287f)continue;
        float edge=pow(saturate((1.287f-r)/1.218f),1.41f);
        float comp=.089f+2.552f*saturate((.714f-cell)/1.627f);
        float core=(1.f-.837f*saturate((r-.173f)/.741f))*(.234f+1.49f*saturate(.49f+1.86f*grain0));
        float tail=pow(saturate((.992f-z)/.972f),1.591f);
        float loss=1.f+stalled*(-.956f+1.285f*smoothstep(-.183f,.162f,shear));
        float pilot=5.1f*exp(-z*21.4f-r*r*6.41f)*(1.f+.68f*grain0);
        float burn=((comp*core+.348f)*edge*tail+pilot)*gain*loss;
        float3 amber=mix(float3(1.f,.548f,.189f),float3(1.f,.132f,.022f),smoothstep(.007f,.167f,z));
        float3 hot=mix(float3(1.f,.748f,.383f),float3(1.f,.321f,.132f),smoothstep(.008f,.253f,z));
        hot=mix(hot,float3(.362f,.436f,.772f),smoothstep(.465f,.684f,z));
        float3 hue=mix(amber,hot,saturate(.91f*core));
        hue=mix(hue,float3(.107f,.233f,.671f),.783f*saturate((r-.434f)/.54f));
        float mass=burn*stride;
        light+=hue*(mass*exp(-depth));
        depth+=mass*.082f;
    }
    // A nozzle-space column density also drives the optional heat optics.
    sm=depth/max(1.e-6f,.082f*gain*rad);
    return light*3.08f;
}
inline float3 gas10(const device Gas10 *motors, texture3d<float> flow, uint4 active, float3 eye,float3 ray,float limit,
                    float3 background,int taps,float focal,constant Uniform10 &u,
                   thread float2 &bend,thread float &front){
    float3 glow=0;
    float cover=0;
    float source=u.plan.w&&u.dim.w>68u?18.f+24.f*(u.stamp.z+38.14f):-1.f;
    if(source>100.92f&&source<108.11f)active.z|=24u;
    for(int group=0;group<4;group++){
        uint live=active[group];
        while(live){
            int bit=ctz(live);
            live&=live-1;
            int j=group*32+bit;
            Gas10 e=motors[j];
            float gain=e.u_gain.w,rad=e.p_r.w;
            float3 orig=eye-e.p_r.xyz,d=e.d_L.xyz,up=e.u_gain.xyz;
            float a=dot(orig,d),b=dot(ray,d);
            bool lift=e.style.y>.5f;
            float len=e.d_L.w, radius=(lift?2.54f:2.99f)*rad;
            if((j==67||j==68)&&source>(j==68?100.92f:102.83f)&&source<108.11f){
                if(gain<.002f||len<.01f)continue;
                radius=8.89f*rad;
            }
            float3 offset=orig-d*a,dir=ray-d*b;
        if(lift && rad>.001f){
            float3 energy=e.style.x>.5f?float3(.31f,.684f,1.17f):float3(1.f,.687f,.392f);
            float mouth=rim10(orig,ray,d,up,rad,limit,focal);
            glow+=energy*(10.62f*mouth*gain);
            // Local scattering and spill shade the combustion liner and
            // illuminate its immediate neighbours. The shaft limits the light.
            if(limit<1.e7f){
                float3 hit=(orig+ray*limit)/rad;
                float z0=dot(hit,d);
                float r0=length(hit-d*z0);
                if(z0>-1.45f&&z0<.12f&&r0<1.89f){
                    float spill=exp(-2.87f*abs(z0+.074f))*(1.f-smoothstep(.79f,1.341f,r0));
                    float ring=exp(-abs(r0-.89f)*8.55f-7.9f*abs(z0+.054f));
                    glow+=energy*(gain*(.41f*spill+.937f*ring));
                }
            }
        }
            float denom=max(1.e-10f,dot(dir,dir));
            float t=-dot(dir,offset)/denom;
            float3 close=offset+dir*t;
            float disc=radius*radius-dot(close,close);
            if(disc<=0)continue;
            float hw=sqrt(disc/denom);
            float lo=max(t-hw,0.f),hi=min(t+hw,limit);
            if(abs(b)>1.e-6f){
                float r0=-a/b,r1=(len-a)/b;
                lo=max(lo,min(r0,r1));hi=min(hi,max(r0,r1));
            }else if(a<0||a>len)continue;
            if(hi<=lo || rad<=.001f)continue;
            float3 vaxis=cross(d,up);
            float stride=(hi-lo)/taps;
            float3 pos=orig+ray*lo;
            float3 q=float3(dot(pos,up)/rad,dot(pos,vaxis)/rad,(a+b*lo)/len);
            float3 dq=float3(dot(ray,up)/rad,dot(ray,vaxis)/rad,b/len)*stride;
            q+=dq*.5f;
            float il=0.f,sm=0.f,farIll=0;
            bool launch10=(j==67||j==68)&&source>36.f&&source<109.f;
            if(launch10)glow+=igniter10(q,dq,taps,stride,rad,gain,j,source,sm);
            else for(int k=0;k<taps;k++,q+=dq){
                float2 f=jetSample(flow,q.x,q.y,q.z,j*47+19);
                float e0=f.x*f.y*f.y*(1.f-.61f*q.z);
                if(lift)e0*=.381f+1.11f*exp(-q.z*6.38f);
                il+=e0;
                farIll+=q.z*e0;
                sm+=f.x;
            }
            float along=saturate(farIll/max(.0001f,il));
            il*=stride/rad;if(!launch10)sm*=stride/rad;
            if(e.style.z>.5f&&u.weather.z>.5f&&lo<180.f){
                // Use the wake density in the moving frame of the nozzle.
                // Refract the hot mantle, not the white core of the flame.
                float at=clamp(t,lo,hi);
                float3 l=orig+ray*at;
                float2 st=float2(dot(l,up),dot(l,vaxis))/rad;
                float z0=saturate(dot(l,d)/len);
                float heat=exp(-.45f*dot(st,st))*gain*(.12f+.76f*saturate(sm*1.94f));
                heat*=smoothstep(.044f,.19f,z0)*(1.f-smoothstep(.57f,.996f,z0));
                float dst=min(.5f,rad);
                float3 wave=float3(1.59f*st,15.46f*z0-18.7f*u.stamp.z+17.39f*j);
                float3 dr=up*(noise10(wave)*2.f-1.f)+vaxis*(noise10(wave.yzx*1.216f+9.3f)*2.f-1.f);
                float2 b0=float2(dot(dr,u.camera.r_focal.xyz),-dot(dr,u.camera.u_x.xyz));
                bend+=b0*(heat*.0034f*focal);
                if(heat>.001f)front=min(front,lo);
            }
            if(launch10)continue;
            float visible=exp(-.073f*sm);
            float strength=gain*visible*(lift?1.17f:5.22f);
            float3 tint=e.style.x>.5f?float3(.26,.545,1.15):float3(1.34,.551,.18);
            if(e.style.z>.5f)tint=float3(1.35,.567,.296);
            float blaze=1.f-smoothstep(.04f,.46f,along);
            tint=mix(tint,float3(1.f),.63f*saturate(.91f*il)*blaze);
            glow+=tint*(strength*il*(.46f+.64f*blaze));
            cover+=(lift?.082f:.174f)*sm*gain;
        }
    }
    return background*exp(-cover)+glow;
}
// Drifting maritime cumulus below the lanes. xy in metres at sea-clock
// zero. z is the bank centre, w its relative extinction. Order by height
// for the main view from above. Leave the central approach clear.
constant float4 shelfCells10[]={
    { 2520.f,-4480.f,1090.f,.77f}, { 5180.f,-4770.f,1020.f,.56f},
    {-3490.f,-3620.f, 990.f,.53f}, {-3550.f, 2750.f, 947.f,.53f},
    {-1470.f,-4280.f, 902.f,.73f}, { 6220.f, 3780.f, 835.f,.35f},
    { 2080.f,-8220.f, 785.f,.54f}, { -420.f, 4240.f, 615.f,.28f}
};
// xyz are support radii, w is lateral shear.
constant float4 shelfRadii10[]={
    {2270.f,1890.f,369.f,-.18f}, {1820.f, 955.f,318.f,-.36f},
    {1690.f,1120.f,305.f,.22f}, {2160.f,1140.f,289.f,-.35f},
    {2280.f,1840.f,329.f,.52f}, {2330.f,1340.f,243.f,.55f},
    {3410.f,1820.f,356.f,-.31f}, {1790.f, 960.f,183.f,-.46f}
};
inline float shelfMass10(texture3d<float> atlas,float3 p,float3 uvw,float time,bool fine){
    float brim=1.f-dot(uvw,uvw);
    if(brim<=.01f)return 0.f;
    float3 q=float3(p.x+.41f*p.z+.23f*p.y,p.y-.26f*p.x,p.z+.063f*p.x);
    float4 patch=bwBillow10::micro(atlas,q*float3(.00104f,.00128f,.00175f)+float3(2.4f,11.6f,7.9f));
    float4 roll=bwBillow10::micro(atlas,q*float3(.0025f,.0032f,.0046f)+float3(6.6f,12.7f,9.3f)+.67f*patch.xyz);
    float3 slip=q+89.f*roll.yzx+time*float3(-1.3f,-.5f,-1.7f);
    float4 billow=bwBillow10::micro(atlas,slip.zxy*.0122f+float3(7.5f,11.3f,3.8f));
    float cloud=.83f*brim-.45f-.17f*uvw.z+.74f*patch.z+.91f*roll.x+.39f*roll.y+.47f*billow.x+.23f*billow.z;
    if(fine){
        float4 lace=bwBillow10::micro(atlas,slip.yzx*.029f+.76f*billow.xyz);
        float4 grains=bwBillow10::micro(atlas,q*.0621f+.64f*lace.xyz);
        cloud+=.33f*lace.w+.19f*grains.x;
    }
    return smoothstep(.015f,.33f,brim)*smoothstep(-.86f,-.53f,uvw.z+.15f*patch.w)*smoothstep(.072f,.38f,cloud);
}
inline float3 shelfCloud10(constant Uniform10 &u,float3 eye,float3 ray,float limit,float3 bg,uint2 xy,texture3d<float> atlas){
    float cut=min(limit,11200.f);
    float farZ=eye.z+ray.z*cut;
    if(min(eye.z,farZ)>1480.f||max(eye.z,farZ)<405.f||eye.z<=175.f)return bg;
    float time=u.stamp.z;
    // Marine haze subdues underside contrast continuously at low altitude.
    float contrast=smoothstep(175.f,980.f,eye.z)*(.12f+.88f*smoothstep(-.19f,.17f,-ray.z));
    float jitter=(u.randoms.z+.22f+.56f*rnd10(xy.x+xy.y*u.dim.x+12067u))/float(u.plan.y);
    float3 sun=u.sun.d_power.xyz;
    float forward=.63f+.31f*smoothstep(.15f,.89f,dot(sun,ray));
    float trans=1.f;
    float3 mist=float3(0.f);
    #pragma clang loop unroll(disable)
    for(uint k=0u;k<8u;k++){
        float4 cell=shelfCells10[k],r=shelfRadii10[k];
        float3 drift=float3(.0184f,.0046f,0.f)*(time*cell.z);
        // Clip each sheared ellipsoid to the first real surface on this ray.
        float3 rel=eye-cell.xyz-drift;
        float3 local=float3((rel.x+r.w*rel.y)/r.x,rel.y/r.y,rel.z/r.z);
        float3 dir=float3((ray.x+r.w*ray.y)/r.x,ray.y/r.y,ray.z/r.z);
        float inv=1.f/dot(dir,dir);
        float mid=-dot(local,dir)*inv;
        float3 foot=local+dir*mid;
        float h2=(1.f-dot(foot,foot))*inv;
        if(h2<=0.f)continue;
        float h=sqrt(h2);
        float a=max(mid-h,0.f),b=min(mid+h,cut);
        if(b-a<=.01f)continue;
        float fade=(1.f-smoothstep(4350.f,11200.f,a))*cell.w*contrast;
        if(fade<=.001f)continue;
        // Fractional tail step keeps all preceding samples still as the
        // visible path changes length. No animation by frame or camera ID.
        float ds=min((b-a)*.125f,max((b-a)/34.f,37.f));
        float3 light=float3((sun.x+r.w*sun.y)/r.x,sun.y/r.y,sun.z/r.z);
        float pass=1.f;
        float3 color=float3(0.f);
        for(uint j=0u;j<34u;j++){
            float start=a+float(j)*ds;
            if(start>=b)break;
            float dx=min(ds,b-start);
            float d=start+jitter*dx;
            float3 p=eye-drift+ray*d,uvw=local+dir*d;
            float mass=shelfMass10(atlas,p,uvw,time,true);
            if(mass<=.002f)continue;
            float nearSun=shelfMass10(atlas,p+sun*37.f,uvw+light*37.f,time,true);
            float farSun=shelfMass10(atlas,p+sun*107.f,uvw+light*107.f,time,false);
            float lit=exp(-.33f*mass-1.72f*nearSun-3.31f*farSun);
            float dome=.129f+.152f*smoothstep(-.72f,.62f,uvw.z)+.053f*(1.f-farSun);
            float3 scatter=float3(.64f,.81f,1.04f)*dome+float3(1.f,.957f,.904f)*(lit*forward);
            float alpha=1.f-exp(-.0094f*dx*mass);
            color+=pass*alpha*scatter;
            pass*=1.f-alpha;
            if(pass<=.016f)break;
        }
        mist+=trans*fade*color;
        trans*=1.f-fade*(1.f-pass);
    }
    return bg*trans+mist;
}

// Short cumulus bank south of the carrier lane. World coordinates are
// metres. Both eyes and the floor reflection sample the same weather.
inline float cloudMass10(texture3d<float> atlas,float3 p,float time){
    float3 q=p;
    q.x+=.216f*p.z+.065f*p.y;
    q.y+=.135f*p.x;
    float4 roll=bwBillow10::micro(atlas,q*float3(.0081f,.0076f,.00811f)+float3(6.11f,5.04f,7.5f));
    float3 folded=q+48.f*roll.yzx;
    float4 cell=bwBillow10::micro(atlas,folded.zxy*.0186f+float3(12.9f,2.1f,5.6f));
    float3 slip=folded+18.f*cell.zxy+float3(-1.6f,1.1f,-2.37f)*time;
    float4 veil=bwBillow10::micro(atlas,slip.yzx*.0461f+float3(21.3f,4.7f,9.3f));
    float4 dust=bwBillow10::micro(atlas,slip*.107f+.86f*veil.xyz);
    float3 box=p*float3(.00104f,.00203f,.00444f);
    float boundary=.624f*box.x*box.x+.62f*box.y*box.y+.87f*box.z*box.z;
    float mass=.659f-boundary+1.01f*roll.x+.38f*roll.y+.56f*cell.x+.43f*cell.z+.41f*veil.y+.23f*dust.w;
    float skirt=(1.f-smoothstep(.72f,1.f,abs(box.x)))*(1.f-smoothstep(.68f,1.f,abs(box.y)));
    skirt*=1.f-smoothstep(.835f,1.f,box.z);
    if(box.z<-.08f){
        float4 curl=bwBillow10::micro(atlas,float3((p.x-.31f*p.y)*.0052f,p.y*.00146f,p.z*.00268f)+float3(8.71f,6.52f,15.23f));
        float bend=.45f*curl.y+.39f*curl.x+.22f*roll.w+.093f*cell.y+.14f*(box.x*box.x+box.y*box.y);
        float h=-box.z;
        float fade=smoothstep(.08f,.75f,h);
        float edge=h+fade*bend;
        skirt*=(1.f-smoothstep(.29f,1.f,h))*(1.f-smoothstep(.23f,.90f,edge));
        mass-=.68f*fade*max(0.f,edge);
    }
    return smoothstep(.115f,.435f,mass)*skirt;
}
inline float3 gateCloud10(constant Uniform10 &u,float3 eye,float3 ray,float limit,float3 bg,uint2 xy,texture3d<float> atlas){
    float time=u.stamp.z+34.6f;
    float3 center=float3(-4530.f,-1760.f,1760.f)+float3(31.8f,6.1f,0.f)*time;
    float3 box=float3(966.f,496.f,226.f);
    float3 origin=eye-center;
    float2 hit;
    if(!bwTail10::slab(origin,ray,-box,box,limit,hit))return bg;
    float distance=hit.x;
    float haze=(1.f-smoothstep(2200.f,5100.f,distance));
    if(haze<=.0001f)return bg;
    float n=(hit.y-hit.x)*(.071f-.037f*smoothstep(1000.f,3500.f,distance));
    uint steps=clamp(uint(n+1.f),5u,u.plan.y>2?92u:62u);
    float ds=(hit.y-hit.x)/float(steps);
    float jitter=fract((u.randoms.z+.12f+.76f*rnd10(xy.x+xy.y*u.dim.x+7157u))/float(u.plan.y));
    float3 p=origin+ray*(hit.x+jitter*ds);
    float trans=1.f;
    float3 color=0.f;
    float3 sun=u.sun.d_power.xyz;
    float halo=.67f+.48f*smoothstep(.15f,.84f,dot(sun,ray));
    for(uint i=0u;i<steps;i++,p+=ds*ray){
        float mass=cloudMass10(atlas,p,time);
        if(mass<.002f)continue;
        float a=cloudMass10(atlas,p+sun*15.f,time);
        float b=cloudMass10(atlas,p+sun*36.f,time);
        float c=cloudMass10(atlas,p+sun*97.f,time);
        float direct=exp(-.475f*mass-1.96f*a-3.3f*b-4.91f*c);
        float trough=(1.f-b)*(1.f-c);
        float dome=.088f+.101f*smoothstep(-153.f,115.f,p.z)+.066f*trough;
        dome+=smoothstep(27.f,168.f,-p.z)*(.077f+.063f*(1.f-a));
        float rim=(1.f-mass)*(1.f-a)*direct;
        float3 scatter=float3(.58f,.78f,1.08f)*dome+float3(1.f,.947f,.864f)*halo*(direct+.33f*rim);
        float alpha=1.f-exp(-.069f*ds*mass);
        color+=trans*alpha*scatter;
        trans*=1.f-alpha;
        if(trans<.005f)break;
    }
    return mix(bg,bg*trans+color,haze);
}

kernel void radiance10(const device Vertex10 *v [[buffer(0)]],const device uint *root [[buffer(1)]],
    const device Pose10 *poses [[buffer(2)]],constant Uniform10 &u [[buffer(3)]],
    const device uint4 *tri [[buffer(4)]],const device Coat10 *materials [[buffer(5)]],
    const device Gas10 *motors [[buffer(6)]],const device uint4 *mask [[buffer(7)]],
    const device Event10 *events [[buffer(8)]],const device uint *debris [[buffer(9)]],
#ifdef BWRT10
    device PrimaryR10 *sceneR [[buffer(10)]],device BeamsR10 *raysR [[buffer(11)]],
    const device float4 *correctR [[buffer(12)]],
#endif
    depth2d<float> shadow [[texture(0)]],depth2d<float> depth [[texture(1)]],
    texture2d<uint,access::read> hits [[texture(2)]],texture2d<half> sky [[texture(3)]],
    texture2d_array<float> atlas [[texture(4)]],texture2d_array<float> maps [[texture(5)]],
    texture3d<float> flow [[texture(6)]],texture2d<half,access::read_write> hdr [[texture(7)]],
    texture3d<half> tide [[texture(8)]],texture2d_array<half> wind [[texture(9)]],texture3d<float> blast [[texture(10)]],texture2d<half> bounce [[texture(11)]],texture2d<half,access::write> offset [[texture(12)]],texture3d<float> deckPulse [[texture(13)]],uint2 xy [[thread_position_in_grid]]){
    if(any(xy>=u.dim.xy))return;
    uint2 face=hits.read(xy).xy;
    float3 line=ray10(u.camera,float2(xy)+.5f);
    float3 eye=u.camera.eye_near.xyz,ray=norm10(line);
    float z=face.x?u.camera.eye_near.w/max(1e-10f,depth.read(xy)):1.e18f;
    float end=z*length(line);
    float4 normalRough=0.f,albedoMetal=0.f;
    float3 selfLight=0.f;
    float3 c;
#ifdef BWRT10
    if(u.transport.x==3.f){
        c=resolvedR10(sceneR,correctR,xy,u.dim.xy);
    }else{
#endif
    c=face.x?paint10(u,v,root,poses,tri,materials,shadow,depth,sky,atlas,maps,xy,line,z,face,normalRough,albedoMetal,selfLight)
                   :skies10(ray,u.sun,sky,u.weather.y);
#ifdef WATER10
    if(u.plan.w && face.x && root[tri[face.x-1].x]==6u && z<48.f && u.stamp.z>26.f && u.stamp.z<39.f){
        Pose10 wetPose=poses[6];
        float3 point=eye+line*z;
        float3 delta=point-u.bell.xyz;
        float3 wetLocal=delta.x*wetPose.a.xyz+delta.y*wetPose.b.xyz+delta.z*wetPose.c.xyz;
        float3 wetRGB=albedoMetal.xyz;
        float3 wetNormal=normalRough.xyz;
        float3 wetSun=u.sun.d_power.xyz;
        float above=point.z-surfaceSample10(tide,point,u.stamp.w,u.stamp.z,true).x;
        // A broken water film on painted steel. Sample the free surface
        // at the actual hit, and advect only runoff. Oxidation and peeling
        // stay attached to the local axes when the buoy pitches.
        float sprayClock=u.stamp.z;
        float zn=wetLocal.z;
        float paint=smoothstep(.038f,.21f,wetRGB.x-wetRGB.y*.93f);
        float nx=dot(wetNormal,-ray);
        float grazing=1.f-saturate(nx);
        float angle=grazing*grazing*grazing*grazing*grazing;
        float mist=noise10(wetLocal*float3(7.7f,7.7f,2.1f));
        float skin=noise10(wetLocal*float3(33.f,33.f,7.1f)+float3(.53f*mist));
        float runoff=noise10(wetLocal*float3(62.f,62.f,13.f)+float3(0.f,0.f,.67f*sprayClock));
        float brine=noise10(wetLocal*114.f);
        float sponge=noise10(wetLocal*3.47f);
        float gloss=smoothstep(.28f,.72f,.28f*mist+.24f*skin+.34f*runoff+.14f*brine);
        float drops=smoothstep(.584f,.747f,runoff*.57f+brine*.43f);
        float wetFront=above-.24f*mist-.13f*gloss-.02f*brine;
        float wetness=1.f-smoothstep(-.11f,.29f,wetFront);
        float damp=saturate(.24f+.19f*mist+.20f*gloss+.47f*wetness+.17f*drops);
        float shell=1.f-smoothstep(3.21f,3.55f,zn);
        float signal=1.f-smoothstep(.61f,1.05f,max(wetRGB.y,wetRGB.x));
        float metal=smoothstep(.081f,.256f,wetRGB.x-.93f*wetRGB.z)*(1.f-paint*.72f);
        float bare=(1.f-smoothstep(.14f,.38f,sponge*.50f+skin*.23f+brine*.27f))*paint;
        float open=smoothstep(-.38f,.62f,wetNormal.z+.26f);
        float base=(.329f+.491f*open)*(.929f+.11f*skin+.041f*brine);
        float envVis=smoothstep(.02f,.19f,above);
        float3 dye=mix(c,c*float3(.63f,.807f,.879f),damp*paint);
        dye*=base*(.646f+.354f*envVis);
        dye=mix(dye,float3(.028f,.021f,.017f)*(.41f+.86f*mist),bare*.71f);
        // F0 for the water/air interface. The environment and the foam
        // reflected in a grazing film are independent of the pigment.
        float fres=.0204f+.856f*angle;
        float clear=saturate(damp*(.407f+.616f*gloss)+.31f*drops+.13f*wetness);
        float variance=.019f+.055f*drops+.029f*wetness;
        float3 N=normalize(wetNormal+variance*float3(brine-.5f,runoff-.5f,skin-.5f));
        float3 reflectD=ray-N*(2.f*dot(ray,N));
        float altitude=reflectD.z;
        float horizon=smoothstep(-.072f,.21f,altitude);
        reflectD.z=abs(altitude);
        float3 reflection=skies10(reflectD,u.sun,sky,.65f);
        float glint=saturate(dot(reflectD,wetSun));
        float peak=glint*glint;peak*=peak;peak*=peak;peak*=peak;peak*=peak;peak*=peak;peak*=peak;
        float3 sea=float3(.017f,.046f,.064f)*(.78f+.52f*skin);
        float3 light=mix(sea,reflection,horizon)*(.64f+.31f*open);
        float cut=1.f-smoothstep(.02f,.09f,dot(wetNormal,wetNormal));
        light+=float3(1.f,.93f,.84f)*peak*(.64f+3.1f*gloss+8.f*drops);
        dye=mix(dye,light,clear*fres*(.68f+.32f*envVis));
        dye+=light*(.014f*metal+.064f*drops)*clear;
        float saltBand=(1.f-smoothstep(.017f,.105f,abs(above)))*smoothstep(.33f,.72f,brine*.37f+skin*.63f);
        dye+=float3(.213f,.284f,.295f)*saltBand;
        float amount=(1.f-cut)*(.30f+.70f*shell)*(.43f+.57f*signal);
        c=mix(c,dye,amount);
    }
#endif
    float3 cold=c;
    brass10::Room10 fixture={float3(0.f),float3(0.f),0.f};
    // The local lamps and the air inside the bay belong to the hull,
    // independent of the life of the reflected texture and other impacts.
    if(u.plan.w&&face.x)
        c=incident10(u,depth,events,motors,poses[0],eye+line*z,ray,normalRough,albedoMetal,selfLight,c,root[tri[face.x-1].x],xy.y*u.dim.x+xy.x,fixture);
    float3 direct=max(0.f,c-cold);
    if(u.weather.w!=0.f&&!face.x){
        float3 gateDir=-float3(poses[0].a.y,poses[0].b.y,poses[0].c.y);
        float glancing=smoothstep(.70f,.995f,dot(ray,gateDir));
        c=c*(1.f+1.6f*glancing*abs(u.weather.w));
    }
    if(u.weather.w>0.f&&face.x&&root[tri[face.x-1].x]==0u)
        c=floorCoat10(u,poses[0],bounce,xy,ray,eye+line*z,normalRough,tri[face.x-1].w,c);
#ifdef BWRT10
    if(u.transport.x==2.f){
#ifdef WATER10
        if(u.plan.w&&u.weather.w>=0.f&&eye.z>.6f&&ray.z<.04f){
            float4 mirror=0.f,incident=0.f;
            float limit=end;
            float3 wet=water10(u,eye,ray,limit,c,shadow,sky,tide,wind,events,mirror,incident);
            if(incident.w>.5f&&limit>0.f){
                uint i=xy.y*u.dim.x+xy.x;
                PrimaryR10 q=beam10::nearSea(wet,limit,incident,mirror);
                sceneR[i]=q;
                if(q.base.w>0.f)raysR[i]=beam10::oceanBeam(eye+limit*ray,mirror,i,uint(u.randoms.z),limit/u.camera.r_focal.w);
                return;
            }
        }
#endif
        float plate=0.f;
        if(u.weather.w>0.f&&face.x&&root[tri[face.x-1].x]==0u){
            Pose10 carrier=poses[0];
            float3 dz=float3(carrier.a.z,carrier.b.z,carrier.c.z);
            float3 start=float3(carrier.a.w,carrier.b.w,carrier.c.w);
            float h=dot(dz,eye+line*z-start);
            if(abs(h+22.978f)<.24f&&dot(dz,normalRough.xyz)>.74f)plate=u.weather.w;
        }
        beam10::record(sceneR,raysR,u,xy,face.x!=0u,eye+line*z,z,c,normalRough,albedoMetal,selfLight,direct,events,motors,poses[0],plate,fixture);
        return;
    }
    }
#endif
    int tile=(xy.y>>4)*((u.dim.x+15u)>>4)+(xy.x>>4);
#ifdef WATER10
    if(u.plan.w&&u.weather.w>=0.f){
#ifdef BWRT10
        float seaDistance=u.transport.x==3.f?sceneR[xy.y*u.dim.x+xy.x].panels.w:0.f;
        if(seaDistance>0.f)end=seaDistance;
        else
#endif
        {
            float4 unusedM=0.f,unusedE=0.f;
            c=water10(u,eye,ray,end,c,shadow,sky,tide,wind,events,unusedM,unusedE);
        }
    }
#endif
    if(u.plan.w)c=shelfCloud10(u,eye,ray,end,c,xy,blast);
    if(u.plan.w)c=gateCloud10(u,eye,ray,end,c,xy,blast);
    if(u.plan.w)c=ignition10(u,poses,eye,ray,end,c,xy,blast,depth);
    float2 bend=0.f;float front=end;
    if(u.plan.z)c=gas10(motors,flow,mask[tile],eye,ray,end,c,u.plan.z,u.camera.r_focal.w,u,bend,front);
#ifdef BATTLE10
    if(u.plan.w&&u.stamp.y>=895.f&&u.stamp.y<965.f){
        for(uint j=0;j<u.counts.y;++j)c+=brass10::entry10(eye,ray,end,events[16+j]);
    }
    if(u.plan.w)c=battle10(u,events,eye,ray,end,c,xy,blast,deckPulse,bend,front,poses);
    if(u.plan.w&&debris[0])c=sparks10(u,debris,tile,xy,eye,ray,end,events,blast,c);
#endif
    if(u.plan.w)c=vault10(u,events,poses[0],eye,ray,end,c,blast);
    if(u.weather.w<0.f){
        hdr.write(half4(half3(clamp(c,0.f,120.f)),half(min(end,65152.f))),xy);
        return;
    }
    if(u.plan.w&&u.randoms.w>-.58f&&u.randoms.w<1.98f&&u.counts.w>0u){
        float slice=u.stamp.w;
        float4 cell=tideSample10(tide,eye.xy,slice);
        float dx=(tideSample10(tide,eye.xy+float2(6.f,0.f),slice).x-tideSample10(tide,eye.xy-float2(6.f,0.f),slice).x)/12.f;
        float dy=(tideSample10(tide,eye.xy+float2(0.f,7.f),slice).x-tideSample10(tide,eye.xy-float2(0.f,7.f),slice).x)/14.f;
        float jitter=fract(.5f+(u.randoms.z+.5f)*.618034f);
        auto layer=swash10::through(eye,ray,u.camera.r_focal.xyz,u.camera.u_x.xyz,u.sun.d_power.xyz,c,end,
            u.randoms.w,u.camera.r_focal.w,cell.x,cell.y,float3(cell.zw,0.f),float3(-dx,-dy,1.f),jitter);
        c=layer.radiance;bend+=float2(layer.x,layer.y);
        if(abs(layer.x)+abs(layer.y)>.001f)front=min(front,layer.front);
    }
    if(u.weather.z>.5f){
        float bound=max(1.f,float(u.dim.x)*.0034f);
        bend*=min(1.f,bound/max(length(bend),.001f));
        offset.write(half4(half2(bend),half(min(front,65152.f)),0.h),xy);
        hdr.write(half4(half3(clamp(c,0.f,72.f)),half(min(end,65152.f))),xy);return;
    }
    c=clamp(c,0.f,72.f)/float(u.plan.y);
    if(u.randoms.z>0.f)c+=float3(hdr.read(xy).rgb);
    hdr.write(half4(half3(c),half(min(end,65152.f))),xy);
}
kernel void filter10(texture2d<half,access::read> full [[texture(0)]],texture2d<half,access::write> low [[texture(1)]],
                    uint2 xy [[thread_position_in_grid]]){
    if(xy.x>=low.get_width()||xy.y>=low.get_height())return;
    float3 sum=0;
    for(uint y=0;y<4;y++)for(uint x=0;x<4;x++){
        float3 v=float3(full.read(4u*xy+uint2(x,y)).xyz);
        float a=lum10(v);
        sum+=v*saturate((a-1.08f)/max(a,.1f));
    }
    low.write(half4(half3(sum*(1.f/16.f)),1.h),xy);
}
kernel void halo10(texture2d<half> src [[texture(0)]],texture2d<half,access::write> dst [[texture(1)]],
                  constant float2 &d [[buffer(0)]],uint2 xy [[thread_position_in_grid]]){
    if(xy.x>=src.get_width()||xy.y>=src.get_height())return;
    constexpr sampler s(coord::pixel,address::clamp_to_edge,filter::nearest);
    float3 sum=float3(src.read(xy).xyz)*.1771f;
    for(int k=1;k<=8;k++){
        float2 p=float2(xy)+.5f;
        float3 a=float3(src.sample(s,p+float(k)*d,level(0)).xyz);
        float3 b=float3(src.sample(s,p-float(k)*d,level(0)).xyz);
        sum+=(a+b)*(.1771f*exp(-.0987654f*k*k));
    }
    dst.write(half4(half3(sum),1.h),xy);
}
inline float3 film10(float3 x){
    x=max(float3(0),x);
    float3 shoulder=x/(1.f+.083f*x);
    float3 y=shoulder;
    return saturate((y*(2.51f*y+.03f))/(y*(2.43f*y+.59f)+.14f));
}
kernel void positive10(texture2d<half,access::read> full [[texture(0)]],texture2d<half> tight [[texture(1)]],texture2d<half> wide [[texture(2)]],
                  texture2d<float,access::write> out [[texture(3)]],constant Uniform10 &u [[buffer(0)]],uint2 xy [[thread_position_in_grid]]){
    if(any(xy>=u.dim.xy))return;
    constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);
    float2 p=(float2(xy)+.5f)/float2(u.dim.xy),r=(p-.5f)*float2(1.f,.7f);
    float3 v=float3(full.read(xy).xyz);
    v+=float3(tight.sample(s,p,level(0)).xyz)*.108f+float3(wide.sample(s,p,level(0)).xyz)*.052f;
    v*=exp2(u.stamp.x)*(.848f-.25f*dot(r,r));
    float l=lum10(v);
    v=mix(v,float3(l),.06f+.14f*smoothstep(1.7f,6.f,l));
    float3 mapped=film10(v);
    float grey=lum10(mapped);
    mapped=mix(float3(grey),mapped,.867f);
    float g=(rnd10(xy.x+xy.y*u.dim.x+u.plan.x*91347811u)-.5f)*(.0029f+.0033f*grey);
    float3 code=select(1.055f*pow(max(mapped,0.f),float3(1.f/2.4f))-.055f,12.92f*mapped,mapped<.0031308f);
    out.write(float4(code+g,1.f),xy);
}
