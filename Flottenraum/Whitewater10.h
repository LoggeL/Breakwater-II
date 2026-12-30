// Aerated layer at a moving free surface. The pressure field supplies local
// height, velocity, foam concentration and slope. All distances in metres.
// The same traversal is compiled for Metal and for the CUDA version.
namespace swash10 {
#ifdef __METAL_VERSION__
#define FLUME inline
using V=float3;
using U=uint;
FLUME float value(V v){return noise10(v);}
FLUME float randomCell(U i){return rnd10(i);}
FLUME float sc(float a,float b,float v){return smoothstep(a,b,v);}
FLUME float ex(float x){return exp(x);}
FLUME float rt(float x){return sqrt(x);}
FLUME float lo(float a,float b){return min(a,b);}
FLUME float hi(float a,float b){return max(a,b);}
FLUME float down(float a){return floor(a);}
FLUME float ab(float a){return abs(a);}
#else
#define FLUME DEVICE
using V=v3;
using U=unsigned;
FLUME float value(V v){return grain(v);}
FLUME float randomCell(U i){return random01(i);}
FLUME float sc(float a,float b,float v){return smooth(a,b,v);}
FLUME float ex(float x){return expf(x);}
FLUME float rt(float x){return sqrtf(x);}
FLUME float lo(float a,float b){return fminf(a,b);}
FLUME float hi(float a,float b){return fmaxf(a,b);}
FLUME float down(float a){return floorf(a);}
FLUME float ab(float a){return fabsf(a);}
#endif
FLUME float one(float x){return lo(1.f,hi(x,0.f));}
struct Film {V radiance;float x,y,front;};
FLUME float travel(float off,float ray){return (ray<0.f?off:1.f-off)/hi(ab(ray),.000001f);}
FLUME Film through(V eye,V ray,V right,V up,V sun,V color,float limit,float age,float focal,
                   float level,float foam,V velocity,V normal,float shutter){
    Film result={color,0.f,0.f,limit};
    const float immersed=level-eye.z;
    // At the toe of the wave the sensor can be above the surface while its
    // far rays already intersect the breaker. Preserve that height gradient.
    float slope=dot(ray,normal);
    float gate=sc(-.58f,-.041f,age)*(1.f-sc(.18f,1.98f,age));
    float flood=sc(-4.4f,1.25f,immersed);
    float lip=(1.f-sc(1.f,18.f,ab(immersed)))*gate;
    // The compressed layer of air at the toe travels through the near
    // volume before the larger pockets break up in the subsurface flow.
    float bore=sc(-.56f,-.245f,age)*(1.f-sc(-.145f,.375f,age));
    float sweep=sc(-4.22f,-.75f,immersed)*(1.f-sc(4.71f,13.55f,immersed))*bore;
    gate=hi(gate,.96f*bore);
    lip=hi(lip,sweep);
    float lift=hi(gate*.13f,gate*hi(flood,lip));
    if(gate<.00001f||limit<.008f)return result;
    float reach=lo(6.52f,limit);
    V flow=velocity*(.077f*age)+V(.137f,-.551f,.51f)*age;
    V pos=eye-flow;
    V c(0.f);
    float tr=1.f,sx=0.f,sy=0.f;
    float focus=one(.5f+.5f*dot(ray,sun));
    float light=(.565f+.31f*focus+.23f*ray.z)*ex(-hi(0.f,immersed)*.0106f);
    float nearHaze=lift*(.149f+.162f*sc(0.f,.23f,foam));
    // Integrate continuously advected eddies. Jitter along the ray only, so
    // the same fine detail follows the froth when the camera rotates.
    for(int k=0;k<20;k++){
        float f=(float(k)+shutter)/20.f;
        float d=(.042f+.958f*f*f)*reach;
        float ds=reach*(.006f+.092f*f);
        V p=pos+ray*d;
        V a=p*V(1.37f,1.15f,1.72f)+V(.711f,-.42f,1.77f)*age;
        float fold=value(a);
        float curl=value(a*3.17f+V(fold*1.78f,1.54f*fold,-1.47f*fold));
        float mist=value(a*12.3f+V(.74f*curl));
        float depth=immersed-slope*d+1.9f*(fold-.49f)+.53f*(curl-.5f);
        float water=sc(-1.04f,.25f,depth);
        float sheet=lip*ex(-.77f*ab(depth));
        float scale=one(.52f*fold+.36f*curl+.12f*mist);
        float clump=sc(.394f,.74f,scale);
        float air=nearHaze*water*(.267f+1.26f*clump)+sheet*(.255f+1.39f*clump);
        float fringe=sweep*sc(-2.31f,-.49f,depth)*(1.f-sc(3.41f,9.43f,depth));
        float lace=sc(.335f,.81f,.25f*fold+.36f*curl+.39f*mist);
        air+=fringe*(.216f+1.23f*lace)*(.41f+.94f*fold);
        float mass=1.f-ex(-air*ds);
        float lobes=(.15f+1.67f*clump)*(.49f+.61f*mist);
        V scatter=(V(.014f,.085f,.124f)+V(.154f,.342f,.358f)*lobes)*light;
        scatter+=V(.12f,.18f,.193f)*fringe*light*(.17f+lace*lace*1.12f);
        c+=scatter*(mass*tr);
        float refraction=tr*mass*(.47f+.82f*sheet);
        sx+=(curl-fold)*refraction;
        sy+=(mist-.71f*fold-.145f)*refraction;
        tr*=1.f-mass;
    }
    // A front-to-back grid walk. Each occupied cell contains one sphere
    // that fits inside the cell. Evaluate real ray/sphere intersections,
    // a dark transmitted core and the glint reflected toward the sun.
    float bubbleGate=lift*sc(-2.87f,1.f,immersed)*(.57f+.43f*sc(.045f,.32f,foam));
    bubbleGate=hi(bubbleGate,.85f*sweep);
    if(bubbleGate>.004f){
        float cell=.158f;
        V seed=(eye-velocity*(.033f*age)-V(.124f,-.113f,.282f)*age)/cell;
        V grid=V(down(seed.x),down(seed.y),down(seed.z));
        V off=seed-grid;
        V next(travel(off.x,ray.x),travel(off.y,ray.y),travel(off.z,ray.z));
        V step(1.f/hi(ab(ray.x),.000001f),1.f/hi(ab(ray.y),.000001f),1.f/hi(ab(ray.z),.000001f));
        V signDir(ray.x<0.f?-1.f:1.f,ray.y<0.f?-1.f:1.f,ray.z<0.f?-1.f:1.f);
        float entry=0.f;
        for(int k=0;k<36;k++){
            if(entry*cell>limit)break;
            float leave=lo(next.x,lo(next.y,next.z));
            U h=U(int(grid.x))*73471u^U(int(grid.y))*91229u^U(int(grid.z))*105977u;
            if(leave>2.65f&&randomCell(h)<.73f){
                V centre=grid+V(.13f)+V(randomCell(h+1u),randomCell(h+2u),randomCell(h+3u))*.74f;
                V q=centre-seed;
                float r=randomCell(h+4u);
                float radius=.0058f+.032f*r*r+.076f*r*r*r*r*r*r;
                float d=dot(q,ray);
                V v=ray*d-q;
                float rad2=radius*radius;
                float delta=rad2-dot(v,v);
                if(delta>0.f&&d*cell<limit&&d>2.65f){
                    V n=(v-ray*rt(delta))/radius;
                    float incidence=one(-dot(n,ray));
                    float edge=1.f-incidence;edge*=edge;
                    float glint=one(dot(ray+n*(2.f*incidence),sun));
                    glint*=glint;glint*=glint;glint*=glint;glint*=glint;
                    float rim=.036f+.28f*sc(.02f,.51f,edge)+.33f*(1.f-sc(.32f,.66f,incidence));
                    float fade=bubbleGate*sc(2.65f,6.f,d)*(1.f-sc(17.5f,25.f,d))*sc(.18f,.61f,focal*radius/d);
                    float flock=value((centre-grid*.9597f)*V(1.33f,1.21f,.743f));
                    float gain=fade*(.82f+.67f*tr)*(.216f+.893f*sc(.21f,.78f,flock));
                    c+=V(.61f,.93f,1.f)*(gain*light*(rim+1.04f*glint));
                    tr*=1.f-gain*(.43f+.125f*edge);
                    sx+=dot(n,right)*.265f*gain;sy-=dot(n,up)*.265f*gain;
                }
            }
            if(next.x==leave){next.x+=step.x;grid.x+=signDir.x;}
            else if(next.y==leave){next.y+=step.y;grid.y+=signDir.y;}
            else {next.z+=step.z;grid.z+=signDir.z;}
            entry=leave;
        }
    }
    result.radiance=c+color*tr;
    result.x=focal*.021f*sx;
    result.y=focal*.021f*sy;
    result.front=.018f;
    return result;
}
#undef FLUME
}

