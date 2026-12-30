// Bullet takes over the motion of the broken gun after the dense plastic solve.
// Coordinates are metres, seconds and kg. The frame follows the carrier and
// the integration uses its measured rotation, gravity and acceleration.
#include <btBulletDynamicsCommon.h>
#include <vector>
#include <memory>
#include <cmath>
#include <cstdio>
#include <algorithm>
#include <cstring>

using V=btVector3;
using Tr=btTransform;
using Mat=btMatrix3x3;
V v3(const float *p){return V(p[0],p[1],p[2]);}
void xyz(float *p,const V& a){for(int i=0;i<3;i++)p[i]=a[i];}
struct Boat {
    std::vector<std::unique_ptr<btStridingMeshInterface>> meshes;
    std::vector<std::unique_ptr<btCollisionShape>> shapes;
    std::vector<std::unique_ptr<btRigidBody>> bodies;
    std::vector<V> centres;
    std::vector<float> drag;
    btDefaultCollisionConfiguration config;
    btCollisionDispatcher dispatch{&config};
    btDbvtBroadphase broad;
    btSequentialImpulseConstraintSolver solver;
    btDiscreteDynamicsWorld world{&dispatch,&broad,&solver,&config};
    Boat(){
        world.setGravity(V(0,0,-9.81f));
        auto& i=world.getSolverInfo();
        i.m_numIterations=20;
        i.m_splitImpulse=true;
        i.m_splitImpulsePenetrationThreshold=-.015f;
        i.m_erp2=.13f;
        i.m_solverMode|=SOLVER_USE_2_FRICTION_DIRECTIONS|SOLVER_ENABLE_FRICTION_DIRECTION_CACHING;
        world.getDispatchInfo().m_allowedCcdPenetration=.005f;
    }
    template<typename S,typename...P> S *shape(P&&...params) {
        S *s=new S(std::forward<P>(params)...);
        shapes.emplace_back(s);
        return s;
    }
    void addHull(int nv,float *v,int nt,int *ix,float width){
        auto m=new btTriangleIndexVertexArray(nt,ix,12,nv,v,12);meshes.emplace_back(m);
        auto s=shape<btBvhTriangleMeshShape>(m,false);
        s->setMargin(width);
        auto b=new btRigidBody(0,nullptr,s);
        b->setRestitution(.34f);b->setFriction(.77f);b->setRollingFriction(.036f);
        b->setUserIndex(-1);
        bodies.emplace_back(b);
        world.addRigidBody(b,2,1);
    }
    // Each convex member has its own support map. No slab between separated sections.
    void add(int i,const float *t,int np,const int* sizes,const float* cloud,float pad){
        auto compound=shape<btCompoundShape>();
        V pos=v3(t);Tr w(Mat::getIdentity(),pos);
        for(int p=0;p<np;p++){
            auto s=shape<btConvexHullShape>();
            for(int j=0;j<sizes[p];++j,cloud+=3)s->addPoint(v3(cloud)-pos,false);
            s->setMargin(pad);
            s->recalcLocalAabb();
            compound->addChildShape(Tr::getIdentity(),s);
        }
        btScalar mass=t[9];V diag;
        compound->calculateLocalInertia(mass,diag);
        // Diagonal second moments on the original, folded geometry.
        if(t[14]>0)diag=v3(t+12)*mass;
        auto b=new btRigidBody(mass,nullptr,compound,diag);
        b->setCenterOfMassTransform(w);
        b->setInterpolationWorldTransform(w);
        b->setLinearVelocity(v3(t+3));
        b->setAngularVelocity(v3(t+6));
        b->setFriction(.69f);b->setRestitution(.36f);
        b->setRollingFriction(.027f);b->setSpinningFriction(.01f);
        b->setDamping(.0f,.038f);
        b->setSleepingThresholds(.095f,.035f);
        b->setCcdSweptSphereRadius(.08f);
        b->setCcdMotionThreshold(.135f);
        b->setUserIndex(i);
        bodies.emplace_back(b);
        centres.push_back(pos);drag.push_back(t[10]);
        world.addRigidBody(b,1,t[11]>0?3:2);
    }
    void removeLinks(){
        for(auto& b:bodies)world.removeRigidBody(b.get());
    }
    ~Boat(){removeLinks();}
};
extern "C" int bulletRail(int nv,float *v,int nt,int *ix,int n,const float *data,
                           const int *counts,const int *dims,const float *cloud,int frames,
                           const float *time,const float *acceleration,int rate,float pad,
                           float* poses,float *hit,float *state){
    Boat e;
    e.addHull(nv,v,nt,ix,.055f);
    for(int i=0;i<n;++i){
        e.add(i,data+16*i,counts[i],dims,cloud,pad);
        for(int j=0;j<counts[i];++j)cloud+=3*(*dims++);
    }
    // While welded the original shell shared material at its torn flanges.
    // Avoid self-repulsion of those existing seams until they separate.
    std::vector<std::pair<btRigidBody*,btRigidBody*>> seams;
    e.world.performDiscreteCollisionDetection();
    for(int j=0;j<e.dispatch.getNumManifolds();j++){
        auto *pair=e.dispatch.getManifoldByIndexInternal(j);
        int a=pair->getBody0()->getUserIndex(),b=pair->getBody1()->getUserIndex();
        if(a<0||b<0)continue;
        float overlap=0;
        for(int k=0;k<pair->getNumContacts();k++)overlap=std::min(overlap,float(pair->getContactPoint(k).getDistance()));
        if(overlap<-.012f){
            auto *A=e.bodies[a+1].get(), *B=e.bodies[b+1].get();
            if(A->checkCollideWith(B)){
                A->setIgnoreCollisionCheck(B,true);
                B->setIgnoreCollisionCheck(A,true);
                seams.emplace_back(A,B);
            }
            e.dispatch.clearManifold(pair);
        }
    }
    int contacts=0;
    for(int f=0;f<frames;++f){
        if(f){
            for(auto& q:seams)if(q.first){
                V a,b,c,d;q.first->getAabb(a,b);q.second->getAabb(c,d);
                if(!TestAabbAgainstAabb2(a,b,c,d)){
                    q.first->setIgnoreCollisionCheck(q.second,false);
                    q.second->setIgnoreCollisionCheck(q.first,false);
                    q.first=nullptr;
                }
            }
            float dt=time[f]-time[f-1];
            int steps=std::max(1,int(std::ceil(dt*rate-1.e-3f)));
            float sub=dt/steps;
            const float *g=acceleration+15*(f-1);
            V gravity=v3(g),omega=v3(g+3),domega=v3(g+6),air=v3(g+9),origin=v3(g+12);
            // Set acceleration on active bodies only. Sleeping objects ride the deck.
            for(int step=0;step<steps;++step){
                for(int i=0;i<n;i++){
                    auto *b=e.bodies[i+1].get();
                    if(!b->isActive())continue;
                    V x=b->getCenterOfMassPosition()-origin;
                    V l=b->getLinearVelocity();
                    V relative=l+omega.cross(x)-air;
                    V a=gravity-2.f*omega.cross(l)-domega.cross(x)-omega.cross(omega.cross(x));
                    a-=relative*(relative.length()*e.drag[i]);
                    b->setGravity(a);
                }
                e.world.stepSimulation(sub,0);
                for(int j=0;j<e.dispatch.getNumManifolds();j++){
                    auto *pair=e.dispatch.getManifoldByIndexInternal(j);
                    int a=pair->getBody0()->getUserIndex(),b=pair->getBody1()->getUserIndex();
                    if(a<0&&b<0)continue;
                    for(int k=0;k<pair->getNumContacts();k++){
                        auto& m=pair->getContactPoint(k);
                        float impulse=m.getAppliedImpulse();if(impulse<=0)continue;
                        contacts++;
                        for(int idx:{a,b})if(idx>=0){
                            float *s=hit+(n*f+idx)*12;
                            if((a<0||b<0))s[11]+=impulse;
                            else s[10]+=impulse;
                            if(impulse>s[0]){
                                s[0]=impulse;s[1]=float(idx==a?b:a);
                                xyz(s+2,m.getPositionWorldOnB());xyz(s+5,m.m_normalWorldOnB*(idx==a?1.f:-1.f));
                                s[8]=time[f-1]+sub*(step+1);s[9]=m.getDistance();
                            }
                        }
                    }
                }
            }
        }
        for(int i=0;i<n;++i){
            auto *b=e.bodies[i+1].get();
            Tr t=b->getCenterOfMassTransform();
            V off=t.getOrigin()-t.getBasis()*e.centres[i];
            float *out=poses+(f*n+i)*12;
            for(int row=0;row<3;row++){xyz(out+row*4,t.getBasis()[row]);out[4*row+3]=off[row];}
            out=state+(f*n+i)*9;
            xyz(out,t.getOrigin());xyz(out+3,b->getLinearVelocity());xyz(out+6,b->getAngularVelocity());
        }
    }
    return contacts;
}
