// Generated from Trailing10.inl and Cast10.inl by stageevents10.py
#pragma once
#include "common10.cuh"
#include <map>
namespace bw {
struct StageEvents10 {
    Config cfg{};
    const Pose *poses=nullptr;
    std::vector<Event10> rounds,contacts,flash;
    std::vector<float4> clocks;
    std::vector<float2> waveTime;
    std::vector<Event10> samples;
    Array<Event10> gpu;
    void prepare(const fs::path& home,Config g,const Pose* timeline){
        if(g.nf!=3907||g.nb<17)throw std::runtime_error("Wrong stage for event table");
        cfg=g;poses=timeline;
        auto data=home/"meshtest/tracks";
        rounds=load<Event10>(data/"round.bin",16*cfg.nf);
        contacts=load<Event10>(data/"impact.bin",32*cfg.nf);
        flash=load<Event10>(data/"muzzle.bin",32*cfg.nf);
        clocks=load<float4>(data/"clock.bin",cfg.nf);
        waveTime=load<float2>(home/"tidetest/clock10.f32",cfg.nf);
        gpu.alloc(80);samples.resize(80);
        kindle();
    }
// Member of Metal10. The central transverse frames disappear shortly after
// rupture. Recover the initial motion from the wound track, independent of
// the central mesh, and release smoke from the two remaining deck edges.
void trailing10(Event10 *eventsAtSample,const Pose *at,int frame,float stage,uint4 &counts)const {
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
            const v3 p{2.421f,-6.786f,-.821f};
            return v3{m.a.w+dot(from4(m.a),p),m.b.w+dot(from4(m.b),p),m.c.w+dot(from4(m.c),p)};
        };
        v3 v=(cheek(687)-cheek(686))/(clocks[687].x-clocks[686].x);
        v3 p=cheek(686)+v*(clocks[672].x+delay-clocks[686].x);
        float carry=-2.51f*std::expm1(-elapsed/2.51f);
        float thrust=-.88f*std::expm1(-elapsed/.88f);
        v3 centre=p+v*carry+v3{-31.8f,-.89f,37.f}*(elapsed-carry)
                        +v3{-75.8f,-9.4f,-47.f}*thrust;
        float turn=-.22f+.12f*gate(.32f,2.4f,elapsed);
        v3 axis=unit(v3{turn,.147f,1.f});
        float R=12.4f+12.62f*gate(.037f,1.30f,elapsed);
        float strength=gate(.022f,.47f,elapsed)*(1.f-gate(.89f,2.31f,elapsed));
        float part=.012f-.945f*std::expm1(-elapsed/5.145f);
        if(strength>.0005f){
            store(Event10{with4(centre,R),with4(axis,elapsed),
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
        v3 vel=(from4(source.a)-from4(prior.a))/(clocks[719].x-clocks[715].x);
        float carried=-1.72f*std::expm1(-t/1.72f);
        float slip=t-carried;
        v3 wind{-13.8f,-.89f,3.8f};
        v3 center=from4(source.a)+vel*(age-source.b.w)+(wind-vel)*slip;
        float phase=.56f-.437f*std::expm1(-t/(.437f*life));
        phase+=.020f*std::exp(-phase*9.f);
        float spread=1.f+.12f*slip;
        float strength=std::exp(-.286f*(t+.43f*std::expm1(-t/.43f)))*(1.f-gate(5.4f,9.3f,age));
        if(strength>.0005f){
            Event10 cloud{with4(center,source.a.w*1.13f*spread),
                with4(unit(from4(source.b)),t),float4{slip,spread,0,strength},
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
        if(age<=.001f || dot(from4(at[id].a),from4(at[id].a))<.1f)continue;
        const v3 socketPoint=aft?v3{-1.42f,-3.3f,1.38f}:v3{19.516f,1.35f,-1.4f};
        auto socketAt=[&](const Pose &m){
            return v3{m.a.w+dot(from4(m.a),socketPoint),m.b.w+dot(from4(m.b),socketPoint),
                          m.c.w+dot(from4(m.c),socketPoint)};
        };
        v3 origin=socketAt(at[id]);
        if(origin.z<=-52.f)continue;
        auto history=[&](float time,bool tangent=false){
            int low=0,high=std::min(int(cfg.nf)-1,frame+3);
            while(high-low>1){
                int j=(low+high)/2;
                if(clocks[j].x<time)low=j;else high=j;
            }
            float w=std::clamp((time-clocks[low].x)/std::max(.0001f,clocks[high].x-clocks[low].x),0.f,1.f);
            const auto &m=poses[low*cfg.nb+id],&n=poses[high*cfg.nb+id];
            v3 a=tangent?v3{m.a.x,m.b.x,m.c.x}:socketAt(m);
            v3 b=tangent?v3{n.a.x,n.b.x,n.c.x}:socketAt(n);
            return a+(b-a)*w;
        };
        const float phase=aft?3.57f:.86f;
        const float sign=aft?1.f:-1.f;
        auto parcel=[&](float dt){
            v3 release=history(stage-dt);
            v3 motion=(release-history(stage-dt-.079f))*(1.f/.079f);
            float h=24.f*(age-dt);
            float gust=std::sin(.76f*h+phase);
            // The through-flow leaves along the local 68 degree course.
            // Hull yaw is 112 degrees, so the common world axis is -X.
            v3 jet{aft?-34.2f:-31.7f,-sign*1.17f-1.91f*gust,
                       (aft?10.37f:12.81f)+2.17f*std::sin(phase+.199f*h)};
            v3 wind{-13.8f,-.89f,aft?16.4f:14.1f};
            float carry=-1.24f*std::expm1(-dt/1.24f);
            float thrust=-.85f*std::expm1(-dt/.85f);
            // Flow inside the split hull is guided by the broken longitudinal
            // channels to the open edges near local X=10 m. Once past the
            // lip that impulse decays much faster than the main stream.
            float freeTime=std::max(0.f,dt-.55f);
            v3 forward=history(stage-freeTime,true);
            // The initially hot stream entrains the fast air in the slipstream.
            // Horizontal inertia lasts longer than the vertical component.
            float entrained=freeTime+.64f*std::expm1(-freeTime/.64f);
            v3 shear=(motion-wind)*(aft?.511f:.776f);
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
        v3 warm=parcel(std::min(age,.55f)+wet)-origin;
        v3 tail=parcel(span+wet)-origin;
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
            v3 air=tail-warm;
            float length2=dot(air,air);
            v3 bend=(warm-air*(.55f/(span-.55f)))*.273f;
            bend=bend-air*(dot(air,bend)/std::max(.01f,length2));
            float peak=0.f,normalizer=.00001f,centre=.000005f;
            for(int j=17;j<=19;j++){
                const Pose &jet=at[j];
                v3 hub{jet.a.w,jet.b.w,jet.c.w};
                v3 forward{jet.a.x,jet.b.x,jet.c.x};
                v3 d=origin+warm-hub;
                if(dot(d,d)>80000.f || dot(forward,forward)<.5f)continue;
                forward=unit(forward);
                for(int k=0;k<=14;k++){
                    float s=float(k)*(1.f/14.f);
                    v3 p=d+air*s+bend*(4.f*s*(1.f-s));
                    float axial=dot(p,forward);
                    float coupling=gate(-143.f,-51.f,axial)*(1.f-gate(11.f,38.f,axial));
                    if(coupling<=0.f)continue;
                    v3 separation=p-forward*axial;
                    float rho=2.42f*r+(R-2.42f*r)*s*(1.551f-.551f*s);
                    float disk=8.1f+.44f*rho+.108f*std::max(0.f,-axial);
                    float u=coupling*std::exp(-.5f*dot(separation,separation)/(disk*disk));
                    peak=std::max(peak,u);
                    float weight=u*u*u*u;
                    centre+=weight*s;
                    normalizer+=weight;
                }
            }
            station=centre/normalizer;
            R+=4.8f*gate(.1f,.84f,peak);
        }
        store(Event10{with4(origin,r),with4(tail,age),
                      with4(warm,gain),float4{aft?370.f:371.f,station,11.f,R}});
    }

}

struct FlameAnchor{int id,actor,f;float t,r,life;v3 local;};
std::vector<FlameAnchor> fires;
// Pivot of the two ammunition hoists in the parent hull coordinate space.
static v3 socket(int id,v3 p){
    if(id==14)return v3{444.f,0.f,65.94f};
    if(id==43)return v3{-231.f,-158.f,68.155f};
    return p;
}
void kindle(){
    
    std::map<int,bool> seen;
    for(int f=0;f<cfg.nf;f++)for(int k=0;k<32;k++){
        auto &c=contacts[f*32+k];
        int type=int(c.info.z+.25f),id=int(c.info.x+.25f),actor=int(c.info.y+.25f);
        bool small=id==6||id==25||id==32;
        if(c.rgbGain.w<.04f||seen[id]||(type<2&&!small)||(type==6&&id!=35)||actor<0||actor>=cfg.nb)continue;
        seen[id]=true;
        auto &p=poses[f*cfg.nb+actor];v3 tr{p.a.w,p.b.w,p.c.w};
        v3 v=from4(c.a)-tr;
        v3 pos=from4(p.a)*v.x+from4(p.b)*v.y+from4(p.c)*v.z;
        float life=small?(id==6?6.8f:9.f):type==2?7.3f:id==14?41.5f:id==35?26.f:id==22?5.8f:id==20?46.f:34.f;
        fires.push_back({id,actor,f,clocks[f].x-(small?c.b.w:0.f),c.a.w,life,socket(id,pos)});
    }
    // Flash propagation from S2 into adjoining ammunition spaces. Frames
    // are the post-edit shot keys. No extra projectile is spawned.
    if(cfg.nf==3907&&cfg.nb>=5){
        fires.push_back({340,0,1738,clocks[1738].x-.006f,56.f,12.42f,{-369.f,-106.f,68.04f}});
        fires.push_back({341,4,1751,clocks[1751].x-.008f,65.f,10.36f,{-514.f,-177.f,68.12f}});
        fires.push_back({342,0,1746,clocks[1746].x-.004f,16.f,16.3f,{-318.f,-85.f,63.77f}});
    }
}
// Emit a continuous wake in world space. The end and the bend come from
// earlier poses of the wound, so the wake lifts away as the ship falls.
void afterfire10(const FlameAnchor& g,const Pose *at,int frame,float stage,Event10 *e,uint4& counts)const{
    const int id=g.id;
    const bool bay=id==20,belt=id==21,fan=id==22,tower=id==35;
    const float age=stage-g.t;
    const bool picket=id==6,vent=id==25||id==32;
    const bool secondary=id==340||id==341,oil=id==342;
    if(secondary&&age>0.f&&counts.y<32){
        const auto& beam=at[g.actor];
        float life=id==340?1.66f:1.88f;
        if(age<life){
            // The first volley travels up through the deck, the next vents along a beam.
            v3 localTip=g.local;
            float a=std::min(1.f,age/.148f);
            float progress=a*a*(3.f-2.f*a);
            localTip.z+=(id==340?-21.8f:4.7f)*(1.f-progress);
            localTip.z+=progress*(id==340?4.7f:7.3f);
            v3 d=id==340?v3{-.87f,-.136f,.752f}:v3{-.61f,-.325f,.94f};
            v3 centre{beam.a.w+dot(from4(beam.a),localTip),beam.b.w+dot(from4(beam.b),localTip),beam.c.w+dot(from4(beam.c),localTip)};
            v3 axis=unit(v3{dot(from4(beam.a),d),dot(from4(beam.b),d),dot(from4(beam.c),d)});
            float gain=(id==340?.89f:.74f)*std::min(1.f,age*68.f);
            e[16+counts.y++]=Event10{with4(centre,g.r),with4(axis,age),float4{1.f,.364f,.055f,gain},
                float4{float(id),float(g.actor),5.f,life}};
        }
    }
    const float wait=secondary?.358f:oil?.028f:picket?.11f:vent?.08f:bay?.108f:fan?.63f:tower?.73f:1.04f;
    if(age<=wait||age>=g.life||counts.y>=32)return;
    const int body=g.actor;
    const auto& m=at[body];
    if(dot(from4(m.a),from4(m.a))<.1f)return;
    auto gate=[](float a,float b,float x){
        float s=std::clamp((x-a)/(b-a),0.f,1.f);
        return s*s*(3.f-2.f*s);
    };
    // BW 31 opens at y=-251. BW 38 is the internal service wall, much
    // farther inside than the opening. The drive vent faces downward.
    v3 site=g.local;
    if(bay)site=v3{-117.f,-248.7f,-10.9f};
    if(fan)site=v3{425.9f,-204.13f,-69.68f};
    if(belt)site=v3{387.f,-207.f,58.4f};
    if(tower)site=v3{-655.f,73.f,86.f};
    auto mount=[](const Pose& a,v3 point){
        return v3{a.a.w+dot(from4(a.a),point),a.b.w+dot(from4(a.b),point),a.c.w+dot(from4(a.c),point)};
    };
    v3 origin=mount(m,site);
    float gain=gate(wait,wait+(oil?.205f:secondary?.394f:picket||vent?.19f:bay?.25f:.86f),age)*(1.f-gate(g.life-(fan?1.56f:4.7f),g.life,age));
    gain*=gate(2.f,fan?41.f:118.f,origin.z);
    if(gain<.0005f)return;
    auto add=[&](v3 start,v3 line,v3 bend,float r,float R,float span,float weight,float seed){
        if(counts.y>=32||dot(line,line)<4.f||weight<.0005f)return;
        e[16+counts.y++]=Event10{with4(start,r),with4(line,age),
            with4(bend,weight),float4{seed,span,12.f,R}};
    };
    if(bay){
        v3 deep=mount(m,v3{-113.f,-169.f,-13.f});
        float reach=gate(wait,wait+.19f,age);
        add(deep,(origin-deep)*reach,v3{-2.7f,0.f,4.7f},9.1f,11.5f,.77f,.87f*gain*gate(2.f,48.f,deep.z),120.f);
    }
    const float duration=std::min(age-wait,picket?2.36f:vent?1.8f:bay?4.7f:fan?1.54f:tower?3.9f:5.2f);
    const float drag=secondary?.379f:oil?.238f:picket?.176f:vent?.30f:fan?.31f:.49f;
    const v3 air{picket?-5.f:-21.f,-7.3f,picket?6.f:vent?7.f:fan?1.4f:bay?51.f:tower?58.f:66.f};
    // Vent exhaust initially moves away from the hull. The picket rolls,
    // so derive the outward vector from its own starboard plating.
    const v3 side{m.a.y,m.b.y,m.c.y};
    const v3 push=picket?side*19.f+v3{28.f,0.f,17.f}:
        vent?side*(id==32?46.f:13.f)+v3{19.f,0.f,id==32?-38.f:-61.f}:bay?v3{0.f,-104.f,66.f}:fan?v3{0.f,-17.f,-107.f}:v3{0.f,0.f,87.f};
    auto history=[&](float sec){
        int lo=0,hi=frame;
        while(hi-lo>1){
            int mid=(lo+hi)/2;
            if(clocks[mid].x<sec)lo=mid;else hi=mid;
        }
        float w=std::clamp((sec-clocks[lo].x)/std::max(.0001f,clocks[hi].x-clocks[lo].x),0.f,1.f);
        v3 a=mount(poses[lo*cfg.nb+body],site),b=mount(poses[hi*cfg.nb+body],site);
        return a+(b-a)*w;
    };
    auto parcel=[&](float dt){
        v3 a=history(stage-dt);
        v3 speed=(a-history(stage-dt-.115f))*(1.f/.115f);
        float coast=-drag*std::expm1(-dt/drag);
        return a+(speed+push)*coast+air*(dt-coast);
    };
    v3 line=parcel(duration)-origin;
    float sq=dot(line,line);
    if(sq<4.f)return;
    v3 middle=parcel(.56f*duration)-origin;
    float u=std::clamp(dot(middle,line)/sq,.14f,.86f);
    v3 bend=(middle-line*u)*(.25f/(u*(1.f-u)*(1.78f-1.56f*u)));
    float r=secondary?(id==341?19.f:17.f):oil?9.47f:picket?6.48f:vent?9.27f:bay?19.7f:fan?31.f:tower?27.f:belt?41.f:36.f;
    float R=r+(secondary?15.7f:oil?10.3f:picket?11.8f:vent?13.f:bay?19.f:fan?18.f:tower?19.f:24.f)*duration;
    add(origin,line,bend,r,R,duration,gain*(secondary?.817f:oil?.85f:bay?1.21f-.38f*gate(8.f,16.f,age):fan?.93f:tower?.84f:1.f),float(id));
}
uint4 eventList(Event10 *e,const Pose *at,int frame,float stage)const{
    auto select=[](Event10* v,int n){
        uint32_t j=0;
        for(int i=0;i<n;i++)if(v[i].rgbGain.w>.0001f)v[j++]=v[i];
        return j;
    };
    uint4 counts{select(e,16),select(e+16,32),select(e+48,32),uint32_t(!waveTime.empty())};
    for(uint32_t i=16;i<16+counts.y;++i){
        auto &v=e[i];
        int id=int(v.info.x+.25f);
        if(int(v.info.z+.25f)!=3 || (id!=14 && id!=43))continue;
        float age=v.b.w/std::max(.01f,v.info.w);
        float a=std::clamp((age-(id==14?.047f:.018f))/(id==14?.17f:.142f),0.f,1.f);
        auto &p=at[int(v.info.y+.25f)];
        v3 q=socket(id,{});
        v3 pos{p.a.w+dot(from4(p.a),q),p.b.w+dot(from4(p.b),q),p.c.w+dot(from4(p.c),q)};
        v.a=with4(mix(from4(v.a),pos,a*a*(3.f-2.f*a)),v.a.w);
    }
    if(frame>=672 && frame<687 && counts.y<32){
        auto &m=at[16];
        v3 v{10.43292f,-14.20850f,.16817f};
        v3 pos{m.a.w+dot(from4(m.a),v),m.b.w+dot(from4(m.b),v),m.c.w+dot(from4(m.c),v)};
        v3 outward{-m.a.y,-m.b.y,-m.c.y};
        e[16+counts.y++]=Event10{with4(pos,1.12f),with4(outward,0.f),float4{1,.39,.09,1},float4{13.f,16.f,9.f,.51f}};
    }
    // Four staggered leaks open along the rotating S2 race. Their flashes
    // are obscured by the plates until the housing has lifted clear.
    if(frame>=1726 && frame<1746){
        const auto &m=at[0];
        for(int i=0;i<4&&counts.y<32;i++){
            float phase=(i==0?.096f:i==1?.141f:i==2?.253f:.321f);
            float age=stage-clocks[1724].x-phase;
            if(age<0.f||age>=.398f)continue;
            float a=i==0?-2.65f:i==1?-2.21f:i==2?-3.31f:-1.49f;
            float x=std::cos(a),y=std::sin(a);
            v3 point{-231.f+38.43f*x,-158.f+38.43f*y,70.67f};
            v3 pos{m.a.w+dot(from4(m.a),point),m.b.w+dot(from4(m.b),point),m.c.w+dot(from4(m.c),point)};
            v3 v{x,y,.096f+i*.049f};
            v3 axis=unit(v3{dot(from4(m.a),v),dot(from4(m.b),v),dot(from4(m.c),v)});
            float r=i==0?4.7f:i==1?3.9f:i==2?5.4f:3.34f;
            float gain=(i==2?.96f:.75f)*std::min(1.f,108.f*age);
            e[16+counts.y++]=Event10{with4(pos,r),with4(axis,age),float4{1,.42,.1,gain},
                float4{145.f+i,0.f,13.f,.4f}};
        }
    }
    // AV 22 A. Use each barrel's recoiling joint and the actual aperture,
    // including the short delay between discharges. Only spent gas remains.
    if(frame>=425&&frame<452&&cfg.nb>60){
        for(int i=0;i<2&&counts.y<32;i++){
            const auto& m=at[59+i];
            float age=stage-clocks[425].x+(i?.0136f:.03192f);
            if(age<.035f||age>=1.f)continue;
            v3 point{130.32f,i?20.067f:-20.067f,0.f};
            v3 pos{m.a.w+dot(from4(m.a),point),m.b.w+dot(from4(m.b),point),m.c.w+dot(from4(m.c),point)};
            v3 axis{m.a.x,m.b.x,m.c.x};
            float coast=-std::expm1(-age*5.8f);
            v3 line=axis*(61.f*coast-43.f*age)+v3{0.f,-6.8f,37.f}*age;
            v3 bend=axis*(6.3f*age)+v3{0.f,0.f,-6.8f}*age;
            float opacity=.56f*std::min(1.f,(age-.035f)*9.f)*(1.f-age)*(1.f-age);
            e[16+counts.y++]=Event10{with4(pos,6.7f),with4(line,age),
                with4(bend,opacity),float4{130.f+i,age,12.f,9.f+17.f*age}};
        }
    }
    for(auto g:fires){
        if(frame<g.f||counts.y>=32)continue;
        if(g.id!=13){
            afterfire10(g,at,frame,stage,e,counts);
            continue;
        }
        float age=stage-g.t;
        if(age<.51f||age>=g.life)continue;
        auto &p=at[g.actor];
        if(dot(from4(p.a),from4(p.a))<.1f)continue;
        v3 pos=v3{p.a.w,p.b.w,p.c.w}+v3{dot(from4(p.a),g.local),dot(from4(p.b),g.local),dot(from4(p.c),g.local)};
        if(pos.z<8.f)continue;
        v3 axis=unit(v3{-.64f*p.a.x,-.64f*p.b.x-.27f,.92f});
        float r=.786f*g.r*(.79f+.21f*std::sin(age*1.91f+g.id));
        float a=std::min({1.f,(age-.51f)*.96f,(g.life-age)*.55f,(pos.z-8.f)/33.f});
        e[16+counts.y++]=Event10{with4(pos,r),with4(axis,age),float4{.9f,.3f,.14f,a},
                                  float4{float(g.id),float(g.actor),8.f,g.life}};
    }
    trailing10(e,at,frame,stage,counts);
    return counts;
}

};
}
