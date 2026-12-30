#pragma once
#include <cmath>

// Optional host-side subframe knot. Call between interpolating the flash
// and compacting events. Both original integer poses remain unchanged.
namespace clear10 {
template<class Pose, class Event>
inline void launch15(float frame, Pose* pose, Event* events,
                     const Pose* keys, int count, const Event* rounds) {
    if (frame<=849.f || frame>=850.f || count<=42) return;
    Event &shot=events[1], &flash=events[49];
    if (shot.info.x!=15.f || flash.info.x!=15.f) return;
    constexpr float release=849.859f;
    const Event& first=rounds[850*16+1];
    const Event& next=rounds[851*16+1];
    const Pose& before=keys[849*count+42];
    const Pose& after=keys[850*count+42];
    // Recover bore X from the long chord to the second rendered tip.
    // Preserve the deck's roll and re-orthogonalise against that chord.
    struct V {double x,y,z;};
    auto unit=[](V p){
        double d=std::sqrt(p.x*p.x+p.y*p.y+p.z*p.z);
        return V{p.x/d,p.y/d,p.z/d};
    };
    auto cross=[](V a,V b){
        return V{a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};
    };
    const V x=unit({next.b.x-first.a.x,next.b.y-first.a.y,next.b.z-first.a.z});
    const V y=unit(cross({after.a.z,after.b.z,after.c.z},x));
    const V z=cross(x,y);
    bool firing=frame>=release;
    double u=firing ? (frame-release)/(850.f-release) : (frame-849.f)/(release-849.f);
    auto through=[&](double v0,double value,double v1) {
        return float(firing ? value+u*(v1-value) : v0+u*(value-v0));
    };
    auto component=[&](auto& m,auto a,auto b,double X,double Y,double Z,
                       float origin,float end) {
        constexpr double reach=68.382*.968, offset=10.2*.968;
        m.x=through(a.x,X,b.x);
        m.y=through(a.y,Y,b.y);
        m.z=through(a.z,Z,b.z);
        m.w=through(a.w,origin-X*reach-Y*offset,b.w);
        return V{firing ? origin+u*(end-origin) : origin,m.w+reach*m.x+offset*m.y,m.x};
    };
    V a=component(pose[42].a,before.a,after.a,x.x,y.x,z.x,first.a.x,first.b.x);
    V b=component(pose[42].b,before.b,after.b,x.y,y.y,z.y,first.a.y,first.b.y);
    V c=component(pose[42].c,before.c,after.c,x.z,y.z,z.z,first.a.z,first.b.z);
    shot.b.x=float(a.x); shot.b.y=float(b.x); shot.b.z=float(c.x);
    flash.a.x=float(a.y); flash.a.y=float(b.y); flash.a.z=float(c.y);
    flash.b.x=float(a.z); flash.b.y=float(b.z); flash.b.z=float(c.z);
    if (!firing) {
        shot.rgbGain.w=0.f;
        flash.rgbGain.w=0.f;
    }
}
}
