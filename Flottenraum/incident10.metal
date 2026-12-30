// Radiation from the finite volume of the hot gases. All distances are metres.
// The representative shape is a sphere, with a second one over a long plume.
// Denote the projected solid angle divided by PI as 'fall'.
// Bright speculars are integrated over an area rather than a point light.
struct HitSurface10{
    float3 p,n,eye,albedo,film;
    float rough,metal,coat;
};
inline float horizon10(constant Uniform10 &u,depth2d<float> depth,float3 p,float3 n,float3 vector,float spread){
    float len=length(vector);
    if(len<.2f)return 1.f;
    float power=0.f;
    float3 off=p-u.camera.eye_near.xyz;
    float z=dot(off,u.camera.d_y.xyz);
    float eps=max(.018f,z*1.52f/u.camera.r_focal.w);
    off+=n*eps;
    float nearLimit=dot(vector,u.camera.d_y.xyz);
    float stop=clamp(1.f-spread*.79f/len,.35f,.987f);
    float maxThickness=min(3.84f,max(.40f,len*.037f));
    for(int i=0;i<8;i++){
        float f=(float(i)+1.f)/8.f;
        float3 q=off+vector*(f*f*stop);
        float depthW=dot(q,u.camera.d_y.xyz);
        if(depthW<.04f)break;
        float2 at=float2(u.camera.u_x.w,u.camera.d_y.w)+
            float2(dot(q,u.camera.r_focal.xyz),-dot(q,u.camera.u_x.xyz))*(u.camera.r_focal.w/depthW);
        if(any(at<0.f)||any(at>=float2(u.dim.xy)))break;
        float sampleZ=u.camera.eye_near.w/max(1.e-10f,depth.read(uint2(at)));
        float delta=depthW-sampleZ;
        float hit=smoothstep(.15f*eps,max(.048f,1.5f*eps),delta)*(1.f-smoothstep(.35f*maxThickness,maxThickness,delta));
        power=max(power,hit*(1.f-.35f*f));
    }
    return 1.f-.73f*power;
}
inline float3 area10(constant Uniform10 &u,depth2d<float> depth,thread const HitSurface10 &s,float3 centre,float radius,float3 light,bool shadow){
    float3 off=centre-s.p;
    float r2=radius*radius;
    float length2=dot(off,off)+.0001f;
    if(length2>r2*205.f)return 0.f;
    float invD=rsqrt(length2);
    float3 axis=off*invD;
    float span=radius*invD;
    float facing=dot(s.n,axis);
    float ndv=max(.023f,dot(s.n,s.eye));
    if(facing<=-span)return 0.f;
    float fall=(r2/(length2+r2))*(1.f-smoothstep(132.f,205.f,length2/r2));
    float ndl=saturate(facing+.26f*min(1.7f,span));
    float3 diffuse=s.albedo*(.94f-.72f*s.metal)*(ndl*fall);
    // Specular cone projected onto the finite light.
    float3 r=reflect(-s.eye,s.n);
    float d=dot(r,axis);
    float lobe=clamp(.042f+s.rough*s.rough*.94f,.035f,.82f);
    float sigma2=span*span+lobe*lobe;
    float cone=saturate((d+.32f)*.98f)*square10(min(1.f,span*rsqrt(sigma2)));
    float3 diffuseBias=mix(float3(.043f),clamp(s.albedo,.06f,.76f),s.metal);
    float3 fresnel=mix(diffuseBias,float3(.8f),P510(1.f-ndv));
    float3 spec=fresnel*(cone*exp(-1.58f*max(0.f,1.f-d)/sigma2)*(.76f+.24f*ndl)*s.coat);
    float vis=shadow?horizon10(u,depth,s.p,s.n,off,radius):1.f;
    return light*(diffuse+spec)*vis;
}
inline float3 incident10(constant Uniform10 &u,depth2d<float> depth,
        const device Event10 *ev,const device Gas10 *jets,Pose10 carrier,
        float3 p,float3 ray,float4 nr,float4 albedoMetal,float3 emission,float3 color,uint bodyID,uint pixel,thread brass10::Room10& fixture){
    float3 origin=float3(carrier.a.w,carrier.b.w,carrier.c.w);
    float3 ex=float3(carrier.a.x,carrier.b.x,carrier.c.x);
    float3 ey=float3(carrier.a.y,carrier.b.y,carrier.c.y);
    float3 ez=float3(carrier.a.z,carrier.b.z,carrier.c.z);
    float3 rel=p-origin;
    float3 loc=float3(dot(rel,ex),dot(rel,ey),dot(rel,ez));
    bool apron=loc.x> -206.f&&loc.x< -96.f&&loc.z> -24.4f&&loc.z<6.f&&loc.y> -258.f&&loc.y< -62.f;
    bool floorplate=apron&&loc.z< -22.74f&&dot(nr.xyz,ez)>.75f;
    HitSurface10 s={p,nr.xyz,-ray,albedoMetal.xyz,emission,nr.w,albedoMetal.w,floorplate?.21f:1.f};
    float3 received=0.f;
    if(apron){
        float aperture=smoothstep(161.f,256.f,-loc.y);
        float inside=(1.f-smoothstep(244.f,257.f,-loc.y))*smoothstep(66.f,91.f,-loc.y)*
         (1.f-smoothstep(46.f,55.f,abs(loc.x+151.5f)))*(1.f-smoothstep(-1.75f,3.8f,loc.z));
        float incoming=saturate(dot(s.n,-ey));
        float spill=dot(s.n,ez)*.5f+.5f;
        float ambience=.212f+.201f*aperture+.238f*incoming+.115f*spill;
        float damaged=smoothstep(1172.f,1204.f,u.stamp.y)*(1.f-smoothstep(1261.f,1348.f,u.stamp.y));
        ambience+=damaged*(.594f+.782f*(1.f-spill));
        color=mix(color,emission+max(color-emission,0.f)*(float3(.829f,.983f,1.092f)*ambience),inside);
        float3 gate=origin-146.f*ex-266.f*ey+10.f*ez;
        float3 g=gate-p;
        float fog=1.f-.5f*smoothstep(-224.f,-163.f,loc.y);
        float light=dot(s.n,norm10(g));
        float shadow=light>0?horizon10(u,depth,p,s.n,g,52.f):.4f;
        color+=float3(.92f,1.012f,1.254f)*s.albedo*(max(0.f,light)*shadow*(.87f-.56f*s.metal)*inside*fog*.366f);
        float3 top=brass10::local(s.n,ex,ey,ez);
        float3 from=brass10::local(s.eye,ex,ey,ez);
        color+=brass10::rails(loc,top,from,s.albedo,s.rough,s.metal,u.stamp.y)*(.24f*inside);
        fixture=brass10::rectangle10(loc,top,from,s.albedo,s.rough,s.metal,
            u.stamp.y,floorplate?1.f:0.f,uint(u.randoms.z),pixel,inside*.79f);
        fixture.source=ex*fixture.source.x+ey*fixture.source.y+ez*fixture.source.z;
        color+=fixture.radiance;
        // The bright aperture illuminates the treadways on either side of
        // the jet, including the edge of the newly lifted deck.
        float open=inside*aperture*(.41f+.59f*spill);
        color+=float3(.83f,.947f,1.128f)*s.albedo*(open*(.138f-.083f*s.metal));
        // Two pairs of working catapults. The second sample moves away
        // from the lip as the burner lights, preventing a pinned halo.
        if(u.stamp.y>=952.f&&u.stamp.y<1175.f){
            for(uint j=67u;j<71u;j++){
                Gas10 m=jets[j];float k=m.u_gain.w;
                if(k<.003f)continue;
                float3 d=m.p_r.xyz-p;
                if(dot(d,d)>1100.f)continue;
                float size=m.p_r.w;
                bool rear=bodyID==20u&&j<69u;
                float3 source=m.p_r.xyz+m.d_L.xyz*min(2.2f,.25f*m.d_L.w);
                float3 jetLight=float3(1,.486,.187)*(2.1f+7.61f*sqrt(k))*smoothstep(0.f,.26f,k);
                jetLight*=rear?.092f:1.f;
                received+=area10(u,depth,s,source,1.53f*size,jetLight,true);
                received+=area10(u,depth,s,source+m.d_L.xyz*(.28f*m.d_L.w),size*2.7f,jetLight*float3(.31f,.42f,.58f),false);
            }
        }
    }
    for(uint i=0;i<u.counts.y;i++){
        Event10 e=ev[16+i];
        int kind=int(e.info.z+.25f),num=int(e.info.x+.25f);
        if(kind==12&&num==43){
            // Two finite sources in the open hoist. Feed RT4's fixture ray
            // only where the actual hangar lights are absent. Their shadows
            // then include the back of the coaming and passing fragments.
            float age=e.b.w;
            float live=e.rgbGain.w*smoothstep(1.857f,2.079f,age)*(1.f-smoothstep(4.25f,8.75f,age));
            float3 v=p-e.a.xyz;
            if(live>.001f&&dot(v,v)<9604.f){
                float t=age-1.853f;
                float gust=1.f+.17f*sin(8.7f*t)+.08f*sin(14.71f*t+.3f);
                float3 amber=float3(1.f,.244f,.067f)*(live*gust);
                float3 mainFire=e.a.xyz+ey*16.f+ex*.41f+ez*(6.72f+1.57f*sin(9.31f*t));
                float3 portFire=e.a.xyz+ey*14.f-ex*10.4f+ez*(2.68f+.96f*sin(13.13f*t+.29f));
                float3 a=area10(u,depth,s,mainFire,7.56f,amber*19.4f,true);
                float3 b=area10(u,depth,s,portFire,5.86f,amber*15.3f,true);
                received+=a+b;
                float wa=dot(a,float3(.2126f,.7152f,.0722f));
                float sum=wa+dot(b,float3(.2126f,.7152f,.0722f));
                if(sum>.001f&&fixture.weight<=.001f){
                    uint seed=pixel*0x3a9d8b27u+uint(u.randoms.z)*439621u;
                    float3 target=brass10::random10(seed)*sum<wa?mainFire:portFire;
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
            received+=area10(u,depth,s,vent.pos,vent.radius,vent.flux,true);
            continue;
        }
        if(kind==3&&num==43){
            float3 toDeck=p-e.a.xyz;
            if(dot(toDeck,toDeck)>147456.f||e.b.w<0.f||e.b.w>1.18f)continue;
            if(e.b.w<.198f){
                auto plug=brass10::scar(origin,ex,ey,ez,e.b.w);
                received+=area10(u,depth,s,plug.pos,plug.radius,plug.flux*e.rgbGain.w,true);
            }
            if(e.b.w>.092f){
                auto flare=brass10::chamber(origin,ex,ey,ez,e.b.w);
                received+=area10(u,depth,s,flare.pos,flare.radius,flare.flux*e.rgbGain.w,true);
            }
            continue;
        }
        if(kind==16&&num==360&&(bodyID==56u||(bodyID>=82u&&bodyID<=165u)))
            color=brass10::entryLip(color,p,e);
        if(kind>=14){
            float radius=max(.60f,e.a.w);
            float scale=kind==14?7.53f:kind==15?4.82f:.99f;
            if(num>=192&&num<=194)scale=9.76f;
            float power=e.rgbGain.w*scale/(radius*radius);
            if(num==201)power*=.27f*smoothstep(1101.f,1107.f,u.stamp.y);
            if(kind==16&&num==181)power*=.52f;
            float3 lamps=e.rgbGain.xyz*min(54.f,power);
            float3 dif=s.p-e.a.xyz;
            float bounce=.022f/(1.f+dot(dif,dif)/(3.21f*radius*radius));
            float reflectivity=(num>=192&&num<=194)?.297f:kind==16?.021f:.296f;
            float3 under=e.a.xyz-ez*max(0.f,dot(e.a.xyz-origin,ez)+22.81f);
            float3 recycled=lamps*(.842f+.86f*max(0.f,dot(-ez,s.n)))*float3(1.f,.85f,.71f);
            if(kind!=16||(num>=192&&num<=194))received+=area10(u,depth,s,under,radius*1.46f,recycled*reflectivity,false);
            received+=area10(u,depth,s,e.a.xyz,radius,lamps,true)+s.albedo*lamps*bounce;
            continue;
        }
        if(kind<0||kind>6||kind==1||e.rgbGain.w<.006f)continue;
        float life=e.info.w,age=e.b.w;
        if(age<0.f||age>=life)continue;
        float3 delta=p-e.a.xyz;
        if(dot(delta,delta)>e.a.w*e.a.w*103.f)continue;
        float f=age/max(.01f,life);
        float3 source=e.a.xyz;
        float size=e.a.w;
        float3 light=float3(1.f,.375f,.095f);
        float amount=0.f;
        if(kind==4){
            // Vaulted hangar. The front outruns the burning gas.
            float rise=smoothstep(.001f,.032f,age);
            float head=exp(-age*5.2f);
            float push=1.f-exp(-age*8.46f);
            source+=-ex*(18.9f*push)-ez*(1.9f*push)+ey*(3.28f*push);
            size=(4.6f+9.13f*push);
            amount=rise*(14.f*head+1.93f*(1.f-smoothstep(.26f,.58f,age)));
            light=mix(float3(1.f,.343f,.092f),float3(1.f,.781f,.476f),head);
        }else if(kind==2){
            float h=exp(-f*13.8f);
            source+=e.b.xyz*(e.a.w*.61f*(1.f-h));
            size*=.33f+.64f*(1.f-h);
            amount=9.4f*h+.96f*exp(-f*5.34f);
            light=mix(light,float3(1,.696f,.384f),h);
        }else if(kind==3||kind==5||kind==6){
            float h=smoothstep(.018f,.068f,f),k=1.f-smoothstep(.33f,.62f,f);
            if(kind==5)h=smoothstep(.0f,.031f,f);
            if(num==43){
                float pull=smoothstep(.105f,.205f,age);
                source+=float3(-29.8f,16.9f,-8.7f)*(1.f-smoothstep(.127f,.4f,age))*pull;
                light=mix(float3(1.f,.047f,.005f),light,pull);
                h*=pull;
            }
            source.z+=(num==22?-1.f:1.f)*e.a.w*(.093f+.45f*h);
            size*=.12f+.45f*h;
            amount=(1.68f+8.76f*exp(-f*7.42f))*h*k+(kind==3?.76f:3.74f)*exp(-age*21.f);
        }else{
            size*=.73f+.33f*smoothstep(.012f,.28f,f);
            amount=3.56f*exp(-f*5.26f);
        }
        if(amount<.025f)continue;
        amount*=e.rgbGain.w*(.91f+.19f*noise10(float3(7.7f*num,age*18.6f,num*-.21f)));
        received+=area10(u,depth,s,source,size,light*amount,true);
    }
    return color+received;
}

// In-scattering inside the torn hangar. The optical path ends at the first
// opaque body, including in the reflected view. Anchor density to the air
// inside the moving hull and integrate the finite light volume along the ray.
inline float3 vault10(constant Uniform10 &u,const device Event10 *ev,Pose10 carrier,
                      float3 eye,float3 ray,float limit,float3 scene,texture3d<float> volume){
    float frame=u.stamp.y;
    if(frame<1097.f||frame>=1348.f)return scene;
    float3 origin=float3(carrier.a.w,carrier.b.w,carrier.c.w);
    float3 a=float3(carrier.a.x,carrier.b.x,carrier.c.x);
    float3 b=float3(carrier.a.y,carrier.b.y,carrier.c.y);
    float3 c=float3(carrier.a.z,carrier.b.z,carrier.c.z);
    float3 local=eye-origin;
    float3 o=float3(dot(local,a),dot(local,b),dot(local,c));
    float3 d=float3(dot(ray,a),dot(ray,b),dot(ray,c));
    float3 inv=1.f/copysign(max(abs(d),1.e-7f),d);
    float3 v0=(float3(-200.f,-265.f,-23.02f)-o)*inv;
    float3 v1=(float3(-97.f,-94.f,5.f)-o)*inv;
    float3 lo=min(v0,v1),hi=max(v0,v1);
    float t0=max(max(max(lo.x,lo.y),lo.z),0.f);
    float t1=min(min(min(hi.x,hi.y),hi.z),limit);
    if(t0>t1||t1-t0<.08f)return scene;
    float age=smoothstep(1097.f,1111.f,frame)*(1.f-smoothstep(1273.f,1348.f,frame));
    float collapse=smoothstep(1170.f,1209.f,frame);
    float lengthPath=t1-t0;

    // The part of the atmosphere reached by the detonation.
    float3 flow=float3(-3.71f,-6.15f,3.8f)*u.stamp.z;
    float3 center=float3(-111.f,-163.f,-10.f);
    float progress=frame<1101.f?(frame-1097.f)*2.21f:8.84f+(frame-1101.f)*.735f+max(0.f,frame-1179.f)*2.78f;
    float optical=0.f;
    float3 fill=float3(0.f);
    for(int k=0;k<6;k++){
        float3 v=o+(t0+(float(k)+.5f)*lengthPath/6.f)*d;
        float3 w=(v-flow)*float3(.0804f,.067f,.127f);
        float4 a0=bwBillow10::micro(volume,w);
        float4 a1=bwBillow10::micro(volume,2.38f*w+a0.xyz*.88f);
        float dust=max(.07f,.46f+.66f*a0.x+.42f*a1.z+.14f*a1.y);
        float reach=smoothstep(-1.6f,12.f,progress-length(v-center));
        float taper=smoothstep(-265.f,-246.f,v.y)*(1.f-smoothstep(-131.f,-95.f,v.y));
        taper*=smoothstep(-201.f,-186.f,v.x)*(1.f-smoothstep(-107.f,-96.f,v.x));
        float density=dust*taper*age*(.13f+.87f*reach);
        float god=smoothstep(.22f,.81f,.46f+.52f*a1.y+.32f*a0.z);
        float outside=smoothstep(132.f,215.f,-v.y);
        fill+=density*(.27f+.69f*god)*outside*float3(.06f,.085f,.115f);
        optical+=density;
    }
    optical=optical*lengthPath*(.0064f-.001f*collapse)/6.f;
    float tr=exp(-optical);
    float3 illuminated=float3(0.f);
    for(uint i=0u;i<u.counts.y;++i){
        Event10 e=ev[16+i];
        int kind=int(e.info.z+.25f);
        if(kind<14)continue;
        float3 v=e.a.xyz-eye;
        float dist=dot(ray,v);
        float3 separation=v-dist*ray;
        float R=max(2.4f,e.a.w);
        float r2=dot(separation,separation)+R*R;
        if(r2>122.f*R*R||dist<t0-4.1f*R||dist>t1+4.1f*R)continue;
        float target=rsqrt(r2);
        float3 q=o+d*clamp(dist,t0,t1);
        // Analytic integral of 1/(r²+d²) on a bounded path.
        float solid=target*(atan((t1-dist)*target)-atan((t0-dist)*target));
        float vis=smoothstep(t0-4.f*R,t0,dist)*(1.f-smoothstep(t1+.26f*R,t1+3.f*R,dist));
        float hit=smoothstep(-1.f,2.f,(progress-length(q-center))*.11f);
        float3 tint=mix(e.rgbGain.xyz,float3(1.f,.82f,.59f),.21f);
        float intensity=min(510.f,e.rgbGain.w)*solid*vis*(.12f+.88f*hit);
        intensity*=1.f-smoothstep(56.f,122.f,r2/(R*R));
        illuminated+=tint*intensity;
    }
    float variation=.71f+.43f*smoothstep(.184f,.71f,optical/max(.01f,lengthPath*(.0064f-.001f*collapse)));
    float3 lum=illuminated*(.00252f-.00131f*collapse)*age*(.49f+.51f*tr)*variation;
    return scene*tr+lum+fill*lengthPath*.0014f;
}

