#include "rays.hpp"
using namespace bay;
static_assert(sizeof(V)==12);
struct State : Acoustic {
    Transport dust;
};
extern "C" {
State* create(){return new State;}
void destroy(State* s){delete s;}
void start_mask(State* s,int fixed){s->mesh.begin(fixed!=0);}
void stamp(State* s,const V* points,int count,const U* faces,int nt,int mat,const V* motion){
    s->mesh.stamp(points,count,faces,nt,mat,motion);
}
void lock_mask(State* s){s->mesh.fixed=s->mesh.solid;}
void jets(State* s,const float* gas,float dt){s->engines(gas,dt);}
void unlock(State* s){s->uncover();}
void advance(State* s,int k){s->step(k);}
float* pressure(State* s){return s->p.data();}
void expose(State* s,float age,int k,const float* rot,B* rg,float* stats,int seed){
    auto& d=s->dust;
    d.sample(*s,age,k,seed!=0);
    d.move(*s);
    d.encode(rot,rg);
    stats[0]=float(d.grains.size());stats[1]=float(d.collisions);
    for(int j=0;j<8;j++){
        stats[j+2]=float(d.created[j]);stats[j+10]=d.launched[j];stats[j+18]=d.visible[j];
    }
}
B* coarse(State* s){return s->dust.material.data();}
B* cover(State* s){return s->dust.closed.data();}
void probe(State* s,const float* r,const float* cam,const B* a,const B* b,float f,float age,int w,int h,float* dest,int vary){
    TestRays(a,b,f).integrate(s->mesh,r,cam,age,w,h,dest,vary!=0);
}
B* material(State* s){return s->mesh.solid.data();}
}
