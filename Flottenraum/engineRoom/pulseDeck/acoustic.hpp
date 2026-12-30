#pragma once
#include "geometry.hpp"
namespace bay {
// A linear acoustic perturbation on a staggered lattice. Each velocity is
// the impedance-scaled value on the cell's positive face at the half step.
// Anisotropy follows the existing time scale and the hangar travel metric.
constexpr V lambda{88.12f*DT/H,88.12f*DT/(.863f*H),88.12f*DT/(.822f*H)};
constexpr float viscous=.009f;
static_assert(1.194f*(sq(lambda.x)+sq(lambda.y)+sq(lambda.z))+6.f*viscous<1.f,"unstable acoustic CFL");
struct Acoustic {
    std::vector<float> p,u,v,w,loss,bulk,visc,ambient,wake;
    Surface mesh;
    bool activeWake=false;
    Acoustic():p(N),u(N),v(N),w(N),loss(N),bulk(N),visc(N),ambient(N),wake(N){
        // Artificial boundaries lie outside the accepted image. Pressure
        // and face velocity both decay smoothly in the absorbing skirt.
        V axis=unit({-.942f,.056f,-.276f});
        parallel(0,Z,[&](int a,int b){
        for(int z=a;z<b;z++)for(int y=0;y<Y;y++)for(int x=0;x<X;x++){
            float d=min(min(x,X-1-x),min(y,Y-1-y))/12.f;
            d=min(d,min(z/5.f,(Z-1-z)/11.f));
            float sponge=sq(1.f-sat(d));
            loss[cell(x,y,z)]=std::exp(-DT*(1.38f+326.f*sponge));
            // Fixed thermal variation along the hot opening. Dynamic
            // nozzle temperatures are added below. K scales as c².
            V r=centre(x,y,z);
            float run=dot(axis,r);
            V orth=r-axis*run;
            float duct=std::exp(-dot(orth,orth)/sq(3.f+max(0.f,run)*.43f))*smooth(-2.f,3.f,run);
            float mix=.72f*coherent(r*.174f,41224u)+.28f*coherent(r*.409f,6692u);
            bulk[cell(x,y,z)]=ambient[cell(x,y,z)]=.963f+.118f*duct+.107f*(mix-.5f);
        }});
    }
    // The exported nozzles provide position, axis, radius, length and
    // gain. Residual heat decays after each motor loses thrust. This is
    // a prescribed background medium, separate from the acoustic impulse.
    void engines(const float* jets,float dt){
        activeWake=true;
        const float cool=std::exp(-dt/.069f);
        parallel(5,52,[&](int a,int b){
            for(int z=a;z<b;z++)for(int y=91;y<Y-1;y++)for(int x=49;x<132;x++){
                int i=cell(x,y,z);
                V r=centre(x,y,z);
                float load=wake[i]*cool;
                for(int j=0;j<2;j++){
                    const float* p=jets+9*j;
                    V axis={p[4],p[5],p[6]};
                    V d=r-V{p[0],p[1],p[2]};
                    float t=dot(axis,d);
                    if(p[8]<.001f||t<-.5f||t>1.8f*p[7])continue;
                    float radius=1.47f*p[3]+.106f*max(0.f,t);
                    float g=dot(d,d)-t*t;
                    if(g>8.f*radius*radius)continue;
                    float axial=smooth(-.5f,.5f,t)*(1.f-smooth(.36f*p[7],1.8f*p[7],t));
                    load=max(load,p[8]*axial*std::exp(-max(0.f,g)/sq(radius)));
                }
                wake[i]=mesh.solid[i]?0.f:load;
                bulk[i]=min(1.194f,ambient[i]+.173f*wake[i]);
            }
        });
    }
    void carryWake(){
        // Upwind split along +Y. The measured nozzle axes are almost
        // parallel to the launch lane. Walk backwards to read the old
        // sample; do not advect any component through a solid face.
        const B* m=mesh.solid.data();
        parallel(5,52,[&](int a,int b){
            for(int z=a;z<b;z++)for(int y=Y-2;y>=91;y--)for(int x=49;x<132;x++){
                int i=cell(x,y,z);
                if(wake[i]<.003f||m[i]||m[i-X])continue;
                float adv=.176f*min(wake[i],1.f);
                p[i]+=adv*(p[i-X]-p[i]);
                if(!m[i+1]&&!m[i+1-X])u[i]+=adv*(u[i-X]-u[i]);
                if(!m[i+X])v[i]+=adv*(v[i-X]-v[i]);
                if(!m[i+XY]&&!m[i+XY-X])w[i]+=adv*(w[i-X]-w[i]);
            }
        });
    }
    void uncover(){
        const B* now=mesh.solid.data();const B* old=mesh.old.data();
        // Newly exposed cells borrow pressure only from cells that stayed
        // fluid. A disappearing solid never injects a new energy source.
        parallel(1,Z-1,[&](int a,int b){
            for(int i=a*XY;i<b*XY;++i){
                if(now[i]==old[i])continue;
                if(now[i])p[i]=0.f;
                else{
                    float q=0.f;int n=0;
                    for(int j:{i-1,i+1,i-X,i+X,i-XY,i+XY}){
                        if(!old[j]&&!now[j]){q+=p[j];n++;}
                    }
                    p[i]=q/float(max(n,1));
                }
            }
        });
    }
    void pulse(int k){
        // Pressure and directed velocity are initial conditions on the air
        // side of the torn bulkhead. Separate source patches clear the
        // broken lip at slightly different times. No shell is prescribed.
        if(k!=0&&k!=5&&k!=12)return;
        V o=k==0?V{.18f,.08f,-.21f}:k==5?V{-.29f,-1.34f,-.92f}:V{.91f,1.08f,-.13f};
        V forward=unit(k==0?V{-.942f,.056f,-.276f}:k==5?V{-.71f,-.397f,-.58f}:V{-.81f,.46f,-.34f});
        V across=unit(cross({0,0,1},forward)),up=cross(forward,across);
        V width=k==0?V{.69f,1.11f,.88f}:k==5?V{.48f,.64f,.59f}:V{.53f,.78f,.51f};
        float amplitude=k==0?1.f:k==5?.61f:.43f;
        auto envelope=[&](V r){
            float d=sq(dot(r,forward)/width.x)+sq(dot(r,across)/width.y)+sq(dot(r,up)/width.z);
            return amplitude*std::exp(-.5f*d);
        };
        for(int z=38;z<86;++z)for(int y=122;y<174;++y)for(int x=138;x<X-1;++x){
            int i=cell(x,y,z);
            if(mesh.solid[i])continue;
            V r=centre(x,y,z)-o;
            float b=envelope(r);
            if(b<1.e-6f)continue;
            p[i]+=b;
            const auto initial=[&](V axis,float l){
                return .96f*dot(forward,axis)*envelope(r+axis*(.5f*H))+.5f*l*(envelope(r+axis*H)-b);
            };
            u[i]+=initial({1,0,0},lambda.x);
            v[i]+=initial({0,1,0},lambda.y);
            w[i]+=initial({0,0,1},lambda.z);
        }
    }
    V velocity(int i)const{
        return V{u[i]+u[i-1],v[i]+v[i-X],w[i]+w[i-XY]}*.5f;
    }
    void step(int k){
        pulse(k);
        const B* m=mesh.solid.data();
        const float* attenuation=loss.data();
        // Admittance Y sets the reflected pressure coefficient
        // (1-Y)/(1+Y) at normal incidence. The open face between a
        // fluid and a solid cell accepts outgoing velocity, never flux
        // through a metal plate. Separate materials have different loss.
        static constexpr float impedance[8]={0.f,.107f,.19f,.221f,.248f,.117f,.15f,.405f};
        parallel(1,Z-1,[&](int a,int b){
            for(int z=a;z<b;++z)for(int y=1;y<Y-1;++y){
                int first=cell(1,y,z),end=first+X-2;
                for(int i=first;i<end;++i){
                    const float here=p[i],f=attenuation[i]; const int s=m[i];
                    const float dx=here-p[i+1],dy=here-p[i+X],dz=here-p[i+XY];
                    const int mx=s|m[i+1],my=s|m[i+X],mz=s|m[i+XY];
                    // Weak viscosity suppresses sub-voxel ringing from thin
                    // moving facets. Do not mix across a material interface.
                    const float gx=(m[i-1]?0.f:p[i-1]-here)-(mx?0.f:dx);
                    const float gy=(m[i-X]?0.f:p[i-X]-here)-(my?0.f:dy);
                    const float gz=(m[i-XY]?0.f:p[i-XY]-here)-(mz?0.f:dz);
                    visc[i]=viscous*(gx+gy+gz);
                    u[i]=mx ? impedance[mx]*dx : (u[i]+lambda.x*dx)*f;
                    v[i]=my ? impedance[my]*dy : (v[i]+lambda.y*dy)*f;
                    w[i]=mz ? impedance[mz]*dz : (w[i]+lambda.z*dz)*f;
                }
            }
        });
        parallel(1,Z-1,[&](int a,int b){
            for(int z=a;z<b;++z)for(int y=1;y<Y-1;++y){
                int first=cell(1,y,z),end=first+X-2;
                for(int i=first;i<end;++i){
                    const float q=lambda.x*(u[i]-u[i-1])+lambda.y*(v[i]-v[i-X])+lambda.z*(w[i]-w[i-XY]);
                    p[i]=m[i]?0.f:(p[i]-bulk[i]*q+visc[i])*attenuation[i];
                }
            }
        });
        if(activeWake)carryWake();
    }
};
}
