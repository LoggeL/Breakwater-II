#pragma once
#include "acoustic.hpp"
namespace bay {
constexpr float period=4.f*DT;
// Dust from the affected surfaces. A grain represents a parcel of fines.
// The rigid-body tracks remain read-only. Their local velocities affect
// slow release and tangential slip without feeding back on those tracks.
struct Grain {
    V x,v,normal,attach;
    float age,amount,life;
    B from;
};
struct Contact {
    int fluid=0,wall=0;
    float strength=0;
    V normal{};
};
struct Transport {
    std::vector<Grain> grains;
    std::vector<float> used,mass,tmp,amplitude;
    std::vector<B> closed,material;
    U created[8]={},collisions=0;
    float launched[8]={},visible[8]={};
    Transport():used(NC),mass(NC),tmp(NC),amplitude(NC),closed(NC),material(NC){
        grains.reserve(135000);
    }
    static int at(V p){
        V f=(p-lo)*(1.f/H);
        if(f.x<1||f.x>=X-1||f.y<1||f.y>=Y-1||f.z<1||f.z>=Z-1)return -1;
        return cell(int(f.x),int(f.y),int(f.z));
    }
    static V body(const Surface& mesh,int i){
        return mesh.solid[i]==Jet||mesh.solid[i]==Shard?mesh.motion[i]:V{};
    }
    static V location(int i){return centre(i%X,(i/X)%Y,i/XY);}
    void scatter(const Acoustic& q,const Contact& c,int j,int tick){
        B kind=q.mesh.solid[c.wall];
        // Surface availability is finite. A second echo can dislodge
        // material only if the adhesion threshold rises above the first.
        static constexpr float supply[]={0.f,1.46f,.61f,.44f,.83f,.77f,.76f,.055f};
        if(kind==Air||c.strength<=.048f)return;
        V pos=location(c.fluid);
        if(pos.z+13.74f<-.25f)return;
        float hit=smooth(.045f,.603f,c.strength);
        float release=hit-used[j];
        if(release<.058f)return;
        used[j]=hit;
        float finish=coherent(pos*.57f,1871u)*.67f+.33f*coherent(pos*1.65f,18157u);
        float total=supply[kind]*release*(1.f-.35f*q.wake[c.fluid])*(.1f+1.91f*smooth(.163f,.83f,finish));
        const int count=2+int(5.f*release);
        V advect=body(q.mesh,c.wall);
        V n=c.normal;
        V velocity=q.velocity(c.fluid);
        V tang=velocity-n*dot(n,velocity);
        V along=tang/std::sqrt(dot(tang,tang)+.000064f);
        V air=unit(velocity);
        V gust=unit({coherent(pos*.398f,24u)-.5f,coherent(pos*.41f,242u)-.5f,
                     coherent(pos*.375f,854u)-.5f});
        U id=mix32(U(j)+tick*214031u);
        for(int p=0;p<count;p++){
            auto random=[&](){return rand01(++id);};
            V jitter={random()-.5f,random()-.5f,random()-.5f};
            V drift=(along*.85f+air*.15f+gust*.234f+jitter*.46f);
            drift=drift-n*dot(n,drift);
            float push=5.1f+14.2f*sat(c.strength)+6.5f*random();
            float normalSpeed=(2.6f+6.6f*hit+2.6f*random())*(kind==Deck?.82f:1.f);
            V startV=drift*push+n*normalSpeed+advect*(kind==Jet?.36f:.55f);
            float wait=.0055f+(kind==Deck?.018f:.012f)*random()+.005f*(1.f-hit);
            // During the delay the fine layer remains attached to its
            // moving section. The gate opens only after the load peak.
            grains.push_back({pos+jitter*.158f,clip(startV,43.f),n,advect,-wait,total/count,.164f+.125f*random(),kind});
        }
        created[kind]+=count;launched[kind]+=total;
    }
    void sample(const Acoustic& q,float age,int tick,bool seed){
        // Eight fine cells per atlas sample. Use the strongest actual
        // compression on an exposed fluid-solid face in each block.
        const B* m=q.mesh.solid.data();
        float gain=min(48.f,5.25f+94.f*age);
        for(int z=0;z<L;z++)for(int y=0;y<D;y++)for(int x=0;x<W;x++){
            int i0=cell(OX+2*x,OY+2*y,OZ+2*z),j=out(x,y,z);
            int count=0;B mat=0;
            float pressure=0.f;
            Contact c;
            for(int offset:{0,1,X,X+1,XY,XY+1,XY+X,XY+X+1}){
                int i=i0+offset;
                if(m[i]){mat=max(mat,m[i]);continue;}
                float p=q.p[i];
                count++;pressure+=p;
                if(!seed||p*gain<=.032f)continue;
                if(!(m[i-1]|m[i+1]|m[i-X]|m[i+X]|m[i-XY]|m[i+XY]))continue;
                float stress=p*gain;
                if(stress<c.strength*.64f)continue;
                const V vel=q.velocity(i);
                for(int d:{-1,1,-X,X,-XY,XY})if(m[i+d]){
                    V n=d==-1?V{1,0,0}:d==1?V{-1,0,0}:d==-X?V{0,1,0}:d==X?V{0,-1,0}:d==-XY?V{0,0,1}:V{0,0,-1};
                    float slip=std::sqrt(max(0.f,dot(vel,vel)-sq(dot(vel,n))));
                    float impulse=stress+.24f*min(stress*1.95f,slip*gain);
                    if(impulse>c.strength)c={i,i+d,impulse,n};
                }
            }
            float scaled=gain*pressure/float(max(4,count));
            amplitude[j]=scaled/std::sqrt(1.f+scaled*scaled);
            closed[j]=B(8-count);
            material[j]=mat;
            if(c.strength>.048f)scatter(q,c,j,tick);
        }
    }
    bool carry(const Acoustic& q,Grain& g){
        const auto& mesh=q.mesh;
        V p=g.x;
        if(g.age<0.f){
            float hold=min(period,-g.age);
            p=p+g.attach*hold;
            g.age+=period;
            if(g.age<=0.f){g.x=p;return true;}
        }else g.age+=period;
        if(g.age>=g.life)return false;
        int i=at(p);
        if(i<0)return false;
        // A newly moving plate may have covered the old site. Eject
        // towards its last exposed face or leave it occluded.
        for(int step=0;mesh.solid[i]&&step<4;step++){
            p=p+g.normal*.189f;i=at(p);if(i<0)return false;
        }
        if(mesh.solid[i])return false;
        float dt=min(g.age,period);
        V gas=clip(q.velocity(i)*112.f,26.f)+V{0.f,32.f,2.f}*q.wake[i];
        g.v=g.v+(gas-g.v)*(5.44f*dt)+V{0,0,-9.81f}*dt;
        for(int n=0;n<2;n++){
            V step=g.v*(.5f*dt);
            V target=p+step;
            int k=at(target);
            if(k<0)return false;
            if(!mesh.solid[k]){p=target;continue;}
            // Resolve contact against the nearest face one component at
            // a time. Tangential motion survives, normal momentum decays.
            collisions++;
            V wall=body(mesh,k);
            for(int axis=0;axis<3;axis++){
                V next=p;next[axis]+=step[axis];int j=at(next);
                if(j<0)return false;
                if(!mesh.solid[j]){p=next;continue;}
                g.v[axis]=wall[axis]-.19f*(g.v[axis]-wall[axis]);
            }
            g.v=clip(g.v*.79f+wall*.18f,46.f);
        }
        g.x=p;
        return true;
    }
    void deposit(const Grain& g){
        if(g.age<=0.f)return;
        V m=(g.x-outlo)*2.f-V{.5f,.5f,.5f};
        if(m.x<0||m.y<0||m.z<0||m.x>=W-1||m.y>=D-1||m.z>=L-1)return;
        const int x=int(m.x),y=int(m.y),z=int(m.z);
        V b=m-V{float(x),float(y),float(z)};
        float q=g.amount*smooth(0.f,.014f,g.age)*sq(1.f-g.age/g.life);
        visible[g.from]+=q;
        for(int dz=0;dz<2;dz++)for(int dy=0;dy<2;dy++)for(int dx=0;dx<2;dx++){
            int j=out(x+dx,y+dy,z+dz);
            if(closed[j]==8)continue;
            mass[j]+=q*(dx?b.x:1.f-b.x)*(dy?b.y:1.f-b.y)*(dz?b.z:1.f-b.z);
        }
    }
    void move(const Acoustic& q){
        std::fill(mass.begin(),mass.end(),0.f);
        std::fill(visible,visible+8,0.f);
        int n=0;
        for(auto& g:grains)if(carry(q,g)){deposit(g);grains[n++]=g;}
        grains.resize(n);
        // Slight finite-radius spread. Full solid cells never transmit it.
        for(int stride:{1,W,WD}){
            std::fill(tmp.begin(),tmp.end(),0.f);
            for(int z=1;z<L-1;z++)for(int y=1;y<D-1;y++)for(int x=1;x<W-1;x++){
                int j=out(x,y,z);
                tmp[j]=closed[j]==8?0.f:.686f*mass[j]+.157f*(mass[j-stride]+mass[j+stride]);
            }
            tmp.swap(mass);
        }
    }
    static float filter(const std::vector<float>& field,V p){
        int x=int(p.x),y=int(p.y),z=int(p.z);
        V b=p-V{float(x),float(y),float(z)};
        int j=out(x,y,z);
        float value=0.f;
        for(int k=0;k<2;k++)for(int l=0;l<2;l++){
            int i=j+l*W+k*WD;
            value+=(field[i]+b.x*(field[i+1]-field[i]))*(l?b.y:1.f-b.y)*(k?b.z:1.f-b.z);
        }
        return value;
    }
    void encode(const float* local,B* rg)const{
        for(int z=0;z<L;z++)for(int y=0;y<D;y++)for(int x=0;x<W;x++){
            int i=2*out(x,y,z);
            // Convert the stable body-space grid back to the world-oriented
            // lip frame used by front10 for this exact event age.
            V p=point(x,y,z);
            V g;
            for(int k=0;k<3;k++){
                const float* t=local+4*k;
                g[k]=std::clamp((t[0]*p.x+t[1]*p.y+t[2]*p.z+t[3]-outlo[k])*2.f-.5f,0.f,
                            float(k==0?W:k==1?D:L)-1.001f);
            }
            float edge=smooth(0.f,3.8f,float(min(x,W-1-x)))*smooth(0.f,4.2f,float(min(y,D-1-y)))*
                       smooth(0.f,1.75f,float(min(z,L-1-z)));
            float q=filter(amplitude,g);
            float d=1.f-std::exp(-2.44f*filter(mass,g));
            rg[i]=B(128+std::lround(127.f*edge*q));rg[i+1]=B(std::lround(255.f*edge*d));
        }
    }
};
}
