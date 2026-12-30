// Standalone closest pair of indexed surface meshes, metres, double precision.
// The target BVH is built once. All queries are read-only against that BVH.
#include <algorithm>
#include <array>
#include <vector>
#include <cmath>
#include <cstdint>
#include <numeric>
using namespace std;
struct P {
 double x,y,z;
 double at(int i) const{return i==0?x:i==1?y:z;}
 P operator-(P q)const{return {x-q.x,y-q.y,z-q.z};}
 P operator+(P q)const{return {x+q.x,y+q.y,z+q.z};}
 P operator*(double k)const{return {x*k,y*k,z*k};}
 P cross(P q)const{return {y*q.z-z*q.y,z*q.x-x*q.z,x*q.y-y*q.x};}
 double dot(P q)const{return x*q.x+y*q.y+z*q.z;}
 double len2()const{return dot(*this);}
};
static constexpr double eps=1.e-24;
using Tri=array<P,3>;
using Face=array<uint32_t,3>;
struct B {
 P l={1.e12,1.e12,1.e12},h={-1.e12,-1.e12,-1.e12};
 void add(P u){l={min(l.x,u.x),min(l.y,u.y),min(l.z,u.z)};h={max(h.x,u.x),max(h.y,u.y),max(h.z,u.z)};}
 void add(Tri t){for(P p:t)add(p);}
 double d2(const B &b)const{
  P d={max(0.,max(l.x-b.h.x,b.l.x-h.x)),max(0.,max(l.y-b.h.y,b.l.y-h.y)),max(0.,max(l.z-b.h.z,b.l.z-h.z))};
  return d.len2();
 }
};
struct Best {
 double v;
 P x,y;
 int a=-1,b=-1;
 void put(P p,P q,int i,int j){
  double d=(p-q).len2(); if(d<v){v=d;x=p;y=q;a=i;b=j;}
 }
 void plane(Tri t,Tri line,int i,int j,bool flip){
  P n=(t[1]-t[0]).cross(t[2]-t[0]);double l=n.len2();if(l<eps)return;
  auto inside=[&](P x){
   for(int k=0;k<3;k++)if((t[(k+1)%3]-t[k]).cross(x-t[k]).dot(n)<-l*1.e-10)return false;
   return true;
  };
  for(int k=0;k<3;k++){
   P p=line[k],q=line[(k+1)%3];
   double sa=n.dot(p-t[0]),sb=n.dot(q-t[0]);
   if(sa*sb<0.){
    P a=p+(q-p)*(sa/(sa-sb));
    if(inside(a)){put(a,a,i,j);return;}
   }
   if(sa*sa<l*v&&inside(p)){
    P a=p-n*(sa/l);if(flip)put(p,a,i,j);else put(a,p,i,j);
   }
  }
 }
 void tri(Tri t,Tri s,int i,int j){
  plane(t,s,i,j,false);if(v==0.)return;
  plane(s,t,i,j,true);if(v==0.)return;
  for(int k=0;k<3;k++)for(int l=0;l<3;l++){
   P p=t[k],q=s[l],u=t[(k+1)%3]-p,w=s[(l+1)%3]-q,r=p-q;
   double d=u.len2(),e=w.len2(),f=w.dot(r),c=u.dot(r),b=u.dot(w);
   double h=d*e-b*b;
   double x=h>eps?clamp((b*f-c*e)/h,0.,1.):0.;
   double y=e>eps?(b*x+f)/e:0.;
   if(y<0.||y>1.||e<=eps){
    y=clamp(y,0.,1.);
    x=d>eps?clamp((b*y-c)/d,0.,1.):0.;
   }
   put(p+u*x,q+w*y,i,j);
  }
 }
};
struct Node {B box;int l=-1,r=-1,i,j;};
struct Tree{
 vector<Node> nodes;
 vector<Tri> triangles;
 vector<B> boxes;
 vector<int> ord;
 int init(int i,int j){
  Node b;b.i=i;b.j=j;
  for(int k=i;k<j;k++){B x=boxes[ord[k]];b.box.add(x.l);b.box.add(x.h);}
  if(j-i>5){
   auto p=b.box.h-b.box.l;int a=(p.x>p.y?(p.x>p.z?0:2):(p.y>p.z?1:2));
   auto key=[&](int t){return boxes[t].l.at(a)+boxes[t].h.at(a);};
   int m=(i+j)/2;
   nth_element(ord.begin()+i,ord.begin()+m,ord.begin()+j,[&](int x,int y){return key(x)<key(y);});
   b.l=init(i,m);b.r=init(m,j);
  }
  nodes.push_back(b);return int(nodes.size()-1);
 }
 Tree(const P *x,const Face *f,int n){
  ord.resize(n);iota(ord.begin(),ord.end(),0);
  triangles.resize(n);boxes.resize(n);
  for(int i=0;i<n;i++){
   for(int j=0;j<3;j++)triangles[i][j]=x[f[i][j]];
   boxes[i].add(triangles[i]);
  }
  init(0,n);
 }
 void solve(int k,const B& b,Tri t,int j,Best &best) const{
  const auto& node=nodes[k];
  if(node.l<0){
   for(int l=node.i;l<node.j;l++){
    int i=ord[l];
    if(boxes[i].d2(b)<best.v)best.tri(triangles[i],t,i,j);
   }
   return;
  }
  int x=node.l,y=node.r;
  double u=nodes[x].box.d2(b),v=nodes[y].box.d2(b);
  if(u>v){swap(x,y);swap(u,v);}
  if(u<best.v)solve(x,b,t,j,best);
  if(v<best.v)solve(y,b,t,j,best);
 }
};
extern "C" Tree* create(const P *x,const Face *f,int n){return new Tree(x,f,n);}
extern "C" void drop(Tree *h){delete h;}
extern "C" double distanceTo(Tree *h,const P* x,const Face *f,int n,double cap,double *out){
 Best r{cap*cap,{},{},-1,-1};
 for(int i=0;i<n&&r.v>0.;i++){
  Tri t={x[f[i][0]],x[f[i][1]],x[f[i][2]]};B b;b.add(t);
  if(h->nodes.back().box.d2(b)<r.v)h->solve(int(h->nodes.size()-1),b,t,i,r);
 }
 out[0]=r.a;out[1]=r.b;
 for(int k=0;k<3;k++){out[k+2]=r.x.at(k);out[k+5]=r.y.at(k);}
 return sqrt(r.v);
}
