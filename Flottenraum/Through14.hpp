#pragma once

// Optional Cycles comparison prop, not part of the continuous 3D trajectory.
// Position is AV-local, not world-space. The ordinary BW2 launch at f849.399,
// simulation keys, contact events and every other slot remain untouched.
namespace through14 {
constexpr double start=886., entry=896.6303570126127, exitTime=900.1476681523797;
constexpr double length=16.12, speed=34.8, carry=9.8;
constexpr double end=exitTime+carry, hide=end+length/speed+.227;
struct Point { double x,y,z; };
inline Point nose(double t) {
    // runout.transport + rounds.solo, including the final held position.
    // These are the evaluated single-precision Blender keys in the AV frame.
    constexpr Point a{842.9190673828125,-181.9647674560547,104.36328125};
    constexpr Point b{414.290802001953125,57.63843536376953125,68.787139892578125};
    const double v=((t>end?end:t)-start)/(exitTime-start);
    return {a.x+(b.x-a.x)*v,a.y+(b.y-a.y)*v,a.z+(b.z-a.z)*v};
}
template<class Event, class Pose>
inline void expose(double centre,int frame,Event* events,const Event* rounds,
                   const Pose* live,int n,bool cyclesRD=false) {
    if(!cyclesRD || frame<886 || frame>959 || centre<start-.238 || centre>=hide ||
       !events || !rounds || !live || n<=5) return;
    // The slot belongs to 14 through f903. It fades into zeros between f903
    // and f904. Reclaim it only for the short visible coast of the same prop.
    auto ours=[](const auto& e){
        return e.info.x==14.f && e.info.y==2.f && e.info.z==5.f;
    };
    if(!ours(rounds[886*16]))return;
    Event& e=events[0];
    if(!ours(e)){
        if(frame<903 || e.rgbGain.w!=0.f) return;
        if(e.info.x!=0.f || e.info.y!=0.f || e.info.z!=0.f){
            // Only a fractional interpolation of this record into its gap.
            if(frame>904 || !ours(rounds[903*16]) || rounds[904*16].info.x!=0.f ||
               e.info.y<0.f || e.info.y>2.f) return;
            const float m=e.info.x-7.f*e.info.y,z=e.info.z-2.5f*e.info.y;
            if(m<-.00001f || m>.00001f || z<-.00001f || z>.00001f)return;
        }
    }
    const auto& av=live[5];
    const Point p=nose(centre);
    constexpr Point axis{-.8705960604515224,.4866631977924011,-.07225947301747636};
    auto place=[&](const auto& row,double distance){
        return float(row.w+row.x*(p.x-distance*axis.x)+row.y*(p.y-distance*axis.y)+
                     row.z*(p.z-distance*axis.z));
    };
    e.b.x=place(av.a,0.);e.b.y=place(av.b,0.);e.b.z=place(av.c,0.);e.b.w=float(length);
    e.a.x=place(av.a,length);e.a.y=place(av.b,length);e.a.z=place(av.c,length);
    e.a.w=float(.132*1.15*length);
    e.rgbGain.x=1.f;e.rgbGain.y=.276f;e.rgbGain.z=.033f;e.rgbGain.w=1.f;
    e.info.x=14.f;e.info.y=2.f;e.info.z=5.f;e.info.w=-14.f;
}
} // namespace through14

