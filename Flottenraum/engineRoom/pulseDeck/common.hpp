#pragma once
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <limits>
#include <thread>
#include <vector>
namespace bay {
using U=uint32_t;
using B=uint8_t;
using std::min;using std::max;
constexpr float H=.25f,DT=.00125f;
constexpr int X=184,Y=296,Z=104,XY=X*Y,N=XY*Z;
constexpr int W=80,D=136,L=44,WD=W*D,NC=WD*L;
constexpr int OX=12,OY=12,OZ=5; // atlas minimum (-37,-34,-14.75)
enum Mat : B { Air,Deck,Wall,Truss,Rig,Jet,Shard,Crew };
constexpr float sq(float x){return x*x;}
constexpr float sat(float x){return max(0.f,min(1.f,x));}
inline float smooth(float a,float b,float x){
    x=sat((x-a)/(b-a));return x*x*(3.f-2.f*x);
}
struct V {
    float x,y,z;
    float& operator[](int i){return i==0?x:i==1?y:z;}
    float operator[](int i)const{return i==0?x:i==1?y:z;}
};
inline V operator+(V a,V b){return {a.x+b.x,a.y+b.y,a.z+b.z};}
inline V operator-(V a,V b){return {a.x-b.x,a.y-b.y,a.z-b.z};}
inline V operator*(V a,float b){return {a.x*b,a.y*b,a.z*b};}
inline V operator*(V a,V b){return {a.x*b.x,a.y*b.y,a.z*b.z};}
inline V operator/(V a,float b){return a*(1.f/b);}
inline float dot(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;}
inline V cross(V a,V b){return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}
inline float len(V a){return std::sqrt(dot(a,a));}
inline V unit(V a){return a/std::sqrt(dot(a,a)+1.e-13f);}
inline V vmin(V a,V b){return {min(a.x,b.x),min(a.y,b.y),min(a.z,b.z)};}
inline V vmax(V a,V b){return {max(a.x,b.x),max(a.y,b.y),max(a.z,b.z)};}
inline V abs3(V a){return {std::abs(a.x),std::abs(a.y),std::abs(a.z)};}
constexpr V lo{-40.f,-37.f,-16.f}, outlo{-37.f,-34.f,-14.75f};
inline int cell(int x,int y,int z){return x+X*y+XY*z;}
inline int out(int x,int y,int z){return x+W*y+WD*z;}
inline V centre(int x,int y,int z){return lo+V{x+.5f,y+.5f,z+.5f}*H;}
inline V point(int x,int y,int z){return outlo+V{x+.5f,y+.5f,z+.5f}*.5f;}
inline U mix32(U x){x^=x>>16;x*=0x7feb352du;x^=x>>15;x*=0x846ca68bu;return x^(x>>16);}
inline float rand01(U x){return float(mix32(x)>>8)*(1.f/16777216.f);}
inline V clip(V v,float limit){return v*(limit/std::sqrt(max(sq(limit),dot(v,v))));}
inline float coherent(V p,U seed){
    int i=int(std::floor(p.x)),j=int(std::floor(p.y)),k=int(std::floor(p.z));
    float a=smooth(0.f,1.f,p.x-i),b=smooth(0.f,1.f,p.y-j),c=smooth(0.f,1.f,p.z-k);
    float value=0.f;
    for(U z=0;z<2;z++)for(U y=0;y<2;y++)for(U x=0;x<2;x++){
        U id=seed+(U(i)+x)*4157u+(U(j)+y)*982111u+(U(k)+z)*16009361u;
        value+=rand01(id)*(x?a:1.f-a)*(y?b:1.f-b)*(z?c:1.f-c);
    }
    return value;
}
template<class F> void parallel(int z0,int z1,F&& func){
    const int m=z0+(z1-z0)/3,n=z0+2*(z1-z0)/3;
    std::thread a([&]{func(z0,m);}),b([&]{func(m,n);});
    func(n,z1);a.join();b.join();
}
}
