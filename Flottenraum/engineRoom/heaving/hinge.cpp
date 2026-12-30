// Constrained shell patches for the two small deck vents.
// Positions in local metres. Time integration 288 Hz, output 48 Hz.
// Edge stretch, diagonal shear and short and long-range bending chords.
// A narrow ring of yielding steel and radial seams carry most deformation.
#include <vector>
#include <cmath>
#include <algorithm>
#include <cstdio>
struct V {
    double x,y,z;
    V operator+(const V& b)const{return {x+b.x,y+b.y,z+b.z};}
    V operator-(const V& b)const{return {x-b.x,y-b.y,z-b.z};}
    V operator*(double s)const{return {x*s,y*s,z*s};}
    double dot()const{return x*x+y*y+z*z;}
    double norm()const{return std::sqrt(dot());}
};
struct Span {
    int a,b,type,open=0;
    double rest,original,alpha,lambda;
};
static double gate(double lo,double hi,double x){
    x=std::min(1.,std::max(0.,(x-lo)/(hi-lo)));
    return x*x*(3.-2.*x);
}
extern "C" int unfold(int n,const V* pos,const double* free,const V* kick,const double* onset,int nl,const int* edge,int nk,V* out,double* stats){
    constexpr double dt=1./288;
    int torn=0;
    std::vector<V> x(pos,pos+n),v(n),prev(n);
    std::vector<Span> spans;
    for(int k=0;k<nl;k++){
        int i=edge[3*k],j=edge[3*k+1],t=edge[3*k+2];
        double d=(x[i]-x[j]).norm();
        if((d<1.e-6&&t!=4)||d>34.)return -1;
        double soft=t==0?.0015:t==1?.0045:t==2?.034:t==3?.126:.00015;
        spans.push_back({i,j,t,0,d,d,soft,0.});
    }
    int yield=0;
    double maxDev=0.,maxDrift=0.;
    std::copy(x.begin(),x.end(),out);
    for(int step=1;step<=(nk-1)*6;step++){
        double t=step*dt;
        for(int i=0;i<n;i++){
            prev[i]=x[i];if(free[i]<1.e-7)continue;
            double initial=gate(0.,.077,t-onset[i])-gate(0.,.077,t-dt-onset[i]);
            double boost=gate(.036,.16,t-onset[i])-gate(.036,.16,t-dt-onset[i]);
            double drag=2.2+20.*gate(.126,.285,t);
            v[i]=v[i]*std::exp(-drag*dt)+kick[i]*(initial+.24*boost);
            v[i].z-=9.81*dt;
            V d=x[i]-pos[i];
            if(free[i]<.995)v[i]=v[i]-d*((1.-free[i])*1350.*dt);
            x[i]=x[i]+v[i]*dt;
        }
        for(auto& c:spans){
            c.lambda=0.;
            if(c.type==4&&!c.open){
                double z=std::min(free[c.a],free[c.b]);
                double release=.008+.041*(1.-z)+std::min(onset[c.a],onset[c.b]);
                if(z>.39 && t>release){c.open=1;torn++;}
            }
        }
        for(int it=0;it<10;it++){
            for(int j=0;j<nl;j++){
                auto& c=spans[(it+step)%2==0?j:nl-1-j]; if(c.open)continue;
                int a=c.a,b=c.b;
                double sum=free[a]+free[b];if(sum<=0.)continue;
                V d=x[a]-x[b]; double r=d.norm();
                if(r<1.e-9)continue;
                double dl=(-(r-c.rest)-c.alpha*c.lambda)/(sum+c.alpha);
                x[a]=x[a]+d*(dl*free[a]/r);
                x[b]=x[b]-d*(dl*free[b]/r);
                c.lambda+=dl;
            }
        }
        for(auto& c:spans){
            if(c.open||c.type==4)continue;
            double d=(x[c.a]-x[c.b]).norm(),q=d-c.rest;
            const double tolerance=c.rest*(c.type>=2?.0055:.046);
            if(std::abs(q)>tolerance&&t<.39){
                const double lim=c.type>=2?.31:.079;
                double target=c.rest+(q-std::copysign(tolerance,q))*(c.type>=2?.47:.031);
                c.rest=std::clamp(target,(1.-lim)*c.original,(1.+lim)*c.original);
                yield++;
            }
            if(step==(nk-1)*6&&c.type==0)maxDev=std::max(maxDev,std::abs(d/c.original-1.));
        }
        for(int i=0;i<n;i++){
            if(!std::isfinite(x[i].dot()))return -2;
            if(free[i]<1.e-7)maxDrift=std::max(maxDrift,(x[i]-pos[i]).norm());
            v[i]=(x[i]-prev[i])*(1./dt);
            if(step%6==0)out[step/6*n+i]=x[i];
        }
    }
    stats[0]=torn;stats[1]=maxDev;stats[2]=yield;stats[3]=maxDrift;
    return 0;
}

