// Surface obstacle projection for the flexible cover. Reuse the read-only
// topology of the existing closest-pair queries. Both sides are triangles.
#include "../order/near.cpp"
struct Map94{
 double x[12];
 P operator()(P p)const{
  return {x[0]*p.x+x[1]*p.y+x[2]*p.z+x[3],
          x[4]*p.x+x[5]*p.y+x[6]*p.z+x[7],
          x[8]*p.x+x[9]*p.y+x[10]*p.z+x[11]};
 }
};
struct Query94{
 const Tree* tree;
 Tri sheet;
 const Map94* toPlate;
 double* hit;
 B search;
 static double cross(P a,P b){return a.x*b.y-a.y*b.x;}
 static bool contains(const Tri& t,P x,double& a,double& b){
  auto u=t[1]-t[0],v=t[2]-t[0],p=x-t[0];auto d=cross(u,v);
  if(abs(d)<1.e-12)return false;
  a=cross(p,v)/d;b=cross(u,p)/d;
  return a>=-1.e-10&&b>=-1.e-10&&a+b<=1.0000000001;
 }
 void put(double z,double a,double b){
  if(z>hit[0]){hit[0]=z;hit[1]=1.-a-b;hit[2]=a;hit[3]=b;}
 }
 void test(int i){
  Tri t;for(int j=0;j<3;j++)t[j]=(*toPlate)(tree->triangles[i][j]);
  // The maximum of a linear signed gap over a projected overlap occurs
  // at one of its clipping vertices, on a corner or an edge crossing.
  for(int j=0;j<3;j++){
   double a,b;
   if(contains(t,sheet[j],a,b))put(sheet[j].z-(t[0].z+a*(t[1].z-t[0].z)+b*(t[2].z-t[0].z)),j==1,j==2);
   if(contains(sheet,t[j],a,b))put(sheet[0].z+a*(sheet[1].z-sheet[0].z)+b*(sheet[2].z-sheet[0].z)-t[j].z,a,b);
   auto p=sheet[j],u=sheet[(j+1)%3]-p;
   for(int k=0;k<3;k++){
    auto q=t[k],v=t[(k+1)%3]-q; auto det=cross(u,v);if(abs(det)<1.e-13)continue;
    a=cross(q-p,v)/det;b=cross(q-p,u)/det;
    if(min(a,b)<-1.e-10||max(a,b)>1.0000000001)continue;
    put(p.z+a*u.z-q.z-b*v.z, j==0?a:j==1?1.-a:0.,j==1?a:j==2?1.-a:0.);
   }
  }
 }
 void visit(int i){
  const auto& n=tree->nodes[i];if(n.box.d2(search)>1.e-12)return;
  if(n.l>=0){visit(n.l);visit(n.r);return;}
  for(int j=n.i;j<n.j;j++){int k=tree->ord[j];if(tree->boxes[k].d2(search)<1.e-12)test(k);}
 }
};
extern "C" void contacts94(const Tree* tree,const P* verts,int nv,const Face* fc,int nt,
                           const Map94* into,const Map94* back,int n,double* hits) {
 Query94 q;q.tree=tree;
 for(int k=0;k<n;k++){
  q.toPlate=back+k;
  for(int i=0;i<nt;i++,hits+=4){
   q.hit=hits;
   q.search=B{};
   for(int j=0;j<3;j++){
    P a=q.sheet[j]=verts[k*nv+fc[i][j]],b=a;
    a.z-=20.;b.z+=.45;
    q.search.add(into[k](a));q.search.add(into[k](b));
   }
   q.visit((int)tree->nodes.size()-1);
  }
 }
}
// Relax elastic membrane stretch about the permanent bend of each strip.
// A yielded edge can take some plastic extension before membrane tension
// overcomes its attachment to the crease. All source bonds remain intact.
extern "C" void membrane94(int n,P* q,int nv,const P* rest,int ne,const uint32_t* edge,
                           int rounds,double compliance,double yieldRatio){
 vector<double> lengths(ne);
 for(int e=0;e<ne;e++)lengths[e]=sqrt((rest[edge[2*e]]-rest[edge[2*e+1]]).len2());
 vector<P> fixed(nv);
 for(int i=0;i<n;i++,q+=nv){
  copy(q,q+nv,fixed.begin());
  for(int j=0;j<rounds;j++){
   for(int a=0;a<nv;a++)q[a]=q[a]+(fixed[a]-q[a])*compliance;
   for(int k=0;k<ne;k++){
    int e=(j&1)?ne-1-k:k;
    int a=edge[2*e],b=edge[2*e+1];P d=q[b]-q[a];
    double r=sqrt(d.len2());if(r<1.e-10)continue;
    double L=lengths[e],amount=r-clamp(r,L*(1.-yieldRatio),L*(1.+yieldRatio));
    P c=d*(.37*amount/r);q[a]=q[a]+c;q[b]=q[b]-c;
   }
  }
 }
}
