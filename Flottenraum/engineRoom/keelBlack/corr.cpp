// Refine each frame after Bullet. A moving, torn skin may not coincide with
// its convex collision proxy on a thin flange. Intersect the separating-axis
// intervals against the actual deck triangles. Preserve the smallest offset
// not touching any layer of the deck. This is a geometric contact projection.
#include "order/near.cpp"
struct Slab {
 const Tri *carrier;
 const B *bounds;
 const Tree *tree;
 B sweep;
 Tri t;
 double limit;
 P axis;
 vector<pair<double,double>> depth;
 bool narrow(P u,const Tri& g,double &a,double &b)const{
    const double d=axis.dot(u);
    double x=u.dot(t[0]),y=u.dot(t[1]),z=u.dot(t[2]);
    double r=u.dot(g[0]),s=u.dot(g[1]),h=u.dot(g[2]);
    double lo=min(min(r,s),h)-max(max(x,y),z);
    double hi=max(max(r,s),h)-min(min(x,y),z);
    if(abs(d)<1.e-13)return (lo<=1.e-10&&hi>=-1.e-10);
    lo/=d;hi/=d;
    if(lo>hi)swap(lo,hi);
    a=max(a,lo);b=min(b,hi);
    return a<=b+1.e-9;
 }
 void add(int i){
    const Tri& g=carrier[i];
    P u[3]={t[1]-t[0],t[2]-t[1],t[0]-t[2]};
    P v[3]={g[1]-g[0],g[2]-g[1],g[0]-g[2]};
    P n=v[0].cross(v[1]),m=u[0].cross(u[1]);
    if(n.len2()<1.e-21||m.len2()<1.e-21)return;
    double a=-.1,b=limit;
    if(!narrow(n,g,a,b)||!narrow(m,g,a,b))return;
    for(P l:u){
        if(!narrow(l.cross(axis),g,a,b))return;
        for(P q:v)if(!narrow(l.cross(q),g,a,b))return;
    }
    for(P q:v)if(!narrow(q.cross(axis),g,a,b))return;
    if(n.cross(m).len2()<1.e-15){
        for(P l:u)if(!narrow(l.cross(m),g,a,b))return;
        for(P q:v)if(!narrow(q.cross(n),g,a,b))return;
    }
    depth.push_back({a,b});
 }
 void scan(int j){
    const auto& node=tree->nodes[j];
    if(node.box.d2(sweep)>1.e-13)return;
    if(node.l<0){
        for(int k=node.i;k<node.j;k++){
            int i=tree->ord[k];
            if(bounds[i].d2(sweep)<1.e-13)add(i);
        }
    }else{
        scan(node.l);scan(node.r);
    }
 }
};
extern "C" int corrections(const Tree *tree,int nv,const P *x,int nt,const Face *g,
                    int frames,const double *motion,const P *axis,double limit,double *out) {
    Slab s;
    s.carrier=tree->triangles.data();s.bounds=tree->boxes.data();s.tree=tree;
    s.limit=limit;
    vector<P> v(nv);
    int flags=0;
    for(int f=0;f<frames;f++){
        s.depth.clear();
        s.axis=axis[f];
        const double *a=motion+12*f;
        B swept;
        for(int k=0;k<nv;k++){
            P w=x[k];
            v[k]={a[0]*w.x+a[1]*w.y+a[2]*w.z+a[3],
                  a[4]*w.x+a[5]*w.y+a[6]*w.z+a[7],
                  a[8]*w.x+a[9]*w.y+a[10]*w.z+a[11]};
            swept.add(v[k]);
        }
        P ext=s.axis*limit;
        swept.add(swept.l+ext);swept.add(swept.h+ext);
        if(tree->nodes.back().box.d2(swept)>1.e-13)continue;
        for(int i=0;i<nt;i++){
            s.t={v[g[i][0]],v[g[i][1]],v[g[i][2]]};
            B b;b.add(s.t);
            s.sweep=b;
            s.sweep.add(b.l+ext);s.sweep.add(b.h+ext);
            s.scan(int(tree->nodes.size())-1);
        }
        if(s.depth.empty())continue;
        sort(s.depth.begin(),s.depth.end());
        double d=0;
        for(auto q:s.depth){
            if(q.first>d+.035)break;
            if(q.second>d-.018)d=max(d,q.second+.018);
        }
        if(d>0){
            flags++;out[f]=d;
        }
    }
    return flags;
}
