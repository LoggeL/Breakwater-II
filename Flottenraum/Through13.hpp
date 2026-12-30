#pragma once
#include <cmath>

// Host-side exposure of the tracked prop. Used by the Metal and CUDA hosts.
// The editable samples are compacted by eventList immediately after this.
// No keyframe, simulation state, contact time, energy or decal gets edited.
namespace through13 {
template<class Event, class Pose>
inline void expose(float when,int frame,Event* events,const Event* rounds,
                   const Pose* keys,int n,bool cyclesRD=false) {
    if (frame<(cyclesRD?608:672) || frame>681 || n<=16) return;
    Event& e=events[0];
    if (e.info.x!=13.f || e.info.y!=5.f || e.info.z!=16.f || e.rgbGain.w<=0.f) return;
    const auto& hit=rounds[672*16];
    const auto& start=rounds[609*16];
    const auto& next=rounds[673*16];
    if (hit.info.x!=13.f || start.info.x!=13.f || next.info.x!=13.f) return;

    // A round retains its pre-impact attitude even as the embedded tip travels
    // with the hull. The instantaneous world-space velocity would yaw 25 deg.
    double dx=double(hit.b.x)-start.a.x;
    double dy=double(hit.b.y)-start.a.y;
    double dz=double(hit.b.z)-start.a.z;
    double inv=1./std::sqrt(dx*dx+dy*dy+dz*dz);
    dx*=inv; dy*=inv; dz*=inv;
    double x=e.b.x, y=e.b.y, z=e.b.z;
    double u=double(when)-672.;
    if (frame==672 && u<0.) {
        // Negative shutter samples at the edit belong to the incoming shot,
        // not to the previous shot's full-speed trajectory.
        x=hit.b.x+u*(next.b.x-hit.b.x);
        y=hit.b.y+u*(next.b.y-hit.b.y);
        z=hit.b.z+u*(next.b.z-hit.b.z);
    }
    const double vx=x-e.a.x,vy=y-e.a.y,vz=z-e.a.z;
    double chord=std::sqrt(vx*vx+vy*vy+vz*vz);
    if (chord<.1) chord=.1;
    if (cyclesRD) {
        // A separate reference-camera option only. Match the rig in
        // ballistics.follow, through.airborne and the RD casing in props.py.
        if (when<608.4f || when>=680.866f) { e.rgbGain.w=0.f; return; }
        double t=(double(when)-626.)/34.;
        t=t<0.?0.:t>1.?1.:t;
        double scale=1.+.129*(1.-t*t*(3.-2.*t));
        if (frame<672) {
            double q=2.69*scale-2.806;
            x+=q*dx; y+=q*dy; z+=q*dz;
        } else {
            // The Cycles split camera uses 5 source frames in 13 exposures.
            // Blender interpolates the keys linearly at half-frame spacing.
            const double src=u*5./13.;
            const double d0=std::floor(2.*src)*.5;
            const double d1=d0+.5>3.41?3.41:d0+.5;
            auto penetration=[](double t){
                const double depth=(t<0.) ? 7.13*t : t*(6.41-.2994*t);
                return depth>18.218261473?18.218261473:depth;
            };
            const double travel=penetration(d0)+(penetration(d1)-penetration(d0))*(src-d0)/(d1-d0);
            const double longitudinal=travel-2.806;
            const auto& hull=keys[672*n+16];
            auto place=[&](const auto& m) {
                return double(m.w)+m.x*(10.4+src*(68./24.)+.3746065934*longitudinal)
                    +m.y*(-14.29+.9271838546*longitudinal)-m.z*(.053*src);
            };
            // 112 deg ship yaw + 68 deg local course; 0.071 deg local pitch.
            dx=-.9999992322; dy=0.; dz=-.0012391835;
            x=place(hull.a)+2.69*dx;
            y=place(hull.b)+2.69*dy;
            z=place(hull.c)+2.69*dz;
            chord=2.806;
        }
        e.a.w=float(.579*scale);
        e.b.w=float(5.416*scale);
        e.info.w=-13.f; // Only the optional analytic RD profile reads this.
    }
    e.b.x=float(x); e.b.y=float(y); e.b.z=float(z);
    e.a.x=float(x-chord*dx); e.a.y=float(y-chord*dy); e.a.z=float(z-chord*dz);
}
} // namespace through13
