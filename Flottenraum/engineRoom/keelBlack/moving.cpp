// Refine motion against the live B/C traverses, their recoiling tubes and other shards.
// Kinematic triangle meshes carry the original solved positions. One free body is
// integrated on each pass. The binding is local to AV to keep precision at sea level.
#include "rail.cpp"
static Tr rigid(const float* p){
    Tr t(Mat(p[0],p[1],p[2],p[4],p[5],p[6],p[8],p[9],p[10]),V(p[3],p[7],p[11]));return t;
}
static Tr blend(const float* p,float s){
    Tr a=rigid(p),b=rigid(p+12);
    return Tr(a.getRotation().slerp(b.getRotation(),s).normalized(),a.getOrigin().lerp(b.getOrigin(),s));
}
extern "C" int followRail(int groups,const int* offsets,float *x,int *ix,const float *traj,
                           const float *data,int np,const int* dims,const float *cloud,int frames,
                           const float *time,const float *acceleration,int rate,float pad,
                           float* poses,float *hit,float *state){
    Boat e;
    e.add(0,data,np,dims,cloud,pad);
    auto *b=e.bodies[0].get();
    b->setActivationState(DISABLE_DEACTIVATION);
    for(int i=0;i<groups;i++){
        const int* r=offsets+4*i;
        e.addHull(r[1],x+3*r[0],r[3],ix+3*r[2],.055f);
        auto *k=e.bodies[i+1].get();
        k->setUserIndex(-i-1);
        if(!i)continue;
        k->setCollisionFlags((k->getCollisionFlags() & ~btCollisionObject::CF_STATIC_OBJECT) | btCollisionObject::CF_KINEMATIC_OBJECT);
        k->setActivationState(DISABLE_DEACTIVATION);
        Tr a=rigid(traj+(i-1)*frames*12);
        k->setWorldTransform(a);k->setInterpolationWorldTransform(a);
    }
    int contacts=0;
    for(int f=0;f<frames;++f){
        if(f){
            float dt=time[f]-time[f-1];
            int steps=std::max(1,int(std::ceil(dt*rate-1.e-3f)));
            float sub=dt/steps;
            const float *g=acceleration+15*(f-1);
            V gravity=v3(g),omega=v3(g+3),domega=v3(g+6),air=v3(g+9),origin=v3(g+12);
            for(int step=0;step<steps;++step){
                for(int j=1;j<groups;j++){
                    btRigidBody* k=e.bodies[j+1].get();
                    k->setWorldTransform(blend(traj+12*((j-1)*frames+f-1),float(step+1)/steps));
                }
                V x=b->getCenterOfMassPosition()-origin;
                V l=b->getLinearVelocity(),relative=l+omega.cross(x)-air;
                V a=gravity-2.f*omega.cross(l)-domega.cross(x)-omega.cross(omega.cross(x));
                b->setGravity(a-relative*(relative.length()*e.drag[0]));
                e.world.stepSimulation(sub,0);
                for(int j=0;j<e.dispatch.getNumManifolds();j++){
                    auto *pair=e.dispatch.getManifoldByIndexInternal(j);
                    int left=pair->getBody0()->getUserIndex(),right=pair->getBody1()->getUserIndex();
                    if(left<0&&right<0)continue;
                    for(int k=0;k<pair->getNumContacts();k++){
                        auto& m=pair->getContactPoint(k);
                        float impulse=m.getAppliedImpulse();if(impulse<=0)continue;
                        contacts++;
                        float *h=hit+f*12;
                        h[11]+=impulse;
                        if(impulse>h[0]){
                            h[0]=impulse;h[1]=float(left<0?-left-1:-right-1);
                            xyz(h+2,m.getPositionWorldOnB());xyz(h+5,m.m_normalWorldOnB*(left==0?1.f:-1.f));
                            h[8]=time[f-1]+sub*(step+1);h[9]=m.getDistance();
                        }
                    }
                }
            }
        }
        Tr t=b->getCenterOfMassTransform();
        V off=t.getOrigin()-t.getBasis()*e.centres[0];
        float *out=poses+f*12;
        for(int row=0;row<3;row++){xyz(out+row*4,t.getBasis()[row]);out[4*row+3]=off[row];}
        out=state+f*9;
        xyz(out,t.getOrigin());xyz(out+3,b->getLinearVelocity());xyz(out+6,b->getAngularVelocity());
    }
    return contacts;
}
