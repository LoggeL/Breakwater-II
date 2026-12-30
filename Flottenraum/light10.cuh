#pragma once
#include "raster10.cuh"
#include "flow10.cuh"
namespace bw {
DEVICE unsigned scramble(unsigned u){
    u^=u>>16; u*=0x7feb352du; u^=u>>15;u*=0x846ca68bu;return u^(u>>16);
}
DEVICE float random01(unsigned a){return (scramble(a)>>8)*(1.f/16777216.f);}
DEVICE float grain(v3 p){
    int i=__float2int_rd(p.x),j=__float2int_rd(p.y),k=__float2int_rd(p.z);
    v3 a=p-v3(float(i),float(j),float(k));
    a=a*a*(v3(3.f)-a*2.f);
    unsigned h=i*35879u+j*94529u+k*83537u;
    float l=blend(blend(random01(h),random01(h+35879u),a.x),
        blend(random01(h+94529u),random01(h+130408u),a.x),a.y);
    h+=83537u;
    float u=blend(blend(random01(h),random01(h+35879u),a.x),
        blend(random01(h+94529u),random01(h+130408u),a.x),a.y);
    return blend(l,u,a.z);
}
DEVICE v3 env(const Scene& scene,v3 dir){
    float u=(.5f-(atan2f(dir.y,dir.x)+scene.sun.rotation)*(.5f/PI));
    float v=.5f+asinf(fminf(1.f,fmaxf(-1.f,dir.z)))/PI;
    return from4(tex2D<float4>(scene.env,u,v))*scene.sun.sky;
}
DEVICE v3 dome10(const Scene& scene,v3 dir,float gain){
    v3 x=env(scene,dir)*gain;
    return x*(1.f/(1.f+.065f*lum(x)))*v3(.97f,.989f,1.02f);
}
struct Tile{
    float4 a,b;
};
DEVICE float4 f4lerp(float4 a,float4 b,float t){return make_float4(blend(a.x,b.x,t),blend(a.y,b.y,t),blend(a.z,b.z,t),blend(a.w,b.w,t));}
DEVICE Tile lerpTile(Tile a,Tile b,float t){return {f4lerp(a.a,b.a,t),f4lerp(a.b,b.b,t)};}
DEVICE float4 decode4(u32 u){return make_float4((u&255u)*(1.f/255.f),((u>>8)&255u)*(1.f/255.f),((u>>16)&255u)*(1.f/255.f),(u>>24)*(1.f/255.f));}
DEVICE Tile readTile(const uint2* tex,int n,int x,int y){
    uint2 v=__ldg(tex+((y&(n-1))*n+(x&(n-1))));
    return {decode4(v.x),decode4(v.y)};
}
DEVICE Tile textureLevel(const Scene& s,float u,float v,int layer,int level){
    int n=s.cfg.aw>>level;
    int offset=(s.cfg.aw*s.cfg.aw-n*n)*4/3*s.cfg.nl+layer*n*n;
    const uint2* tex=s.tiles+offset;
    float x=u*n-.5f,y=v*n-.5f;
    int i=__float2int_rd(x),j=__float2int_rd(y);
    auto a=lerpTile(readTile(tex,n,i,j),readTile(tex,n,i+1,j),x-i);
    auto b=lerpTile(readTile(tex,n,i,j+1),readTile(tex,n,i+1,j+1),x-i);
    return lerpTile(a,b,y-j);
}
DEVICE Tile textureRead(const Scene& s,float u,float v,int layer,float rho){
    float lod=fminf(s.cfg.nmips-1.001f,fmaxf(0.f,log2f(fmaxf(1.f,rho))-.2f));
    int l=int(lod);
    return lerpTile(textureLevel(s,u,v,layer,l),textureLevel(s,u,v,layer,l+1),lod-l);
}
DEVICE v3 linear(v3 a){
    v3 v=a*.9478673f+v3(.0521327f);
    return v3(powf(v.x,2.4f),powf(v.y,2.4f),powf(v.z,2.4f));
}
DEVICE float lightingLayer10(const Pass& light,v3 P,v3 N,float nl){
    float texel=1.f/light.cam.focal;
    float4 sun=light.cam.project(P+N*(texel*.98f));
    float edge=fminf(fminf(sun.x,sun.y),fminf(light.cam.width-sun.x,light.cam.height-sun.y));
    if(edge<4.f || sun.z<1)return 1.f;
    float visibility=0.f;
    float bias=texel*(.31f+1.12f*(1.f-nl));
    // Four bilinear subfilters and distance-dependent penumbra for the warm key.
    int n=light.cam.width,i=int(sun.x),j=int(sun.y);
    float d=depth(light.z[j*n+i]);
    float spread=fminf(2.22f,.72f+.0084f*fmaxf(0.f,sun.z-d)*light.cam.focal);
    for(int y=0;y<2;y++)for(int x=0;x<2;x++){
        float u=sun.x-.5f+(x-.5f)*spread,v=sun.y-.5f+(y-.5f)*spread;
        int a=int(u),b=int(v);
        float q=sun.z-bias;
        bool t00=depth(light.z[a+n*b])>=q,t01=depth(light.z[a+1+n*b])>=q;
        bool t10=depth(light.z[a+n*(b+1)])>=q,t11=depth(light.z[a+1+n*(b+1)])>=q;
        visibility+=blend(blend(float(t00),float(t01),u-a),blend(float(t10),float(t11),u-a),v-b);
    }
    return visibility*.25f;
}
DEVICE float lighting(const Pass& light,v3 P,v3 N,float nl){
    float wide=lightingLayer10(light,P,N,nl);
    if(light.localSun.w<=0.f)return wide;
    float deck=lightingLayer10(deckLight10(light),P,N,nl);
    return blend(wide,deck,light.localSun.w);
}
DEVICE float occlusion(const Pass& p,v3 P,v3 N,int x,int y,float z,float mpp){
    const View& v=p.cam;
    float amount=0;
    float scale=.43f+sqrtf(mpp)*.67f;
    float horizon=fminf(18.f,fmaxf(2.8f,mpp*14.f));
    // Oriented world-space taps reconstructed from the mesh depth buffer.
    for(int j=0;j<20;j++){
        float a=float(j)*2.39996323f;
        float offset=1.3f+sq(j*(1.f/19.f))*fminf(32.f,horizon/mpp);
        int px=x+__float2int_rn(cosf(a)*offset),py=y+__float2int_rn(sinf(a)*offset);
        if(unsigned(px)>=v.width || unsigned(py)>=v.height)continue;
        float hit=depth(p.z[px+v.width*py]);
        if(fabsf(z-hit)>horizon*2.7f)continue;
        v3 vq=v.ray(px+.5f,py+.5f)*hit+(v.eye-P);
        float d2=dot(vq,vq);
        amount+=sat(dot(N,vq)*rsqrtf(fmaxf(1e-10f,d2))-.074f)/(1.f+d2/sq(horizon));
    }
    return expf(-amount*.251f);
}
// MAGAZINE10 GENERATED
// Rest centre indexed by XPBD plate.
static __device__ __constant__ float4 centre10[152]={
    {13.522080f,5.343109f,13.471114f,0.f},
    {59.968874f,8.997067f,16.757930f,0.f},
    {-10.823572f,-26.706784f,13.473546f,0.f},
    {-13.744808f,15.777698f,13.412509f,0.f},
    {14.653868f,-26.702352f,13.486949f,0.f},
    {39.050692f,5.647371f,10.789992f,0.f},
    {6.842657f,-5.344949f,13.515938f,0.f},
    {-39.771987f,9.460054f,21.387222f,0.f},
    {-13.665854f,-16.021415f,13.509227f,0.f},
    {-17.159762f,33.390813f,11.633929f,0.f},
    {30.206031f,7.169094f,22.885871f,0.f},
    {-21.037017f,-5.340521f,13.469606f,0.f},
    {25.178588f,32.853452f,11.547089f,0.f},
    {-15.029057f,-30.441422f,13.898957f,0.f},
    {-22.538315f,5.339866f,13.435557f,0.f},
    {35.112205f,-2.424603f,2.671507f,0.f},
    {19.802171f,-16.030996f,2.233711f,0.f},
    {11.057115f,25.701152f,25.893728f,0.f},
    {-9.105758f,-34.341842f,2.387154f,0.f},
    {-42.233248f,12.269902f,9.217582f,0.f},
    {-20.909130f,-5.343336f,25.329715f,0.f},
    {-13.545787f,-16.028026f,25.329013f,0.f},
    {13.849822f,-32.109949f,2.969336f,0.f},
    {-26.110030f,19.628930f,25.894868f,0.f},
    {18.675037f,26.693414f,13.439902f,0.f},
    {-13.456080f,-16.007380f,1.735811f,0.f},
    {-8.038108f,-22.040011f,3.583494f,0.f},
    {-3.716457f,-31.877689f,13.926869f,0.f},
    {-10.764717f,-26.695566f,25.331520f,0.f},
    {-10.866873f,-26.704074f,2.035216f,0.f},
    {-25.714246f,-25.503152f,13.845781f,0.f},
    {27.924068f,-5.337504f,25.332238f,0.f},
    {30.103274f,19.458276f,16.399444f,0.f},
    {23.822792f,28.512477f,4.802648f,0.f},
    {26.650599f,0.273735f,25.894144f,0.f},
    {72.066040f,8.996397f,16.758025f,0.f},
    {18.911801f,15.995497f,13.288506f,0.f},
    {12.634517f,5.339911f,2.294617f,0.f},
    {14.160776f,5.341317f,24.686350f,0.f},
    {27.806734f,-5.339984f,13.461660f,0.f},
    {8.042073f,-19.668260f,5.170704f,0.f},
    {27.293706f,-18.891776f,13.857151f,0.f},
    {-14.556655f,30.621851f,21.938036f,0.f},
    {-35.870861f,-4.308049f,13.898769f,0.f},
    {13.990536f,30.871942f,22.003395f,0.f},
    {44.144676f,8.751310f,16.598013f,0.f},
    {22.027629f,-29.054550f,2.391894f,0.f},
    {-27.971885f,-19.266601f,2.738308f,0.f},
    {-32.271878f,10.721604f,26.380670f,0.f},
    {-33.390388f,24.603862f,4.802124f,0.f},
    {6.960520f,-5.331249f,1.738849f,0.f},
    {-6.895412f,26.703371f,11.454983f,0.f},
    {31.108146f,21.597348f,16.511012f,0.f},
    {7.973551f,16.231509f,3.622864f,0.f},
    {-22.456007f,5.353438f,1.732392f,0.f},
    {-35.548146f,7.433718f,13.879289f,0.f},
    {-12.036842f,31.102751f,13.884777f,0.f},
    {-33.123588f,-16.103798f,13.900559f,0.f},
    {-2.876417f,9.441213f,1.855008f,0.f},
    {27.757007f,-5.299704f,1.742333f,0.f},
    {-8.037691f,4.820033f,3.590080f,0.f},
    {31.386926f,4.366192f,13.864190f,0.f},
    {4.295374f,27.845549f,3.067608f,0.f},
    {24.192407f,-14.301021f,3.646982f,0.f},
    {-0.301938f,-36.756122f,4.011724f,0.f},
    {21.404191f,25.528983f,13.460824f,0.f},
    {-13.753203f,32.097600f,2.372918f,0.f},
    {-0.772283f,32.108826f,13.453885f,0.f},
    {18.692440f,26.713823f,1.734037f,0.f},
    {28.719513f,16.053817f,13.899432f,0.f},
    {74.088020f,8.996397f,16.758076f,0.f},
    {-4.009961f,35.834429f,14.861044f,0.f},
    {-6.809803f,26.696427f,25.330347f,0.f},
    {-13.997667f,10.224301f,2.193268f,0.f},
    {-12.486291f,13.992512f,24.275897f,0.f},
    {22.507184f,13.858512f,2.999495f,0.f},
    {-31.762714f,18.752614f,13.874248f,0.f},
    {-23.021682f,27.219878f,13.903066f,0.f},
    {-4.273375f,-16.021195f,13.480566f,0.f},
    {-24.883109f,-20.041798f,3.340654f,0.f},
    {10.395600f,30.381936f,13.867053f,0.f},
    {-27.796979f,-24.308851f,17.163763f,0.f},
    {50.425842f,8.530468f,16.234668f,0.f},
    {8.031518f,-19.703345f,2.770267f,0.f},
    {-23.278580f,9.548362f,3.742781f,0.f},
    {35.924960f,-0.101998f,16.046838f,0.f},
    {17.645872f,4.734967f,26.380887f,0.f},
    {24.529212f,-24.007255f,22.117949f,0.f},
    {-10.321805f,-31.653377f,21.535627f,0.f},
    {26.289721f,-29.851720f,11.908825f,0.f},
    {-27.983586f,-9.125744f,26.382403f,0.f},
    {-3.743938f,18.100764f,26.380934f,0.f},
    {-10.383706f,-36.582950f,10.793712f,0.f},
    {-22.157257f,5.354749f,24.281694f,0.f},
    {19.271014f,-16.014608f,13.433065f,0.f},
    {-39.261647f,-18.216913f,11.322180f,0.f},
    {5.510820f,-18.040384f,26.380812f,0.f},
    {-11.185822f,-23.469500f,26.380905f,0.f},
    {19.801922f,-13.180723f,26.381066f,0.f},
    {0.155829f,-0.058107f,26.669985f,0.f},
    {-16.918326f,-5.961556f,26.547722f,0.f},
    {-35.358465f,-17.119197f,22.765772f,0.f},
    {12.811052f,20.978921f,26.380762f,0.f},
    {-21.168028f,15.800120f,26.381223f,0.f},
    {-37.107116f,-21.665819f,4.802504f,0.f},
    {14.778332f,-26.673371f,1.738065f,0.f},
    {7.463614f,-31.032127f,13.887980f,0.f},
    {7.267655f,-5.297517f,24.964849f,0.f},
    {14.777536f,-26.712459f,25.329993f,0.f},
    {-27.259491f,-19.145639f,26.380745f,0.f},
    {-12.895870f,-27.166565f,25.893451f,0.f},
    {58.076089f,-9.244399f,16.547109f,0.f},
    {18.169573f,16.251422f,25.174067f,0.f},
    {-20.453958f,-5.330277f,2.577444f,0.f},
    {89.793715f,8.996391f,16.758084f,0.f},
    {31.040667f,-7.447940f,13.899291f,0.f},
    {-0.062945f,-38.068698f,4.801894f,0.f},
    {-17.527077f,-22.324475f,26.372413f,0.f},
    {30.408173f,-19.915684f,16.449952f,0.f},
    {19.265976f,-16.016170f,25.329761f,0.f},
    {18.528893f,-27.196241f,13.891498f,0.f},
    {4.620611f,-26.344318f,5.265123f,0.f},
    {18.808917f,26.780184f,24.925646f,0.f},
    {-4.090856f,-35.800182f,14.936055f,0.f},
    {85.443907f,-8.996389f,16.758048f,0.f},
    {-15.881712f,-0.128739f,27.636884f,0.f},
    {8.290761f,13.027154f,26.989234f,0.f},
    {6.096324f,15.788967f,26.382438f,0.f},
    {4.929993f,-35.889753f,14.492181f,0.f},
    {-3.746912f,28.981038f,13.006057f,0.f},
    {37.005147f,-21.402022f,4.820089f,0.f},
    {44.183189f,-9.143066f,16.571246f,0.f},
    {-15.875956f,-10.300271f,28.093722f,0.f},
    {8.643605f,-36.250194f,12.012849f,0.f},
    {31.108218f,-22.721775f,16.511035f,0.f},
    {1.234775f,-13.027153f,26.989240f,0.f},
    {-0.246900f,-26.702010f,13.480456f,0.f},
    {1.234738f,13.027149f,26.989261f,0.f},
    {-22.467331f,-26.212297f,13.480560f,0.f},
    {15.452339f,-25.590941f,25.112931f,0.f},
    {-23.574915f,-2.063453f,12.408318f,0.f},
    {-15.876046f,9.363910f,28.093844f,0.f},
    {8.290798f,-13.027133f,26.989215f,0.f},
    {-43.835450f,0.000078f,10.663997f,0.f},
    {15.346822f,-13.027143f,26.989187f,0.f},
    {-34.734457f,-12.139981f,25.891383f,0.f},
    {-15.875989f,4.681954f,28.093701f,0.f},
    {-24.373461f,10.533376f,20.544210f,0.f},
    {15.346784f,13.027144f,26.989207f,0.f},
    {21.883850f,-26.702017f,13.480545f,0.f},
    {20.270957f,-0.919545f,19.085532f,0.f},
    {73.777762f,-8.996388f,16.758051f,0.f},
};
// Register heat in material coordinates, not image or deformed world
// coordinates. A very short pulse enters the right cheek at the survey
// position. The magazine fires after a delay and vents under the left skirt.
DEVICE v3 metalHeat10(u32 gid,v3 p,v3 color,float frame){
    float age=frame-1724.f;
    v3 c=p+from4(centre10[gid-242u]);
    v3 delta=c-v3(36.08649f,-21.0174f,14.87052f);
    float scar=dot(delta,delta);
    float fire=smooth(.72f,6.81f,age);
    float raw=grain(c*.377f)*.7f+grain(c*1.387f)*.3f;
    float n=raw-.5f;
    float coarse=grain(c*.112f);
    float hot=expf(-fmaxf(0.f,age-11.f)*.074f);
    if(scar<463.f){
        v3 u=v3(-.951876f,.185047f,-.244316f);
        v3 r=delta-u*dot(u,delta);
        float edge=sqrtf(dot(r,r))+1.772f*n+.674f*(coarse-.5f);
        float rho=edge-3.37f-.83f*fire;
        float hit=smooth(-.037f,.445f,age)*(1.f-smooth(12.f,20.f,sqrtf(scar)));
        float interior=(1.f-smooth(-.65f,.354f,rho))*hit;
        float anneal=hit*expf(-fabsf(rho)*1.12f);
        float black=hit*(1.f-smooth(1.46f,7.88f,rho+n));
        color=mix(color,color*.117f+v3(.025f,.016f,.013f),black);
        color=mix(color,v3(.029f,.002f,.0009f),interior);
        color+=v3(5.96f,.311f,.013f)*(anneal*(.37f+1.26f*raw)*hot);
        color+=v3(4.1f,.282f,.038f)*(interior*hot*smooth(.44f,.98f,coarse+n));
    }
    float radius=sqrtf(sq(c.x)+sq(c.y));
    float below=1.f-smooth(3.f,13.f,c.z+5.17f*n);
    float depth=1.f-smooth(27.f,42.f,radius+6.6f*n);
    float bursts=smooth(1.24f,6.f,age-1.6f*coarse);
    float charred=smooth(.24f,.83f,coarse+.73f*n+.15f);
    float inside=1.f-smooth(35.f,41.f,radius);
    float burn=fire*(.13f+.55f*charred+.29f*depth);
    float soot=(1.f-smooth(8.f,27.f,c.z+21.f*n))*(.21f+.56f*coarse);
    float oxide=sat(fmaxf(below*bursts*charred,burn*(.41f+.43f*inside)+soot*fire));
    color=mix(color,color*.163f+v3(.027f,.016f,.012f)*(.66f+raw),oxide);
    float fracture=expf(-fabsf(c.z-4.1f+n*1.52f)*1.61f);
    float vent=bursts*hot*(.37f+.68f*raw)*(1.f-smooth(44.f,49.f,radius));
    color+=v3(2.137f,.183f,.017f)*(vent*(fracture*charred*1.93f*smooth(.22f,.68f,coarse+n)+.031f*below+.115f*depth));
    color+=v3(.37f,.039f,.007f)*(hot*fire*charred*depth*smooth(.53f,.76f,raw));
    return color;
}
// MAGAZINE10 END
// S2-XPBD-DECODE10
DEVICE v3 s2Cell10(v3 x){
    return v3(floorf(x.x*(1.f/128.f)+.5f),floorf(x.y*(1.f/128.f)+.5f),floorf(x.z*(1.f/128.f)+.5f));
}

// VECTOR10 BEGIN: the XPBD driver updates position only. Faceted triangles
// retain rest position, solved load time, torn edge and bend in the unused
// normal slot, so scorches and incandescent lips stay attached to the metal.
DEVICE v3 vectorRead10(v3 data) {
    return v3(fabsf(data.x)-128.f,data.y-64.f*floorf(data.y/64.f+.5f),
                  data.z-64.f*floorf(data.z/64.f+.5f));
}
DEVICE v3 vectorLight10(v3 color,v3 a,v3 b,v3 c,v3 weights,v3 faceN,v3 pos,float frame) {
    if(frame<672.0505f)return color;
    v3 rest=vectorRead10(a)*weights.x+vectorRead10(b)*weights.y+vectorRead10(c)*weights.z;
    float edge=sat(dot(weights,v3(a.x<0.f?1.f:0.f,b.x<0.f?1.f:0.f,c.x<0.f?1.f:0.f)));
    v3 meta=a*weights.x+b*weights.y+c*weights.z-rest;
    float loaded=meta.y/512.f;
    float bend=sat(meta.z/2048.f);
    float age=frame-672.0505f;
    float phase=10.f+(frame-672.f)*.38461538f+.52f*fmaxf(0.f,frame-685.f);
    v3 channel=v3(.37455f,.92710f,-.01173f);
    v3 contact=v3(10.43292f,-14.20850f,.16817f);
    v3 q=rest-contact;
    float along=dot(q,channel);
    v3 side=q-channel*fminf(15.365f,fmaxf(0.f,along));
    float off=dot(side,side);
    v3 mid=v3(16.17f,0.f,-.18f);
    v3 fromFuse=rest-mid;
    float deep=dot(fromFuse,fromFuse);
    v3 diff=pos-rest;
    float strain=smooth(.03f,1.96f,dot(diff,diff));
    v3 tangent=unit(faceN);
    float plate=fabsf(dot(tangent,channel));
    float ore=grain(rest*1.35f);
    float pits=grain(rest*6.151f);
    float iron=ore*.63f+pits*.37f;
    float flare=smooth(.0f,.65f,age)*expf(-.395f*sq(age-1.6f));
    float burr=smooth(loaded-.36f,loaded+.81f,phase);
    float fuse=fmaxf(0.f,frame-680.866f);
    float ignite=smooth(.0f,.29f,fuse);
    float settle=expf(-.063f*fuse);
    float hot=ignite*settle;
    float through=expf(-off*.107f)*smooth(-2.f,.20f,along+1.12f);
    float work=sat(.38f*strain+.48f*bend+.68f*edge);
    float oxidized=(.25f+.53f*work+.22f*iron)*burr;
    float burned=ignite*(1.f-smooth(130.f,470.f,deep+144.f*(iron-.51f)));
    float black=sat((.54f*burned+.84f*through+.45f*bend*bend)*oxidized);
    v3 oxide=color*(.12f+.21f*pits)+v3(.025f,.016f,.013f)*(.38f+.72f*ore);
    color=mix(color,oxide,black);
    // Specular splash from the short contact flash on the nearby folded skin.
    float distance2=dot(q,q);
    float incidence0=(.23f+.77f*plate*plate)*smooth(10.f,13.7f,-rest.y);
    float bounce0=(.67f+.48f*iron)*(.44f+.71f*sat(dot(color,v3(.36f,.59f,.24f))));
    float flash=flare*expf(-distance2*.013f)*incidence0*bounce0/(1.f+.26f*distance2);
    color+=v3(11.9f,6.42f,2.88f)*flash;
    float ring=smooth(.09f,.76f,age)*expf(-.114f*age);
    float wall=smooth(.3f,3.7f,pos.y+14.28f);
    float lip=(.08f+.73f*edge+.41f*bend+.28f*(1.f-plate))*strain;
    float core=sat(.09f+.73f*wall+.68f*lip);
    float flow=expf(-off*.23f)*(1.f-smooth(9.4f,15.f,along));
    // A hot drilling channel is already visible through narrow splits.
    // The full internal source is gated separately by the measured fuze.
    float sideLight=through*(.29f+.27f*strain+.16f*plate)*ring;
    float arc=flow*core*ring*(.69f+.61f*pits)*smooth(.41f,2.4f,age);
    color+=v3(1.38f,.521f,.168f)*sideLight;
    color+=v3(6.91f,1.82f,.42f)*arc*(.33f+1.29f*lip)*(.54f+.81f*pits);
    v3 r=pos-mid;
    float flux=hot/(1.f+.024f*dot(r,r));
    float incidence=.23f+.77f*fabsf(dot(tangent,unit(r)));
    float vent=through*(.041f+.19f*strain+.91f*wall);
    float bounce=(.25f+.75f*incidence)*(.27f+.73f*work);
    float peak=ignite*expf(-.235f*fuse);
    color+=v3(8.13f,2.72f,.789f)*(flux*bounce+peak*vent*(.48f+1.68f*core));
    color+=v3(14.f,7.97f,3.61f)*(peak*vent*lip*wall);
    // Fractured, hot metal cools individually as the pieces continue falling.
    float cooling=ignite*expf(-.027f*fuse)*smooth(.255f,.711f,iron);
    float retained=(1.f-smooth(15.f,62.f,fuse))+.49f*(1.f-smooth(44.f,402.f,deep));
    float molten=cooling*(.42f*burned+.58f*burr)*work*work*fminf(1.f,retained+.16f);
    color+=v3(1.89f,.153f,.013f)*molten*(.09f+.89f*edge+.37f*bend);
    return color;
}
// VECTOR10 END
struct SurfaceResponse10{float4 normalRough,albedoMetal;v3 selfLight;};
DEVICE v3 surface(const Scene& s,const Pass& p,const Pass& light,int x,int y,v3 ray,float z,unsigned id,float stamp=-1.f,SurfaceResponse10* response=nullptr){
    uint4 face=s.tri[id];
    auto a=s.verts[face.x],b=s.verts[face.y],c=s.verts[face.z];
    const Pose& pose=s.poses[s.object[face.x]];
    Triangle tri(s,p,id);
    v3 w=tri.weights(x+.5f,y+.5f);
    v3 uvw=a.p*w.x+b.p*w.y+c.p*w.z;
    v3 edge1=pose.dir(b.p-a.p),edge2=pose.dir(c.p-a.p);
    v3 flat=unit(cross(edge1,edge2));
    v3 normal=unit(pose.dir(a.n*w.x+b.n*w.y+c.n*w.z));
    if(dot(normal,normal)<.5f||fabsf(a.n.x)>100.f||b.n.x<-635.f||c.n.x<-635.f)normal=flat;
    v3 eye=-unit(ray);
    if(dot(normal,eye)<.0f)normal=-normal;
    if(dot(flat,eye)<.0f)flat=-flat;
    if(stamp>=0.f&&(s.object[face.x]<5u?stamp>1895.f:s.object[face.x]>=62u)){
        float influence=smooth(.003f,.14f,1.f-dot(normal,flat));
        normal=unit(mix(normal,flat,.74f*influence));
    }
    v3 P=p.cam.eye+ray*z;
    float mpp=z/p.cam.focal;
    Material m=s.mat[face.w];
    v3 albedo=m.col;
    float micro=1.f,rough=m.rough,metal=m.metal;
    if(m.layer>=0){
        float u=dot(w,v3(a.u,b.u,c.u)),v=dot(w,v3(a.v,b.v,c.v));
        float bu=b.u-a.u,bv=b.v-a.v,cu=c.u-a.u,cv=c.v-a.v;
        float det=bu*cv-bv*cu;
        float area=sqrtf(fmaxf(1e-10f,dot(cross(edge1,edge2),cross(edge1,edge2))));
        float footprint=mpp*sqrtf(fabsf(det)/area)*rsqrtf(fmaxf(.08f,dot(flat,eye)));
        float rho=footprint*float(s.cfg.aw);
        Tile tile=textureRead(s,u,v,int(m.layer),rho);
        v3 painted=linear(from4(tile.a))*m.tint;
        micro=blend(.359f,1.f,tile.a.w);
        rough=fminf(.97f,fmaxf(.15f,tile.b.x*m.rm));
        metal=sat(tile.b.y*m.mm);
        albedo=mix(painted*micro,albedo,.122f);
        // The large external graphite, blued-steel and slate sheets have
        // a worn non-metallic topcoat. The mask remains in plate UVs when
        // a panel separates. Exposed metal shows at the worn edges.
        unsigned turntable=s.object[face.x];
        bool shell=turntable==53u||turntable==56u||turntable==59u||turntable==60u||
                   (turntable>=82u&&turntable<166u&&stamp>=901.f);
        if(stamp>=0.f && shell&&(face.w==28u||face.w==29u||face.w==31u)){
            float coat=smooth(.33f,.92f,micro)*(.68f+.32f*smooth(.14f,.54f,rough));
            float lamina=.45f+.55f*coat;
            rough+=.91f*lamina*fmaxf(.0f,.638f-rough);
            metal*=1.f-.36f*lamina;
            albedo=albedo*(1.f-.126f*lamina);
        }
        if(fabsf(det)>1.e-11f){
            v3 tangent=(edge1*cv-edge2*bv)*(det<0?-1.f:1.f);
            tangent=unit(tangent-normal*dot(tangent,normal));
            v3 bitangent=cross(normal,tangent);
            if(dot(bitangent,(edge2*bu-edge1*cu))*(det<0?-1.f:1.f)<0)bitangent=-bitangent;
            float nx=(tile.b.z*255.f-128.f)/127.f,ny=(tile.b.w*255.f-128.f)/127.f;
            normal=unit(normal+(tangent*nx+bitangent*ny)*m.nm);
        }
    }
    float special=dot(w,v3(a.v,b.v,c.v));
    if(stamp>=0.f && special < -8.97f && m.layer<0.f){
        auto ff=unit(cross(b.p-a.p,c.p-a.p));
        auto q=v3(fabsf(ff.x),fabsf(ff.y),fabsf(ff.z));
        float tu=(q.x>fmaxf(q.y,q.z)?uvw.z:uvw.x)/28.66f;
        float tv=((q.x>fmaxf(q.y,q.z)||q.y<=q.z)?uvw.y:uvw.z)/28.66f;
        auto map=textureRead(s,tu,tv,0,mpp*36.f);
        auto heavy=textureRead(s,tu*1.41f,tv*1.41f,1,mpp*52.4f);
        bool fanPlate=special< -10.5f;
        float panel=sat(-special-(fanPlate?11.f:9.f));
        float small=grain(uvw*2.83f),pit=grain(uvw*.88f);
        float thumb=grain(uvw*v3(.272f,.221f,.713f)),layer0=grain(uvw*v3(.091f,.123f,.113f));
        float baked=dot(w,v3(a.u,b.u,c.u))+(thumb-.5f)*.242f+(pit-.5f)*.194f+(small-.5f)*.142f+(layer0-.5f)*.617f;
        float scorch=smooth(.328f,.69f,baked);
        v3 shell=linear(from4(map.a))*v3(.735f,.72f,.68f)*(.59f+.41f*map.a.w);
        v3 oxide=linear(from4(heavy.a))*v3(.385f,.272f,.199f);
        oxide=mix(oxide,v3(.029f,.024f,.021f),smooth(.525f,.912f,baked));
        v3 shade=mix(shell,oxide,scorch);
        float weld=expf(-fabsf(baked-.631f)*18.5f)*(.23f+.77f*pit);
        shade=mix(shade,v3(.246f,.111f,.048f),weld*.61f);
        float chips=smooth(.63f,.855f,.4f*thumb+.6f*small);
        shade=mix(shade,v3(.288f,.268f,.24f),chips*(.47f+.25f*scorch));
        float damage=fanPlate?smooth(1415.f,1426.f,stamp):smooth(1409.f,1420.f,stamp);
        albedo=mix(albedo,shade,panel*damage);
        rough=blend(rough,.29f*map.b.x+.39f+.19f*scorch,panel*damage);
        metal=blend(metal,.19f+.32f*pit+.41f*chips,damage);
        normal=unit(normal+pose.dir(v3(map.b.z-.5f,map.b.w-.5f,.063f*(small-.5f)))*.21f);
    }
    // BAY-XPBD-FINISH10 BEGIN
    // BW0 XPBD data carries the two physical frame stamps and edge/strain
    // masks below the flat-normal fallback threshold. No actor-index shift.
    if(stamp>=0.f && s.object[face.x]==0u && a.n.x < -1.02e-11f && a.n.x > -1.29e-11f && fabsf(a.n.y)>1.e-11f){
        v3 tags=a.n*w.x+b.n*w.y+c.n*w.z;
        float plate=fminf(stamp,1283.f);
        float age=plate+tags.x*1.e14f;
        float tear=plate-fabsf(tags.y)*1.e14f;
        bool raw=a.n.y<0.f;
        unsigned surface=face.w;
        float vals[3]={a.n.z,b.n.z,c.n.z};
        float mixw[3]={w.x,w.y,w.z};
        float bend=0.f,edge=0.f;
        #pragma unroll
        for(int j=0;j<3;j++){
            unsigned tag=unsigned(vals[j]*1.e16f+.5f);
            bend+=mixw[j]*float(tag>>8);
            edge+=mixw[j]*float(tag&255u);
        }
        bend*=1.f/255.f;edge*=1.f/255.f;
        float u0=a.u-32.f+(b.u-a.u)*w.y+(c.u-a.u)*w.z;
        float v0=a.v-32.f+(b.v-a.v)*w.y+(c.v-a.v)*w.z;
        v3 q=v3(u0,v0,.062f*float(surface));
        if(surface==35u){
            // The ceiling bus opens as this beam takes load.
            float cut=1.f-smooth(.713f,4.729f,age);
            m.emission=m.emission*(.004f+.622f*cut);
            albedo=albedo*(.51f+.49f*cut);
        }else if(surface!=22u && (age>0.f||raw)){
            // UV-space soot and exposed steel follow the measured lattice,
            // including the late reverse angle. Fade only fine unresolved grain.
            float broad=grain(q*6.143f);
            float fine=grain(q*32.8f);
            float flake=grain(q*178.644f);
            float resolved=1.f/(1.f+sq(mpp*8.3f));
            float fibre=.5f+(flake-.5f)*resolved;
            if(raw){
                v3 nick=mix(v3(.092f,.075f,.062f),v3(.589f,.514f,.421f),fibre);
                if(surface==26u)nick=mix(nick,v3(.043f,.038f,.033f),.81f);
                albedo=nick*(.71f+.33f*fine);
                metal=.897f;
                rough=.227f+.454f*smooth(.23f,.718f,fibre);
            }else{
                float stain=.079f+.888f*smooth(.236f,.713f,.77f*broad+.23f*fine);
                float rate=.861f*sat((age-.426f)/14.874f);
                float gap=edge*.765f*smooth(-.183f,1.326f,tear);
                v3 oxide=mix(albedo,v3(.0091f,.0077f,.0069f),stain*rate);
                albedo=mix(oxide,v3(.314f,.306f,.287f),gap);
                rough=sat(rough+bend*.163f*rate+.074f*rate*(fibre-.5f));
            }
        }
    }
    // BAY-XPBD-FINISH10 END
    // S2-XPBD-FINISH10 BEGIN
    // The local coating follows steel even across the departing lid. Decode
    // per vertex before interpolation, never from a folded world position.
    v3 s2Rest10=uvw;
    if(s.object[face.x]>=242u && s.object[face.x]<394u && stamp>1726.75f){
        if(a.n.x>400.f){
            v3 sa=a.n,sb=b.n,sc=c.n;
            v3 ca=s2Cell10(sa),cb=s2Cell10(sb),cc=s2Cell10(sc);
            s2Rest10=(sa-ca*128.f)*w.x+(sb-cb*128.f)*w.y+(sc-cc*128.f)*w.z;
            v3 history=(ca*w.x+cb*w.y+cc*w.z-v3(4.f,0.f,0.f))*(1.f/127.f);
            v3 plate=s2Rest10+from4(centre10[s.object[face.x]-242u]);
            float age=stamp-1726.75f;
            float grainA=grain(plate*.139f);
            float stain=grain(plate*.314f+v3(grainA,grainA,-grainA)*.66f);
            float flake=grain(plate*1.07f);
            float microGrain=grain(plate*3.79f);
            float grit=.5f+(microGrain-.5f)/(1.f+sq(mpp*2.7f));
            float oxide=.39f*grainA+.33f*stain+.19f*flake+.09f*grit;
            float edge=sat(history.x);
            float bend=sat(history.y);
            float pull=sat(history.z);
            float delay=1.97f*grainA+.67f*(1.f-pull);
            float heat=smooth(.04f,4.87f,age-delay);
            float cook=smooth(1.02f,7.36f,age-delay);
            bool facePaint=face.w==24u||face.w==40u||face.w==13u;
            bool seam=face.w==32u||face.w==18u||face.w==26u;
            float bare=smooth(.74f,.99f,edge+.31f*(grit-.5f));
            float pitting=.37f*flake+.26f*stain+.19f*microGrain+.18f*grainA;
            float score=oxide+.19f*edge+.124f*bend+.118f*pull+.076f*(1.f-smooth(7.f,15.f,plate.z));
            // The fourth leak on the rotating bearing occurs at +0.321 s.
            // Soot rises onto this cheek only after that actual release.
            v3 jet=plate-v3(3.1016f,-38.3046f,2.515f);
            jet.x-=jet.z*.39f;
            score+=.191f*expf(-dot(jet,jet)*.00452f)*smooth(4.704f,8.35f,age);
            float charDepth=smooth(.475f,.789f,score);
            float chips=smooth(.544f,.79f,pitting+.13f*edge+.083f*bend);
            v3 carbon=mix(v3(.071f,.054f,.042f),v3(.009f,.0095f,.010f),smooth(.306f,.68f,pitting));
            v3 steel=mix(v3(.091f,.081f,.074f),v3(.465f,.439f,.41f),grit);
            float reveal=seam?.51f+.49f*grit:chips*(.36f+.38f*bend+.33f*bare);
            float mark=facePaint?.15f+.828f*charDepth:.61f+.33f*charDepth;
            v3 coat=mix(albedo*(.66f-.21f*charDepth),carbon,mark);
            coat=mix(coat,steel,sat(reveal));
            albedo=mix(albedo,coat,heat);
            rough=rough+(sat(.49f+.39f*charDepth-.48f*reveal+.12f*(grit-.5f))-rough)*heat;
            metal=metal+(sat(.46f-.32f*charDepth+.72f*reveal)-metal)*heat;
            float temper=heat*(1.f-.38f*cook)*expf(-.073f*fmaxf(0.f,age-8.6f));
            float spark=smooth(.52f,.724f,.51f*flake+.26f*stain+.23f*grit+.18f*bend);
            float rind=(seam?.84f:.31f*bare*bare)*(spark+.077f)*(.18f+.71f*pull+.32f*bend);
            m.emission+=v3(1.74f,.197f,.024f)*(rind*temper);
        }
    }
    // S2-XPBD-FINISH10 END
    // Z-PLATING. Two afterbursts deform individual hull panels. The
    // displaced UV patches carry a packed rest position in their normals.
    if(stamp>=1726.f && (s.object[face.x]==0u||s.object[face.x]==4u)){
        bool side=s.object[face.x]==4u;
        bool peel=a.n.x<-635.f && b.n.x<-635.f && c.n.x<-635.f;
        v3 restN=a.n*w.x+b.n*w.y+c.n*w.z;
        v3 plate=peel?v3(restN.y,restN.z,-768.f-restN.x):uvw-v3(-231.f,-158.f,68.16f);
        float age=stamp-(peel?(side?1751.f:1738.f):1726.32f);
        float reach=peel?(side?31.f:29.f):81.f;
        v3 pos=plate*v3(.88f,1.04f,1.79f);
        if(age>0.f && (!side||peel) && dot(pos,pos)<reach*reach){
            float dust=grain(plate*.208f);
            float pore=grain(plate*1.126f);
            float chip=grain(plate*5.77f);
            float seed=.45f*dust+.34f*pore+.21f*chip;
            float radius=sqrtf(dot(pos,pos));
            float radial=radius/reach;
            float blastRadius=radial+(seed-.51f)*.49f;
            float front=smooth(.03f,2.51f,age-3.63f*radial);
            float dark=front*(1.f-smooth(.45f,.99f,blastRadius))*(1.f-smooth(.76f,1.f,radial));
            float flash=front*expf(-.073f*age);
            float hotFace=(1.f-smooth(.12f,.64f,blastRadius))*smooth(.396f,.71f,seed);
            v3 soot=mix(v3(.018f,.014f,.012f),v3(.067f,.059f,.051f),seed);
            float buckle=peel?smooth(1.09f,6.45f,uvw.z-68.f-plate.z):0.f;
            float scrape=grain(plate*v3(.97f,8.17f,4.36f)+v3(.68f,.68f,.68f)*seed);
            float scoria=grain(plate*3.86f)*.49f+.24f*scrape+.27f*pore;
            float charDepth=dark*(peel?.97f:.74f);
            float annealed=dark*smooth(.417f,.763f,scoria);
            if(peel){
                // Local shearing removes paint on the folded lips. Keep
                // highlights on the creases and no permanent orange light.
                float abrasion=smooth(.61f,.84f,scoria+.07f*scrape);
                float naked=front*smooth(.12f,.63f,buckle+.19f*scrape)*(.81f+.12f*pore);
                charDepth=fmaxf(charDepth,naked);
                float smelt=(.41f+.43f*pore+.11f*scrape);
                soot=mix(soot*.6f,v3(.36f,.333f,.31f),abrasion*smelt);
                float hot=smooth(.44f,.811f,.31f*dust+.27f*pore+.42f*scoria+.041f*buckle);
                hotFace*=.24f+.76f*hot;
                hotFace+=.26f*hot*dark*expf(-.066f*age);
                flash*=.72f;
            }
            v3 steel=mix(soot,albedo*.54f+v3(.041f,.041f,.041f),(peel?.42f:1.f)*smooth(.59f,.78f,pore));
            albedo=mix(albedo,steel,charDepth);
            rough=rough+(.81f-.21f*chip-.31f*annealed-rough)*charDepth;
            metal=metal+(.116f+.37f*chip+.35f*annealed-metal)*charDepth;
            m.emission+=v3(2.94f,.192f,.012f)*((peel?.82f:.49f)*flash*hotFace);
        }
    }
    // Z-PLATING END

    // RAIL-WEAR10. Decode each vertex before interpolation: the spare
    // normal lanes hold the rest coordinate, bare edge, bend and release time.
    v3 railIncandescence=v3(0.f);
    if( s.object[face.x]>=82u && s.object[face.x]<166u && stamp>=901.f && a.n.x>1800.f){
        v3 rA=a.n,rB=b.n,rC=c.n;
        v3 cell=v3(512.f,256.f,128.f);
        v3 ra=v3(floorf(rA.x/cell.x+.5f),floorf(rA.y/cell.y+.5f),floorf(rA.z/cell.z+.5f)),rb=v3(floorf(rB.x/cell.x+.5f),floorf(rB.y/cell.y+.5f),floorf(rB.z/cell.z+.5f)),rc=v3(floorf(rC.x/cell.x+.5f),floorf(rC.y/cell.y+.5f),floorf(rC.z/cell.z+.5f));
        v3 data=ra*w.x+rb*w.y+rc*w.z;
        v3 plate=(rA-cell*ra)*w.x+(rB-cell*rb)*w.y+(rC-cell*rc)*w.z+v3(480.f,0.f,96.f);
        float edge=sat((data.x-4.f)/63.f);
        float bend=sat(data.y/63.f);
        float life=stamp-(900.f+data.z*.20f);
        v3 site=plate-v3(414.29f,57.64f,78.2f);
        v3 route=plate-v3(444.f,0.f,92.f);
        float chamber=expf(-dot(route,route)*.000357f);
        float cutThrough=expf(-dot(site,site)*.00173f);
        float impulse=.91f*chamber+.83f*cutThrough;
        float fleck=grain(plate*.865f);
        float shell=grain(plate*.156f);
        float chips=grain(plate*2.355f);
        float film=(.44f*shell+.33f*fleck+.23f*chips);
        float pits=film+.16f*bend+.18f*edge;
        float press=smooth(.03f,5.9f,life);
        float bloom=smooth(.026f,2.1f,life);
        float soot=smooth(.27f,.85f,.48f*impulse+.39f*bend+.43f*edge+.50f*film);
        float lip=smooth(.314f,.948f,.856f*edge+.39f*bend+.17f*(chips-.5f));
        float peel=smooth(.63f,.86f,pits+.021f*shell)*(.21f+.46f*lip);
        float grit=.5f+(chips-.5f)/(1.f+sq(mpp*2.1f));
        v3 oxide=mix(v3(.047f,.041f,.039f),v3(.0051f,.0057f,.0062f),smooth(.294f,.679f,film));
        v3 blade=mix(v3(.076f,.068f,.061f),v3(.537f,.47f,.373f),grit);
        v3 coat=mix(oxide,blade,peel);
        float mask=press*sat(.89f*soot+.17f*bend+.22f*cutThrough);
        albedo=mix(albedo,coat,mask);
        rough=rough+(.616f+.24f*soot-.423f*peel-rough)*mask;
        metal=metal+(.34f+.64f*peel-metal)*mask;
        // A thin torn edge radiates first. The web stays warm in the soot.
        float split=lip*smooth(.418f,.742f,film+.12f*bend);
        float hot=(.85f*split+.42f*cutThrough+.052f*bend)*(.286f+1.037f*impulse);
        hot*=1.f-.936f*smooth(493.f,548.f,plate.x);
        float localAge=fmaxf(0.f,life-2.f*shell);
        float glow=hot*bloom*expf(-localAge*(.039f+.061f*(1.f-grit)));
        railIncandescence=v3(4.361f,.317f,.041f)*glow
                +v3(1.63f,.851f,.193f)*glow*glow*expf(-localAge*.119f);
        if((s.object[face.x]==82u || s.object[face.x]==83u) && stamp>=946.6f){
            bool left=s.object[face.x]==82u;
            v3 shoe=plate-(left?v3(501.86f,-1.58f,82.f):v3(499.2f,16.39f,81.91f));
            v3 stop=plate-(left?v3(637.06f,14.81f,100.99f):v3(537.31f,21.33f,85.86f));
            float splitAge=stamp-(left?952.704f:961.444f);
            float contactAge=stamp-(left?946.667f:964.593f);
            float scrape=expf(-.066f*dot(shoe,shoe))*smooth(0.f,.283f,splitAge);
            float blip=expf(-.18f*dot(stop,stop))*smooth(0.f,.161f,contactAge);
            float friction=scrape*expf(-.245f*fmaxf(0.f,splitAge))+blip*expf(-.382f*fmaxf(0.f,contactAge));
            railIncandescence+=v3(5.465f,.87f,.089f)*friction*(.151f+.943f*grit);
            albedo=mix(albedo,blade,.731f*sat(scrape+blip));
        }
    }
    // A scrape is laid down on fixed ship coordinates, at measured support
    // points. Finite release times prevent marks ahead of the sliding edge.
    if( s.object[face.x]==5u && stamp>952.7f && uvw.x>341.f && uvw.y<0.f){
        v3 point=uvw;
        float residual=99.f;
        float elapsed=-20.f;
        if(point.z>31.f && point.x<490.f){
            {
                v3 rel=point-v3(379.7100f,-114.6800f,43.7700f), axis=v3(-9.0900f,-0.2100f,-0.0100f);
                float h=sat(dot(rel,axis)*0.0120959499f);
                float age=stamp-(952.7040f+h*4.5920f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.55249f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                v3 rel=point-v3(370.6200f,-114.8900f,43.7600f), axis=v3(-6.6900f,1.3400f,0.5300f);
                float h=sat(dot(rel,axis)*0.0213526475f);
                float age=stamp-(957.2960f+h*3.7410f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.65359f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                v3 rel=point-v3(363.9300f,-113.5500f,44.2900f), axis=v3(-0.6900f,7.7600f,0.9600f);
                float h=sat(dot(rel,axis)*0.0162297351f);
                float age=stamp-(961.0370f+h*1.1480f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.84746f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                v3 rel=point-v3(447.5200f,-63.7700f,55.5300f), axis=v3(0.0700f,-1.9200f,0.0000f);
                float h=sat(dot(rel,axis)*0.2709072684f);
                float age=stamp-(961.4440f+h*2.3710f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.72993f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                v3 rel=point-v3(464.7900f,-31.9300f,56.0400f), axis=v3(2.6900f,6.1200f,0.1200f);
                float h=sat(dot(rel,axis)*0.0223689126f);
                float age=stamp-(964.5930f+h*0.7770f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.81301f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
        }else if(point.z< -15.f && point.x>540.f && stamp>=1806.83f){
            {
                v3 rel=point-v3(593.0700f,-126.0500f,-33.8500f), axis=v3(-9.6500f,-1.1000f,4.7900f);
                float h=sat(dot(rel,axis)*0.0085268502f);
                float age=stamp-(1806.9330f+h*0.3670f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.45662f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                v3 rel=point-v3(574.5300f,-131.3500f,-41.3700f), axis=v3(-2.3200f,-0.5100f,0.1000f);
                float h=sat(dot(rel,axis)*0.1769128704f);
                float age=stamp-(1807.8120f+h*0.0880f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.34247f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                v3 rel=point-v3(661.6400f,-102.5700f,-25.7500f), axis=v3(-12.6500f,-4.0100f,-5.0000f);
                float h=sat(dot(rel,axis)*0.0049725861f);
                float age=stamp-(1817.0000f+h*1.6000f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.46948f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                v3 rel=point-v3(692.4000f,-66.7000f,-62.4900f), axis=v3(-9.1400f,3.9100f,-2.9700f);
                float h=sat(dot(rel,axis)*0.0092894845f);
                float age=stamp-(1816.8000f+h*1.0000f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.44248f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                v3 rel=point-v3(736.1600f,-62.9200f,-56.8400f), axis=v3(-3.1500f,-0.1200f,-1.0900f);
                float h=sat(dot(rel,axis)*0.0898876404f);
                float age=stamp-(1813.0670f+h*0.2330f);
                v3 tangent=rel-axis*h;
                float dst=sqrtf(dot(tangent,tangent))*0.67568f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
        }
        if(residual<2.8f && elapsed>0.f){
            float grainA=grain(point*2.07f);
            float ash=grain(point*.52f);
            float ri=residual+.49f*(grainA-.5f)+.22f*(ash-.5f);
            float load=smooth(0.f,.226f,elapsed);
            float carve=1.f-smooth(.242f,1.112f,ri);
            float gap=1.f-smooth(.043f,.627f,ri);
            float burnt=(1.f-smooth(.54f,1.96f,ri))*load;
            v3 bruise=mix(v3(.011f,.008f,.009f),v3(.363f,.296f,.213f),gap*(.57f+.49f*grainA));
            albedo=mix(albedo,bruise,burnt);
            rough=rough+(.85f-.58f*carve-rough)*burnt;
            metal=metal+(.19f+.74f*gap-metal)*burnt;
            float cooling=expf(-elapsed*.228f);
            railIncandescence=v3(6.11f,.691f,.058f)*gap*cooling*load*(.53f+.604f*ash)
                +v3(.64f,.074f,.013f)*burnt*expf(-.0606f*elapsed)*carve;
        }
    }
    // RAIL-WEAR10 END

    // Detached Cannon and Prism profiles. Read only the existing static UVs.
    if(stamp>=0.f && stamp>=1900.f && s.object[face.x]>=327u && s.object[face.x]<=585u){
        const unsigned rollMask[9]={0xdcfa0315u,0x418020acu,0x00000007u,0x14a1a000u,0x907c9821u,0x480200e0u,0x02803001u,0x00000000u,0x00000004u};
        unsigned rib=s.object[face.x]-327u;
        if((rollMask[rib>>5u]&(1u<<(rib&31u)))!=0u){
            float weather=smooth(1900.f,1946.f,stamp);
            v3 railUV=v3(dot(w,v3(a.u,b.u,c.u)),special,float(rib)*.081f);
            float ash=grain(railUV*v3(6.7f,9.3f,4.7f));
            float heat=grain(railUV*v3(15.7f,8.1f,11.3f));
            float peel=grain(railUV*v3(51.5f,42.1f,13.2f));
            float crust=smooth(.309f,.687f,.63f*ash+.42f*heat+.12f*(peel-.5f));
            float scab=smooth(.623f,.842f,.67f*peel+.33f*heat);
            v3 burn=mix(v3(.115f,.071f,.043f),v3(.019f,.017f,.016f),crust);
            v3 film=mix(albedo*(.51f-.32f*crust),burn,.55f+.31f*crust);
            film=mix(film,v3(.296f,.243f,.184f),.51f*scab);
            albedo=mix(albedo,film,weather);
            rough=blend(rough,.54f+.31f*crust-.206f*scab,weather);
            metal=blend(metal,.47f-.26f*crust+.32f*scab,weather);
            m.emission=m.emission*(1.f-.96f*weather);
        }
    }
    // The survivor carries the same two-tone recognition tape on its wings and rudders.
    if(stamp>=0.f && s.object[face.x]==22u&&face.w>=75u&&face.w<=81u){
        bool fin=face.w>=79u;
        float d=(fin?uvw.z:fabsf(uvw.y))+(fin?.28f:.17f)*(uvw.x+6.3f);
        float lo=fin?1.68f:6.29f,hi=fin?3.47f:8.13f;
        float wlo=fin?3.63f:8.32f,whi=fin?4.257f:8.93f;
        float a=fminf(.18f,fmaxf(.013f,.42f*mpp));
        float red=smooth(lo-a,lo+a,d)*(1.f-smooth(hi-a,hi+a,d));
        float white=smooth(wlo-a,wlo+a,d)*(1.f-smooth(whi-a,whi+a,d));
        albedo=mix(albedo,v3(.781f,.024f,.013f),.87f*red);
        albedo=mix(albedo,v3(.893f,.906f,.877f),.87f*white);
        metal=blend(metal,.136f,fmaxf(red,white));
    }
    // IGNITER10: on f1104 the physical liners move from the intact Kite
    // to the Ljet and Rjet rigid bodies. Each keeps its own heat history.
    if(stamp>=1017.5f && stamp<1282.5f){
        unsigned sleeve=s.object[face.x];
        bool intact=sleeve==20u&&uvw.x<-9.30f;
        bool torn=sleeve==3189u||sleeve==3197u;
        if(intact||torn){
            bool right=intact?uvw.y<0.f:sleeve==3197u;
            float v=intact?fabsf(uvw.y)-1.725f:uvw.x-(right?.035f:-.012f);
            float h=intact?uvw.z-.096f:uvw.z-(right?-.006f:-.072f);
            float r=sqrtf(v*v+h*h);
            if(r<1.026f&&(intact||uvw.y>.55f)){
                float t=stamp,off=t-(right?9.55f:0.f);
                float idle=smooth(1028.f,1048.f,t);
                float fuel=smooth(1046.f,1060.f,t);
                float heat=(.62f+.38f*idle+1.11f*fuel)*(1.f-smooth(1112.f,1134.f,off));
                float coal=.115f*expf(-.094f*fmaxf(0.f,off-1131.f));
                float ember=heat+coal;
                // Keep the star, thin igniter ring and drilled, copper throat distinct.
                bool ring=face.w==(intact?62u:97u);
                bool spoke=face.w==(intact?19u:105u);
                bool core=face.w==(intact?63u:93u);
                if(ring||spoke||core){
                    v3 base=core?v3(8.f,2.77f,1.08f):
                                (spoke?v3(4.42f,1.04f,.37f):v3(4.64f,.735f,.299f));
                    m.emission=base*ember;
                    albedo*=.09f+.29f*sat(heat);
                }else if(face.w==(intact?59u:89u)||face.w==(intact?14u:119u)){
                    float inner=smooth(.53f,.67f,r)*(1.f-smooth(.734f,.775f,r));
                    float cup=1.f-smooth(.268f,.38f,r);
                    m.emission+=v3(.379f,.022f,.001f)*(cup*ember*(.51f+.49f*idle));
                    albedo*=1.f-.47f*cup;
                    float mottled=.61f+.49f*grain(uvw*16.1f);
                    float axial=intact?(-uvw.x-9.5f):(uvw.y-(right?.83f:1.f));
                    float lip=.41f+.56f*smooth(-.043f,.59f,axial);
                    m.emission+=v3(.539f,.043f,.002f)*(ember*inner*mottled*lip);
                }else if(face.w==(intact?58u:92u)){
                    float strut=expf(-4.27f*fabsf(r-.31f))*(.44f+.61f*grain(uvw*16.5f));
                    m.emission+=v3(1.34f,.134f,.016f)*(strut*ember*(.13f+.87f*idle));
                }else if(face.w==(intact?18u:117u)||face.w==(intact?20u:102u)){
                    // Bounce from the hot liner catches only the inner bevel
                    // on each of the 22 separate steel nozzle leaves.
                    float axial=intact?(-uvw.x-9.59f):(uvw.y-(right?.82f:1.f));
                    float faceHot=smooth(.383f,.497f,axial)*(1.f-smooth(.994f,1.023f,r));
                    m.emission+=v3(.553f,.206f,.043f)*(faceHot*heat*(.014f+.529f*fuel)*(.58f+.68f*grain(uvw*9.39f)));
                }
            }
        }
    }
    // Warm lamps, powered instruments and exhaust cores decay on distinct clocks.
    if(stamp>=0.f && s.object[face.x]<5u && stamp>=1798.f){
        float x=uvw.x,frame=stamp;
        float section=fabsf(x+201.f)-fmaxf(0.f,x-329.f)*.51f;
        float t=frame-(1804.f+.0617f*section);
        float cutoff=1.f-smooth(-1.7f,3.8f,t);
        cutoff*=1.f-.78f*smooth(-5.4f,-3.3f,t)*(1.f-smooth(-3.2f,-1.7f,t));
        if((s.object[face.x]==3u||s.object[face.x]==4u)&&face.w>=62u&&face.w<=64u){
            float after=frame-(s.object[face.x]==3u?1831.f:1833.f);
            float overt=fmaxf(0.f,after);
            float current=1.f-smooth(-2.2f,4.6f,after);
            float heat=(1.f-current)*.238f*expf(-overt*.054f);
            v3 emission=m.emission;
            v3 residual=emission*v3(1.f,.31f,.067f);
            m.emission=(emission*current+residual*heat)*smooth(-2.f,4.f,P.z);
            albedo=mix(albedo,v3(.034f,.025f,.02f),.88f*(1.f-current));
        }else m.emission=m.emission*cutoff;
    }
    if(vmax(m.emission)<.05f){
        float mask=grain(uvw*.076f);
        float run=grain(uvw*v3(.83f,.83f,.043f));
        float grit=grain(uvw*3.9f);
        float oxide=smooth(.41f,.84f,mask+.19f*run-.075f);
        albedo=albedo*(.834f+.164f*mask+.147f*run+(grit-.5f)*.139f/(1.f+sq(mpp*1.73f)));
        albedo=mix(albedo,albedo*v3(1.09f,.87f,.731f),oxide*.37f);
        rough=fminf(.96f,rough+.069f*(run-.52f)+.041f*oxide);
    }
    v3 n=normal;
    if(response)*response={with4(n,rough),with4(albedo,metal),m.emission};
    float ao=occlusion(p,P,n,x,y,z,mpp);
    float nv=fmaxf(.03f,dot(n,eye)),nl=sat(dot(n,s.sun.d));
    float a2=sq(rough*rough);
    v3 half=unit(s.sun.d+eye);
    float nh=sat(dot(n,half)),vh=sat(dot(eye,half));
    v3 base=mix(v3(.04f),albedo,metal);
    v3 fresnel=mix(base,v3(1.f),pow5(1.f-vh));
    float d=a2/(PI*sq(1.f+(a2-1.f)*nh*nh)+1.e-7f);
    float g=.5f/fmaxf(1.e-5f,nl*sqrtf(nv*nv*(1-a2)+a2)+nv*sqrtf(nl*nl*(1-a2)+a2));
    v3 diff=albedo*((1-metal)/PI)*(v3(1.f)-fresnel);
    float shadow=nl>0?lighting(light,P,flat,nl):0;
    v3 direct=(diff+fresnel*(g*d))*s.sun.color*(s.sun.power*nl*shadow);
    v3 refl=n*(2.f*nv)-eye;
    float pv=pow5(1.f-nv);
    v3 fre=mix(base,v3(fmaxf(.13f,1-rough)),pv);
    v3 diffuseLight=s.sun.ambient*(1.12f+.63f*n.z);
    v3 localEnv=clamp3(env(s,refl),.009f,2.7f);
    v3 reflection=mix(localEnv,s.sun.ambient,sat(rough*1.1f))*(.49f+.39f*(1.f-rough));
    v3 ambient=albedo*((1.f-metal)*.94f)*diffuseLight+fre*reflection*(.69f+.31f*micro);
    v3 color=ambient*ao+direct*(.74f+.26f*ao)+m.emission;
    color+=railIncandescence;
    // The hoist vents through the bearing well. Scorch travels on local
    // steel and stays behind as the vessel moves; no screen-aligned mark.
    if((s.object[face.x]==51u||s.object[face.x]==5u) && stamp>900.59f){
        v3 site=uvw-v3(444.f,0.f,61.f);
        if(dot(site,site)<14641.f && site.z>-13.f){
            float heatAge=stamp-900.59f;
            float soot=grain(site*.197f)*.65f+.35f*grain(site*1.17f);
            float vent=sqrtf(sq(site.x)+sq(site.y))+16.f*(soot-.5f);
            float nearIn=sqrtf(sq(site.x+29.71f)+sq(site.y-57.64f));
            float flash=smooth(.03f,5.1f,heatAge);
            float lag=smooth(5.6f,12.5f,heatAge);
            float cinder=1.f-smooth(16.f,46.f,nearIn+14.f*(soot-.5f));
            float ash=fmaxf(cinder*flash,(1.f-smooth(52.f,87.f,vent))*lag);
            color=mix(color,color*.224f+v3(.025f,.016f,.013f)*soot,ash*.94f);
            float ember=expf(-fabsf(vent-28.f)*.19f)*lag+.427f*cinder*flash;
            color+=v3(1.14f,.104f,.011f)*(ember*expf(-heatAge*.031f)*smooth(.41f,.84f,soot));
        }
    }
    if(s.object[face.x]==48u && stamp>461.85f && stamp<483.f){
        float age=stamp-462.f+uvw.x*(2.70f/73.65f);
        float fleck=grain(uvw*2.39f);
        color+=v3(2.93f,.52f,.054f)*(smooth(-.31f,.04f,age)*expf(-fmaxf(0.f,age)*.289f)*smooth(.35f,.83f,fleck));
    }
    if(stamp>=1724.f && s.object[face.x]>=242u && s.object[face.x]<394u)color=metalHeat10(s.object[face.x],s2Rest10,color,stamp);
    if(stamp>=0.f && s.object[face.x]>=14u && s.object[face.x]<=16u && fabsf(a.n.x)>100.f){
        color=vectorLight10(color,a.n,b.n,c.n,w,cross(b.p-a.p,c.p-a.p),uvw,stamp);
    }else if(stamp>=672.0505f && stamp<=745.f && s.object[face.x]==16u){
        v3 v=uvw-v3(10.43292f,-14.20850f,.16817f),p0=uvw*1.93f;
        float age=stamp-672.0505f;
        float r0=grain(p0*1.52f)*.58f+grain(p0*.79f)*.74f-.652f;
        float a=atan2f(v.z,v.x);
        float rip=powf(.5f+.5f*cosf(17.f*a+sinf(7.f*a)*2.8f+1.4f*r0),7.f);
        float r=sqrtf(sq(v.x*.89f)+sq(v.y)+sq(v.z))+.611f*r0+.18f*sinf(5.f*a+.6f)+.102f*cosf(11.f*a)-rip*.487f;
        float ds=r-(.77f+.672f*smooth(.04f,1.58f,age)+.215f*smooth(4.f,10.f,age));
        float hot=expf(-fabsf(ds)*5.31f);
        float scorch=1.f-smooth(-.4f,1.87f,ds+.47f*r0);
        float cut=1.f-smooth(-.26f,.11f,ds);
        float heat=(.781f+.218f*grain(p0*.9f+v3(age*.283f)))*(1.f-smooth(12.f,48.f,age));
        color=mix(color,v3(.052f,.031f,.023f),scorch*.97f);
        color=mix(color,v3(.017f,.004f,.002f),cut);
        color+=v3(.72f,.687f,.65f)*(expf(-fabsf(ds-.34f)*6.31f)*(1.f-.86f*rip)*sat(.6f+r0));
        color+=v3(2.91f,.236f,.015f)*((hot+.106f*scorch)*heat*(.61f+.33f*cosf(7.f*a)+.19f*r0));
        color+=v3(1,.43f,.077f)*(expf(-r*r/7.7f)*(2.84f*expf(-age*1.93f)+.268f*smooth(6.f,10.f,age)));
    }
    float fog=sat((z-s.sun.mist)/s.sun.range)*s.sun.haze;
    return mix(color,v3(.326f,.416f,.531f),fog);
}
// True volume integration against the actual opaque depth. The angle to the
// nozzle axis changes the sampled length, from side-on wisps to hot cores.
// True ray intersections with the recessed 24-sector plasma injectors.
// Each lip is an annular solid, with front, back and cylindrical side
// surfaces. Apparent width is filtered in world space at grazing angles.
DEVICE float rim10(v3 orig,v3 ray,v3 d,v3 u,float radius,float limit,float focal){
    float a=dot(orig,d)/radius,b=dot(ray,d);
    if(b>-.014f||a<-.11f)return 0.f;
    v3 v=cross(u,d);
    v3 oo=orig/radius-d*a,dd=ray-d*b;
    float radial=fmaxf(dot(dd,dd),.0000001f);
    float t=-dot(oo,dd)/radial;
    v3 nearest=oo+dd*t;
    float low=dot(nearest,nearest);
    if(low>1.15f)return 0.f;
    float hit=0.f;
    for(int k=0;k<3;++k){
        float large=k==0?.94f:k==1?.537f:.97f;
        float small=k==0?.803f:k==1?.51f:.956f;
        float front=k==0?-.024f:k==1?-.044f:.019f;
        float rear=k==0?-.074f:k==1?-.067f:-.005f;
        float side=sqrtf(fmaxf(0.f,(large*large-low)/radial));
        float near=(front-a)/b,far=(rear-a)/b;
        float reach=limit/radius;
        float start=fmaxf(near,t-side),stop=fminf(fminf(t+side,far),reach+.002f);
        float px=fminf(.16f,fmaxf(.0015f,near/focal));
        if(near>reach+.004f||near<0.f||start>stop+px||low>large*large+.85f*px)continue;
        v3 x=oo+dd*start,y=oo+dd*stop;
        float r=fmaxf(sqrtf(dot(x,x)),sqrtf(dot(y,y)));
        float gap=fminf(large-r,r-small);
        if(gap<-px*1.35f&&stop-start<0.f)continue;
        float strength=smooth(-.68f*px,.61f*px,r-small);
        float edge=fminf(sqrtf(dot(oo+dd*near,oo+dd*near)),sqrtf(dot(oo+dd*far,oo+dd*far)));
        if(start>near+.00003f&&start<=stop)edge=fminf(edge,.5f*(large+small));
        strength*=1.f-smooth(large-.55f*px,large+.61f*px,edge);
        strength*=fminf(1.f,(large-small)/px);
        if(k!=2){
            float phi=atan2f(dot(x,v),dot(x,u))+6.2831853f;
            float cell=phi*(24.f/6.2831853f);
            float local=cell-floorf(cell);
            float aperture=smooth(.027f,.061f,local)*(1.f-smooth(k?.817f:.914f,k?.882f:.969f,local));
            if(k==1&&int(cell)%3==1)aperture=0.f;
            strength*=blend(aperture,k==1?.531f:.871f,smooth(.028f,.127f,px));
        }
        hit=fmaxf(hit,strength*(k==0?1.f:k==1?.81f:.61f));
    }
    return hit;
}
// IGNITER10. A local volume in the moving frame of each F0 compressor.
// +q.x is up, +q.y is starboard in the original bay and q.z is travel.
// Distance is in physical metres. Use solver time through the 5x overcrank.
DEVICE v3 igniter10(v3 q,v3 dq,int taps,float stride,float rad,float gain,int j,float source,float &sm){
    float side=j==68?-1.f:1.f,seed=j==68?98.9246f:107.6598f;
    float age=source-(j==68?102.05f:103.96f);
    float stalled=smooth(-1.12f,1.69f,age);
    float turn=stalled*(-4.72f+.57f*sinf(2.94f*age+side));
    float peel=stalled*(1.68f+.46f*cosf(3.43f*age+side));
    float pitch=31.6f+1.91f*cosf(.475f*source+seed)+3.31f*(gain-.77f);
    // A conservative chord bound follows the bent core. Keep a sample
    // interval no larger than the local cylinder instead of tracing the
    // entire enlarged pressure envelope at a coarse fixed spacing.
    if(stalled>0.f){
        v3 a=q-dq*.5f,b=a+dq*float(taps);
        v3 u=v3(a.x-a.z*a.z*peel,a.y-a.z*a.z*turn,0.f);
        v3 v=v3(b.x-b.z*b.z*peel,b.y-b.z*b.z*turn,0.f)-u;
        float denom=fmaxf(1.e-10f,dot(v,v));
        float nearT=-dot(u,v)/denom;
        v3 nearest=u+v*nearT;
        float radius=2.91f+.25f*sqrtf(peel*peel+turn*turn)*(b.z-a.z)*(b.z-a.z);
        float disc=radius*radius-dot(nearest,nearest);
        if(disc<=0.f)return v3(0.f);
        float extent=sqrtf(disc/denom);
        float l=fmaxf(0.f,nearT-extent),r=fminf(1.f,nearT+extent);
        if(l>=r)return v3(0.f);
        q=a+dq*(l*float(taps));
        dq*=r-l;
        stride*=r-l;
        q=q+dq*.5f;
    }
    // Oversample the compressed cells for very long, near-axial paths.
    if(stride>.255f*rad&&taps<64){
        q=q-.25f*dq;
        dq*=.5f;
        stride*=.5f;
        taps*=2;
    }
    v3 light=v3(0.f);
    float depth=0.f;
    #pragma unroll 1
    for(int k=0;k<taps;k++,q+=dq){
        float z=sat(q.z);
        float x=q.y-z*z*turn;
        float y=q.x-z*z*peel;
        if(x*x+y*y>8.41f)continue;
        v3 v=v3(x+seed,y-.376f*seed,.03681f*source-z);
        float shear=grain(v*v3(2.33f,2.14f,7.88f))-.5f;
        float grain0=grain(v*v3(6.32f,6.17f,18.86f))-.5f;
        x+=shear*(.192f+1.51f*z);
        y+=grain0*.41f;
        float cell=cosf(powf(z,.911f)*pitch)*(1.f-.909f*smooth(.103f,.89f,z));
        float r=sqrtf(x*x+y*y)/fmaxf(.4f,1.017f+.686f*z+.247f*cell+.726f*shear);
        if(r>=1.287f)continue;
        float edge=powf(sat((1.287f-r)/1.218f),1.41f);
        float comp=.089f+2.552f*sat((.714f-cell)/1.627f);
        float core=(1.f-.837f*sat((r-.173f)/.741f))*(.234f+1.49f*sat(.49f+1.86f*grain0));
        float tail=powf(sat((.992f-z)/.972f),1.591f);
        float loss=1.f+stalled*(-.956f+1.285f*smooth(-.183f,.162f,shear));
        float pilot=5.1f*expf(-z*21.4f-r*r*6.41f)*(1.f+.68f*grain0);
        float burn=((comp*core+.348f)*edge*tail+pilot)*gain*loss;
        v3 amber=mix(v3(1.f,.548f,.189f),v3(1.f,.132f,.022f),smooth(.007f,.167f,z));
        v3 hot=mix(v3(1.f,.748f,.383f),v3(1.f,.321f,.132f),smooth(.008f,.253f,z));
        hot=mix(hot,v3(.362f,.436f,.772f),smooth(.465f,.684f,z));
        v3 hue=mix(amber,hot,sat(.91f*core));
        hue=mix(hue,v3(.107f,.233f,.671f),.783f*sat((r-.434f)/.54f));
        float mass=burn*stride;
        light+=hue*(mass*expf(-depth));
        depth+=mass*.082f;
    }
    // A nozzle-space column density also drives the optional heat optics.
    sm=depth/fmaxf(1.e-6f,.082f*gain*rad);
    return light*3.08f;
}
DEVICE v3 volume(const Scene& s,jetflow::Field flow,v3 eye,v3 ray,float limit,v3 background,int taps,uint4 lanes,float focal,float source=-1.f,const View* deflect=nullptr,float seconds=0.f,float2* bend=nullptr,float* front=nullptr){
    v3 glow;
    float cover=0;
    if(source>100.92f&&source<108.11f&&s.cfg.ne>68)lanes.z|=24u;
    for(int group=0;group<4;++group){
      unsigned live=group==0?lanes.x:group==1?lanes.y:group==2?lanes.z:lanes.w;
      while(live){
        int j=group*32+__ffs(live)-1;
        live&=live-1;
        if(j>=s.cfg.ne)break;
        Engine e=s.gas[j];if(e.gain<.002f||e.len<.01f)continue;
        v3 orig=eye-e.p;
        float a=dot(orig,e.d),b=dot(ray,e.d);
        float rad=e.r;
        float length=e.len;
        bool lift=e.lift>.5f;
        v3 d=e.d,up=e.u;float gain=e.gain;
        if(lift && rad>.001f){
            v3 energy=e.blue>.5f?v3(.31f,.684f,1.17f):v3(1.f,.687f,.392f);
            float mouth=rim10(orig,ray,d,up,rad,limit,focal);
            glow+=energy*(10.62f*mouth*gain);
            // Local scattering and spill shade the combustion liner and
            // illuminate its immediate neighbours. The shaft limits the light.
            if(limit<1.e7f){
                v3 hit=(orig+ray*limit)/rad;
                float z0=dot(hit,d);
                float r0=sqrtf(dot(hit-d*z0,hit-d*z0));
                if(z0>-1.45f&&z0<.12f&&r0<1.89f){
                    float spill=expf(-2.87f*fabsf(z0+.074f))*(1.f-smooth(.79f,1.341f,r0));
                    float ring=expf(-fabsf(r0-.89f)*8.55f-7.9f*fabsf(z0+.054f));
                    glow+=energy*(gain*(.41f*spill+.937f*ring));
                }
            }
        }
        float radius=(e.lift>.5f?2.54f:2.99f)*rad;
        if((j==67||j==68)&&source>(j==68?100.92f:102.83f)&&source<108.11f)radius=8.89f*rad;
        v3 offset=orig-e.d*a,dir=ray-e.d*b;
        float denom=fmaxf(1.e-10f,dot(dir,dir));
        float t=-dot(dir,offset)/denom;
        v3 close=offset+dir*t;
        float disc=radius*radius-dot(close,close);
        if(disc<=0)continue;
        float hw=sqrtf(disc/denom);
        float lo=fmaxf(t-hw,0.f),hi=fminf(t+hw,limit);
        if(fabsf(b)>1.e-6f){float r0=-a/b,r1=(length-a)/b;lo=fmaxf(lo,fminf(r0,r1));hi=fminf(hi,fmaxf(r0,r1));}
        else if(a<0||a>length)continue;
        if(hi<=lo || rad<=.001f)continue;
        v3 vaxis=cross(e.d,e.u);
        float stride=(hi-lo)/taps;
        v3 pos=orig+ray*lo;
        v3 q(dot(pos,e.u)/rad,dot(pos,vaxis)/rad,(a+b*lo)/length);
        v3 dq(dot(ray,e.u)/rad,dot(ray,vaxis)/rad,b/length);
        dq*=stride;
        q+=dq*.5f;
        float il=0.f,sm=0.f,tail=0.f;
        bool launch10=(j==67||j==68)&&source>36.f&&source<109.f;
        if(launch10)glow+=igniter10(q,dq,taps,stride,rad,gain,j,source,sm);
        else for(int k=0;k<taps;k++,q+=dq){
            float2 f=flow.sample(q.x,q.y,q.z,j*47+19);
            float a0=f.x*sq(f.y)*(1.f-.61f*q.z);
            if(lift)a0*=.381f+1.11f*expf(-q.z*6.38f);
            il+=a0;tail+=q.z*a0;
            sm+=f.x;
        }
        float along=sat(tail/fmaxf(1.e-4f,il));
        il*=stride/rad;if(!launch10)sm*=stride/rad;
        if(e.jet>.5f&&deflect&&lo<180.f){
            // Perturb the visible backdrop using the integrated afterburner density.
            float at=fmaxf(lo,fminf(hi,t));
            v3 l=orig+ray*at;
            float sx=dot(l,up)/rad,sy=dot(l,vaxis)/rad,z0=sat(dot(l,d)/length);
            float heat=expf(-.45f*(sx*sx+sy*sy))*gain*(.12f+.76f*sat(sm*1.94f));
            heat*=smooth(.044f,.19f,z0)*(1.f-smooth(.57f,.996f,z0));
            v3 wave(1.59f*sx,1.59f*sy,15.46f*z0-18.7f*seconds+17.39f*j);
            v3 dyz=v3(wave.y,wave.z,wave.x)*1.216f+v3(9.3f);
            v3 dr=up*(grain(wave)*2.f-1.f)+vaxis*(grain(dyz)*2.f-1.f);
            bend->x+=dot(dr,deflect->r)*(heat*.0034f*focal);
            bend->y-=dot(dr,deflect->u)*(heat*.0034f*focal);
            if(heat>.001f)*front=fminf(*front,lo);
        }
        if(launch10)continue;
        float weight=e.gain*expf(-.073f*sm)*(e.lift>.5f?1.17f:5.22f);
        v3 tint=e.blue>.5f?v3(.26f,.545f,1.15f):v3(1.34f,.551f,.18f);
        if(e.jet>.5f)tint=v3(1.35f,.567f,.296f);
        float blaze=1.f-smooth(.04f,.46f,along);
        tint=mix(tint,v3(1.f),.63f*sat(.91f*il)*blaze);
        glow+=tint*(weight*il*(.46f+.64f*blaze));
        cover+=(lift?.082f:.174f)*sm*e.gain;
      }
    }
    return background*expf(-cover)+glow;
}
__global__ void develop(Scene scene,Pass p,Pass light,jetflow::Field gas,v3* hdr,int taps,float weight,const uint4* active,float sky){
    int x=blockIdx.x*blockDim.x+threadIdx.x,y=blockIdx.y*blockDim.y+threadIdx.y;
    if(x>=p.cam.width||y>=p.cam.height)return;
    int i=y*p.cam.width+x;u64 key=p.z[i];
    v3 ray=p.cam.ray(x+.5f,y+.5f);
    float z=depth(key);
    v3 color=(key==~0ull)?dome10(scene,unit(ray),sky):surface(scene,p,light,x,y,ray,z,u32(key));
    if(taps>0)color=volume(scene,gas,p.cam.eye,unit(ray),z*sqrtf(dot(ray,ray)),color,taps,active[(y>>4)*((p.cam.width+15)>>4)+(x>>4)],p.cam.focal);
    hdr[i]+=clamp3(color,0.f,72.f)*weight;
}
} // namespace bw
