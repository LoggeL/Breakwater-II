// Yielding stringer. The unsprung trajectory is the original rigid body
// history. Residual translation and flexure are integrated in its frame.
#include "order/near.cpp"
struct Mapping{
    P a,b,c,d;
    P rot(P x)const{return {a.dot(x),b.dot(x),c.dot(x)};}
    P transpose(P x)const{return a*x.x+b*x.y+c*x.z;}
};
struct Query {
    P q,d;
    double best;
    void put(P x){
        P del=q-x;
        double f=del.len2();if(f<best){d=del;best=f;}
    }
    void edge(P x,P y){
        P w=y-x;put(x+w*clamp((q-x).dot(w)/max(1.e-18,w.len2()),0.,1.));
    }
    void nearest(Tri t){
        P u=t[1]-t[0],v=t[2]-t[0],n=u.cross(v);
        double h=n.len2();if(h<1.e-17)return;
        double s=(q-t[0]).dot(n);
        if(s*s>=best*h)return;
        P flat=q-n*(s/h);
        for(int i=0;i<3;i++){
            if((t[(i+1)%3]-t[i]).cross(flat-t[i]).dot(n)<0.){
                for(int j=0;j<3;j++)edge(t[j],t[(j+1)%3]);return;
            }
        }
        put(flat);
    }
    void search(const Tree& t,int k,const B& point){
        auto& m=t.nodes[k];if(point.d2(m.box)>=best)return;
        if(m.l<0){
            for(int j=m.i;j<m.j;j++){
                int i=t.ord[j];
                if(point.d2(t.boxes[i])<best)nearest(t.triangles[i]);
            }
        }else{
            int a=m.l,b=m.r;
            if(point.d2(t.nodes[a].box)>point.d2(t.nodes[b].box))swap(a,b);
            search(t,a,point);search(t,b,point);
        }
    }
};
static double norm(P v){return sqrt(max(eps,v.len2()));}
extern "C" int beam10(int obs,Tree** trees,const Mapping* poses,int count,int n,
    const P* rest,const double* radius,const double* drive,const double* opts,P* values,double* impulse){
    const int steps=int(opts[0]);double tether=opts[1],bend=opts[2],stretch=opts[3],friction=opts[4];
    vector<P>x(rest,rest+n),v(n),prior(n),lambda(n);
    vector<double>lag(n);
    int events=0;
    for(int f=0;f<count;f++){
        double dt=drive[2*f],live=drive[2*f+1];
        const Mapping* map=poses+obs*f;
        for(int i=0;i<n;i++){
            prior[i]=x[i];x[i]=x[i]+v[i]*(dt*exp(-friction*dt))+(rest[i]-x[i])*(dt*dt*tether);
            lambda[i]={};lag[i]=0.;
        }
        for(int it=0;it<steps;it++){
            for(int z=0;z<n-1;z++){
                const int i=it%2?z:n-2-z;
                P d=x[i+1]-x[i];
                double len=norm(d),a=stretch/(dt*dt);
                double scalar=-(len-norm(rest[i+1]-rest[i])+a*lag[i])/(2.+a);
                lag[i]+=scalar;
                d=d*(scalar/len);x[i]=x[i]-d;x[i+1]=x[i+1]+d;
            }
            for(int z=1;z<n-1;z++){
                const int i=it%2?z:n-1-z;
                const double a=bend/(dt*dt);
                P d=(x[i+1]+x[i-1]-x[i]*2.)-(rest[i+1]+rest[i-1]-rest[i]*2.);
                P update=(d+lambda[i]*a)*(-1./(6.+a));
                lambda[i]=lambda[i]+update;
                x[i]=x[i]-update*2.;x[i+1]=x[i+1]+update;x[i-1]=x[i-1]+update;
            }
            if(it%4==0||it==steps-1){
                for(int j=0;j<obs;j++){
                    const Tree& tree=*trees[j];
                    for(int i=0;i<n;i++){
                        double r=live*radius[i];
                        P q=map[j].rot(x[i])+map[j].d;
                        B b{q,q};Query c{q,{},r*r};
                        c.search(tree,int(tree.nodes.size()-1),b);
                        if(c.best>=r*r||c.best<1.e-15)continue;
                        double l=sqrt(c.best);
                        double correction=min(r-l,.85);
                        P normal=map[j].transpose(c.d)*(1./l);
                        x[i]=x[i]+normal*correction;
                        impulse[f*obs+j]+=correction;
                        ++events;
                    }
                }
            }
        }
        for(int i=0;i<n;i++){
            P dv=x[i]-prior[i];double limit=84.;
            v[i]=dv*(1./max(dt,norm(dv)/limit));
            values[f*n+i]=rest[i]+(x[i]-rest[i])*live;
        }
    }
    return events;
}
