#include <cmath>
#include <cstdio>
#include <algorithm>
#include <vector>
#include <random>
#include <stdexcept>
#define __forceinline__ inline
#define __device__
#define __constant__ const
struct float4{float x,y,z,w;};
namespace bw {
struct Event10{float4 a,b,rgbGain,info;};
struct v3{
    float x,y,z;
    v3(float a=0.f):x(a),y(a),z(a){}
    v3(float a,float b,float c):x(a),y(b),z(c){}
    v3 operator+(const v3& b)const{return v3(x+b.x,y+b.y,z+b.z);}
    v3 operator-(const v3& b)const{return v3(x-b.x,y-b.y,z-b.z);}
    v3 operator*(const v3& b)const{return v3(x*b.x,y*b.y,z*b.z);}
    v3 operator*(float s)const{return v3(x*s,y*s,z*s);}
    v3& operator+=(v3 b){x+=b.x;y+=b.y;z+=b.z;return *this;}
};
v3 operator*(float s,v3 a){return a*s;}
v3 mix(v3 a,v3 b,float t){return a+(b-a)*t;}
float dot(v3 a,v3 b){return a.x*b.x+a.y*b.y+a.z*b.z;}
v3 cross(v3 a,v3 b){return v3(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x);}
v3 unit(v3 a){return a*(1.f/sqrtf(std::max(dot(a,a),1.e-20f)));}
float sat(float v){return std::clamp(v,0.f,1.f);}
float smooth(float a,float b,float x){float q=sat((x-a)/(b-a));return q*q*(3.f-2.f*q);}
v3 from4(float4 a){return v3(a.x,a.y,a.z);}
}
#include "../optical/Emitter10.h"
#include "../optical/Rect10.h"
using namespace bw;
using namespace bw::brass10;
int main(){
    std::mt19937 engine(429843);
    std::uniform_real_distribution<float> rand(0.f,1.f);
    auto rand3=[&](){return unit(P(rand(engine),rand(engine),rand(engine))-P(.5f));};
    constexpr int n=134;
    for(int i=0;i<1800;i++){
        P x=rand3();
        P y=unit(cross(x,rand3())),z=cross(x,y);
        float a=.27f+rand(engine),b=.31f+rand(engine);
        P co=z*(.271f+rand(engine)*3.1f)+rand3()*.21f;
        P aa=x*a,bb=y*b;
        if(co.z<-1.22f)continue;
        float actual=project10(co,aa,bb);
        double total=0,spec=0;
        float r=.21f+.72f*rand(engine),nv=.086f+.914f*rand(engine);
        const double a2=std::pow(r,4.);
        auto tab=fit10(nv,r);
        double result=project10(rayMap(co,tab),rayMap(aa,tab),rayMap(bb,tab))*tab.energy;
        P v(std::sqrt(1.f-nv*nv),0,nv);
        for(int p=0;p<n;p++)for(int q=0;q<n;q++){
            P t=co+aa*(2.f*(p+.5f)/n-1.f)+bb*(2.f*(q+.5f)/n-1.f);
            if(t.z<=0.f)continue;
            double rr=dot(t,t);
            double dw=dot(t,z)*4.*a*b/(rr*std::sqrt(rr)*n*n);
            P l=unit(t);
            total+=dw*l.z/M_PI;
            P h=unit(v+l);
            double d=a2/(M_PI*std::pow(1.+(a2-1.)*h.z*h.z,2));
            double g=.5/(l.z*std::sqrt(a2+(1.-a2)*nv*nv)+nv*std::sqrt(a2+(1.-a2)*l.z*l.z));
            spec+=d*g*dw*l.z;
        }
        if(!std::isfinite(result)||!std::isfinite(actual))throw std::runtime_error("nonfinite");
        printf("%.8g %.8g %.8g %.8g %.8g %.8g\n",total,actual,spec,result,nv,r);
    }
}
