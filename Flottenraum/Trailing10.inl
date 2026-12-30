// Member of Metal10. The central transverse frames disappear shortly after
// rupture. Recover the initial motion from the wound track, independent of
// the central mesh, and release smoke from the two remaining deck edges.
void trailing10(Event10 *eventsAtSample,const Pose10 *at,int frame,float stage,uint4 &counts)const {
    // The two primary fuel seams use the same local centres and ignition
    // times as the high-resolution fluid cache. Both remain in the rotating
    // hull frame. Parcels already released have independent momentum.
    if(frame<686 || frame>1345 || cfg.nb<17 || cfg.nf<720)return;
    auto gate=[](float a,float b,float x){
        float s=std::clamp((x-a)/(b-a),0.f,1.f);
        return s*s*(3.f-2.f*s);
    };
    Event10 *jets=eventsAtSample+16;
    auto store=[&](Event10 q){if(counts.y<32)jets[counts.y++]=q;};
    // The short underside flare is the lowest of the three feed lines on
    // the rear half. Release it once, in the world frame, then let its
    // momentum decay while the split continues to move ahead and tumble.
    float delay=6.78f/24.f;
    float elapsed=stage-clocks[672].x-delay;
    if(elapsed>0.f && elapsed<2.31f){
        auto cheek=[&](int f){
            const auto &m=poses[f*cfg.nb+14];
            const float3 p{2.421f,-6.786f,-.821f};
            return float3{m.a.w+simd_dot(m.a.xyz,p),m.b.w+simd_dot(m.b.xyz,p),m.c.w+simd_dot(m.c.xyz,p)};
        };
        float3 v=(cheek(687)-cheek(686))/(clocks[687].x-clocks[686].x);
        float3 p=cheek(686)+v*(clocks[672].x+delay-clocks[686].x);
        float carry=-2.51f*std::expm1(-elapsed/2.51f);
        float thrust=-.88f*std::expm1(-elapsed/.88f);
        float3 centre=p+v*carry+float3{-31.8f,-.89f,37.f}*(elapsed-carry)
                        +float3{-75.8f,-9.4f,-47.f}*thrust;
        float turn=-.22f+.12f*gate(.32f,2.4f,elapsed);
        float3 axis=unit(float3{turn,.147f,1.f});
        float R=12.4f+12.62f*gate(.037f,1.30f,elapsed);
        float strength=gate(.022f,.47f,elapsed)*(1.f-gate(.89f,2.31f,elapsed));
        float part=.012f-.945f*std::expm1(-elapsed/5.145f);
        if(strength>.0005f){
            store(Event10{simd_make_float4(centre,R),simd_make_float4(axis,elapsed),
                          float4{0.f,0.f,0.f,strength},float4{377.f,14.f,11.f,part}});
        }
    }
    auto central=[&](){
        const auto &source=contacts[719*32]; // Snipe track, frame 720
        const auto &prior=contacts[715*32];
        if(int(source.info.x+.25f)!=13||int(source.info.z+.25f)!=2||
           int(prior.info.x+.25f)!=13||source.info.w<.01f)return;
        float age=stage-clocks[719].x+source.b.w;
        float life=source.info.w;
        float t=age-.56f*life;
        if(t<0.f||age>=10.3f)return;
        // Follow the same billow with the same seed. At handoff its position,
        // radius and phase and their first derivatives agree with the blast.
        float3 vel=(source.a.xyz-prior.a.xyz)/(clocks[719].x-clocks[715].x);
        float carried=-1.72f*std::expm1(-t/1.72f);
        float slip=t-carried;
        float3 wind{-13.8f,-.89f,3.8f};
        float3 center=source.a.xyz+vel*(age-source.b.w)+(wind-vel)*slip;
        float phase=.56f-.437f*std::expm1(-t/(.437f*life));
        phase+=.020f*std::exp(-phase*9.f);
        float spread=1.f+.12f*slip;
        float strength=std::exp(-.286f*(t+.43f*std::expm1(-t/.43f)))*(1.f-gate(5.4f,9.3f,age));
        if(strength>.0005f){
            Event10 cloud{simd_make_float4(center,source.a.w*1.13f*spread),
                simd_make_float4(unit(source.b.xyz),t),float4{slip,spread,0,strength},
                float4{13.f,16.f,10.f,phase}};
            bool replaced=false;
            for(uint32_t j=0;j<counts.y;j++){
                if(int(jets[j].info.z+.25f)==2&&int(jets[j].info.x+.25f)==13){
                    jets[j]=cloud;replaced=true;break;
                }
            }
            if(!replaced)store(cloud);
        }

    };
    central();
    for(int id=14;id<=15;++id){
        const bool aft=id==14;
        const float local=stage-clocks[672].x;
        const float age=local-(aft?11.4f:13.f)/24.f;
        if(age<=.001f || simd_dot(at[id].a.xyz,at[id].a.xyz)<.1f)continue;
        const float3 socketPoint=aft?float3{-1.42f,-3.3f,1.38f}:float3{19.516f,1.35f,-1.4f};
        auto socketAt=[&](const Pose10 &m){
            return float3{m.a.w+simd_dot(m.a.xyz,socketPoint),m.b.w+simd_dot(m.b.xyz,socketPoint),
                          m.c.w+simd_dot(m.c.xyz,socketPoint)};
        };
        float3 origin=socketAt(at[id]);
        if(origin.z<=-52.f)continue;
        auto history=[&](float time,bool tangent=false){
            int low=0,high=std::min(int(cfg.nf)-1,frame+3);
            while(high-low>1){
                int j=(low+high)/2;
                if(clocks[j].x<time)low=j;else high=j;
            }
            float w=std::clamp((time-clocks[low].x)/std::max(.0001f,clocks[high].x-clocks[low].x),0.f,1.f);
            const auto &m=poses[low*cfg.nb+id],&n=poses[high*cfg.nb+id];
            float3 a=tangent?float3{m.a.x,m.b.x,m.c.x}:socketAt(m);
            float3 b=tangent?float3{n.a.x,n.b.x,n.c.x}:socketAt(n);
            return a+(b-a)*w;
        };
        const float phase=aft?3.57f:.86f;
        const float sign=aft?1.f:-1.f;
        auto parcel=[&](float dt){
            float3 release=history(stage-dt);
            float3 motion=(release-history(stage-dt-.079f))*(1.f/.079f);
            float h=24.f*(age-dt);
            float gust=std::sin(.76f*h+phase);
            // The through-flow leaves along the local 68 degree course.
            // Hull yaw is 112 degrees, so the common world axis is -X.
            float3 jet{aft?-34.2f:-31.7f,-sign*1.17f-1.91f*gust,
                       (aft?10.37f:12.81f)+2.17f*std::sin(phase+.199f*h)};
            float3 wind{-13.8f,-.89f,aft?16.4f:14.1f};
            float carry=-1.24f*std::expm1(-dt/1.24f);
            float thrust=-.85f*std::expm1(-dt/.85f);
            // Flow inside the split hull is guided by the broken longitudinal
            // channels to the open edges near local X=10 m. Once past the
            // lip that impulse decays much faster than the main stream.
            float freeTime=std::max(0.f,dt-.55f);
            float3 forward=history(stage-freeTime,true);
            // The initially hot stream entrains the fast air in the slipstream.
            // Horizontal inertia lasts longer than the vertical component.
            float entrained=freeTime+.64f*std::expm1(-freeTime/.64f);
            float3 shear=(motion-wind)*(aft?.511f:.776f);
            shear.z=5.1f;
            float breach=-.43f*std::expm1(-dt/.43f);
            return release+motion*carry+jet*thrust+wind*(dt-carry)+shear*entrained+forward*((aft?57.5f:-29.f)*breach);
        };
        float span=std::min(age,aft?2.48f:2.17f);
        // Below the waterline no new fuel enters the wake. Track the
        // surviving parcels from their last airborne release time. Using
        // the submerged hull velocity here would fold the tail back on
        // itself at the sudden change in drag.
        float wet=0.f;
        if(origin.z<0.f){
            int low=std::max(0,frame-96),high=std::min(int(cfg.nf)-1,frame+3);
            while(high-low>1){
                int j=(low+high)/2;
                if(socketAt(poses[j*cfg.nb+id]).z>0.f)low=j;else high=j;
            }
            float z0=socketAt(poses[low*cfg.nb+id]).z;
            float z1=socketAt(poses[high*cfg.nb+id]).z;
            float u=std::clamp(z0/std::max(.0001f,z0-z1),0.f,1.f);
            wet=std::max(0.f,stage-(clocks[low].x+u*(clocks[high].x-clocks[low].x)));
        }
        float3 warm=parcel(std::min(age,.55f)+wet)-origin;
        float3 tail=parcel(span+wet)-origin;
        if(origin.z<68.f){
            // A cooling packet can spread along the surface, then rise.
            float floor=5.1f+7.6f*wet-origin.z;
            float h=std::clamp(.5f+(floor-warm.z)/12.f,0.f,1.f);
            warm.z+=h*(floor-warm.z)+6.f*h*(1.f-h);
        }
        float h=24.f*age;
        float swell=.89f+.125f*std::sin(.286f*h+phase)+.087f*std::cos(.44f*h-2.1f*phase);
        float gain=gate(.025f,.287f,age)*gate(0.f,21.f,origin.z)*swell;
        gain*=(1.f+(aft?.28f:.19f)*gate(.66f,1.58f,age))*(1.f-.57f*gate(2.17f,5.16f,age));
        float r=aft?3.466f:3.94f;
        float R=r+span*(aft?13.72f:13.21f);
        // Intersect the actual wing and exhaust paths with the smoke curve.
        // The extra half-width records the displacement, and info.y its
        // centre along the wake. Both are independent of the viewing axis.
        float station=.5f;
        if(cfg.nb>19 && span>.66f && origin.z>0.f){
            float3 air=tail-warm;
            float length2=simd_dot(air,air);
            float3 bend=(warm-air*(.55f/(span-.55f)))*.273f;
            bend=bend-air*(simd_dot(air,bend)/std::max(.01f,length2));
            float peak=0.f,normalizer=.00001f,centre=.000005f;
            for(int j=17;j<=19;j++){
                const Pose10 &jet=at[j];
                float3 hub{jet.a.w,jet.b.w,jet.c.w};
                float3 forward{jet.a.x,jet.b.x,jet.c.x};
                float3 d=origin+warm-hub;
                if(simd_dot(d,d)>80000.f || simd_dot(forward,forward)<.5f)continue;
                forward=unit(forward);
                for(int k=0;k<=14;k++){
                    float s=float(k)*(1.f/14.f);
                    float3 p=d+air*s+bend*(4.f*s*(1.f-s));
                    float axial=simd_dot(p,forward);
                    float coupling=gate(-143.f,-51.f,axial)*(1.f-gate(11.f,38.f,axial));
                    if(coupling<=0.f)continue;
                    float3 separation=p-forward*axial;
                    float rho=2.42f*r+(R-2.42f*r)*s*(1.551f-.551f*s);
                    float disk=8.1f+.44f*rho+.108f*std::max(0.f,-axial);
                    float u=coupling*std::exp(-.5f*simd_dot(separation,separation)/(disk*disk));
                    peak=std::max(peak,u);
                    float weight=u*u*u*u;
                    centre+=weight*s;
                    normalizer+=weight;
                }
            }
            station=centre/normalizer;
            R+=4.8f*gate(.1f,.84f,peak);
        }
        store(Event10{simd_make_float4(origin,r),simd_make_float4(tail,age),
                      simd_make_float4(warm,gain),float4{aft?370.f:371.f,station,11.f,R}});
    }

}
