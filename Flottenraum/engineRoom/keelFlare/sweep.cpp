// Conservative broad phase for hot fragments travelling through the two
// moving corvette skins. The fine test solves for every plane-crossing
// root of a moving point and a moving triangle over one short interval.
#include <cstdint>
#include <algorithm>
#include <cmath>
#include <vector>
#include <limits>
namespace {
struct V {
 float x,y,z;
 V operator+(V v)const{return {x+v.x,y+v.y,z+v.z};}
 V operator-(V v)const{return {x-v.x,y-v.y,z-v.z};}
 V operator*(float s)const{return {x*s,y*s,z*s};}
};
V low(V a,V b){return {std::min(a.x,b.x),std::min(a.y,b.y),std::min(a.z,b.z)};}
V high(V a,V b){return {std::max(a.x,b.x),std::max(a.y,b.y),std::max(a.z,b.z)};}
V cross(V a,V b){return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}
double dot(V a,V b){return (double)a.x*b.x+(double)a.y*b.y+(double)a.z*b.z;}
bool outside(V a,V b){return a.x>b.x||a.y>b.y||a.z>b.z;}
V mix(V a,V b,float t){return a+(b-a)*t;}
struct Seg { V p,q;float t0,t1; };
struct Face { int a,b,c; };
struct Box { V a,b; };
struct Sweep {int what;int next;};
constexpr int X=104,Y=40,Z=40;
const V begin={-104,-40,-40},end={104,40,40};
struct Area{int a,b,c,d,e,f;};
int cell(float p,int N){return std::clamp(int(p*.5f+float(N)*.5f),0,N-1);}
Area bound(Box box){
 return {cell(box.a.x-.0001f,X),cell(box.b.x+.0001f,X),cell(box.a.y-.0001f,Y),cell(box.b.y+.0001f,Y),cell(box.a.z-.0001f,Z),cell(box.b.z+.0001f,Z)};
}
int key(int x,int y,int z){return x+X*(y+Y*z);}
// Fold the point into the relative-motion polynomial. Max three crossings.
float solve(V x,V dx,V a,V da,V b,V db,V c,V dc,float upper){
 V P=x-a,Q=dx-da,U=b-a,T=db-da,VV=c-a,W=dc-da;
 V N=cross(U,VV),M=cross(T,VV)+cross(U,W),R=cross(T,W);
 double A=dot(Q,R),B=dot(Q,M)+dot(P,R),C=dot(P,M)+dot(Q,N),D=dot(P,N);
 double K[4]={0.,upper,0.,0.};int n=2;
 auto put=[&](double v){if(v>1.e-9&&v<upper)K[n++]=v;};
 if(std::abs(A)>1.e-18){
  double det=B*B-3.*A*C;
  if(det>0.){double r=std::sqrt(det);put((-B-r)/(3*A));put((-B+r)/(3*A));}
 }else if(std::abs(B)>1.e-18)put(-C/(2.*B));
 if(n>2)std::sort(K+1,K+n);
 auto value=[&](double t){return ((A*t+B)*t+C)*t+D;};
 for(int i=1;i<n;i++){
  double lo=K[i-1],hi=K[i],u=value(lo),v=value(hi);
  if(u*v>0.||std::abs(v-u)<1.e-19)continue;
  for(int j=0;j<20;j++){
   double m=.5*(lo+hi);if(value(m)*u>0.)lo=m;else hi=m;
  }
  float f=float(.5*(lo+hi));
  V p=P+Q*f,ab=U+T*f,ac=VV+W*f,nm=cross(ab,ac);
  double len=dot(nm,nm);
  if(len<1.e-14)continue;
  double s=dot(nm,cross(p,ac)),t=dot(nm,cross(ab,p)),tol=-.0002*len;
  if(s>=tol&&t>=tol&&s+t<=len-tol)return f;
 }
 return upper;
}
}
extern "C" int block(int nf,const Face* tri,const V* t0,const V* t1,
 int count,const Seg* line,float* stop,int* mark){
 std::vector<int> head(X*Y*Z,-1),seen(count,-1);std::vector<Sweep> links;
 links.reserve(count*6);
 std::vector<Box> bb(count);V whole0=end,whole1=begin;
 for(int k=0;k<count;k++){
  const auto& s=line[k];auto& r=bb[k];r={low(s.p,s.q),high(s.p,s.q)};
  if(outside(r.a,end)||outside(begin,r.b))continue;
  whole0=low(whole0,r.a);whole1=high(whole1,r.b);
  auto g=bound(r);
  for(int z=g.e;z<=g.f;z++)for(int y=g.c;y<=g.d;y++)for(int x=g.a;x<=g.b;x++){
    int i=key(x,y,z);links.push_back({k,head[i]});head[i]=int(links.size())-1;
  }
 }
 if(links.empty())return 0;
 int tested=0;
 for(int i=0;i<nf;i++){
  auto f=tri[i];V a=t0[f.a],b=t0[f.b],c=t0[f.c],d=t1[f.a],e=t1[f.b],h=t1[f.c];
  V A=low(low(low(a,b),low(c,d)),low(e,h));
  if(outside(A,whole1))continue;
  V B=high(high(high(a,b),high(c,d)),high(e,h));
  if(outside(whole0,B))continue;
  auto g=bound({A,B});
  for(int z=g.e;z<=g.f;z++)for(int y=g.c;y<=g.d;y++)for(int x=g.a;x<=g.b;x++)
   for(int j=head[key(x,y,z)];j>=0;j=links[j].next){
    int k=links[j].what;if(seen[k]==i)continue;seen[k]=i;
    auto& r=bb[k];if(outside(A,r.b)||outside(r.a,B))continue;
    tested++;
    const auto& s=line[k];float dt=s.t1-s.t0;
    float t=solve(s.p,s.q-s.p,mix(a,d,s.t0),(d-a)*dt,mix(b,e,s.t0),(e-b)*dt,mix(c,h,s.t0),(h-c)*dt,stop[k]);
    if(t<stop[k]){mark[k]=i;stop[k]=t;}
   }
 }
 return tested;
}

