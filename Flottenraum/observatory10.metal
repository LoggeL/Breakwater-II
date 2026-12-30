// Opaque visibility. Only a primitive index and reversed Z are stored.
inline float3 vector10(Pose10 a,float3 v){
    return float3(dot(a.a.xyz,v),dot(a.b.xyz,v),dot(a.c.xyz,v));
}
inline float3 affine10(Pose10 a,float3 v){return vector10(a,v)+float3(a.a.w,a.b.w,a.c.w);}
inline float3 ray10(View10 cam,float2 px){
    return cam.d_y.xyz+(cam.r_focal.xyz*(px.x-cam.u_x.w)+cam.u_x.xyz*(cam.d_y.w-px.y))/cam.r_focal.w;
}
inline float3 project10(View10 cam,float3 p){
    float3 q=p-cam.eye_near.xyz;
    return float3(dot(q,cam.r_focal.xyz),-dot(q,cam.u_x.xyz),dot(q,cam.d_y.xyz));
}
vertex float4 eye10(const device Vertex10 *v [[buffer(0)]], const device uint *root [[buffer(1)]],
        const device Pose10 *pose [[buffer(2)]], constant Uniform10 &u [[buffer(3)]],uint i [[vertex_id]]){
    Pose10 a=pose[root[i]];
    View10 c=u.camera;
    float3 r=project10(c,affine10(a,v[i].p_nx.xyz));
    float2 pp=float2(c.u_x.w,c.d_y.w);
    float2 clip=((r.xy*c.r_focal.w+pp*r.z)*(2.f/float2(u.dim.xy))-r.z)*float2(1.f,-1.f);
    return float4(clip,c.eye_near.w,r.z);
}
vertex float4 key10(const device Vertex10 *v [[buffer(0)]],const device uint *root [[buffer(1)]],
        const device Pose10 *pose [[buffer(2)]],constant Uniform10 &u [[buffer(3)]],uint i [[vertex_id]]){
    float3 r=project10(u.shadow,affine10(pose[root[i]],v[i].p_nx.xyz));
    return float4(r.xy*(2.f*u.shadow.r_focal.w/float(u.dim.z))*float2(1,-1),r.z*(1.f/48000.f),1.f);
}
fragment uint cover10(uint face [[primitive_id]]){return face+1;}
// Precision is shared with the CUDA path even on fp16-capable GPUs.
inline uint mixbits10(uint u){u^=u>>16; u*=0x7feb352du; u^=u>>15;u*=0x846ca68bu;return u^(u>>16);}
inline float rnd10(uint i){return (mixbits10(i)>>8)*(1.f/16777216.f);}
inline float P510(float a){return a*a*a*a*a;}
inline float square10(float a){return a*a;}
inline float lum10(float3 a){return dot(a,float3(.2126,.7152,.0722));}
inline float3 norm10(float3 a){return a*rsqrt(max(dot(a,a),1e-20f));}
inline float noise10(float3 p){
    int3 i=int3(floor(p));
    float3 a=fract(p);a=a*a*(3.f-2.f*a);
    uint h=i.x*35879u+i.y*94529u+i.z*83537u;
    float l=mix(mix(rnd10(h),rnd10(h+35879u),a.x),
        mix(rnd10(h+94529u),rnd10(h+130408u),a.x),a.y);
    h+=83537u;
    float r=mix(mix(rnd10(h),rnd10(h+35879u),a.x),
        mix(rnd10(h+94529u),rnd10(h+130408u),a.x),a.y);
    return mix(l,r,a.z);
}
inline float3 sky10(float3 dir,Sun10 sun,texture2d<half> sky){
    constexpr sampler s(coord::normalized,s_address::repeat,t_address::clamp_to_edge,filter::linear);
    float a=.5f-(atan2(dir.y,dir.x)+sun.roll_ev_mist_range.x)*(.5f/M_PI_F);
    float b=.5f+asin(clamp(dir.z,-1.f,1.f))/M_PI_F;
    return float3(sky.sample(s,float2(a,b),level(0)).xyz)*sun.color_sky.w;
}
inline float3 skies10(float3 d,Sun10 sun,texture2d<half> sky,float gain){
    // Separate direct sky from the diffuse dome. A long highlight rolloff
    // preserves cloud layers even where they meet a motor's luminous core.
    float3 v=sky10(d,sun,sky)*gain;
    v=v/(1.f+.065f*lum10(v));
    return v*float3(.97,.989,1.02);
}
inline float visibilityLayer10(depth2d<float> depth,constant Uniform10 &u,View10 cam,uint row,float3 P,float3 flat,float nl){
    float px=1.f/cam.r_focal.w, n=u.dim.z;
    float3 p=project10(cam,P+flat*(px*.89f));
    float2 q=p.xy*cam.r_focal.w+.5f*n;
    if(min(min(q.x,q.y),n-max(q.x,q.y))<4.f || p.z<=0)return 1.f;
    float dist=depth.read(uint2(q)+uint2(0,row))*48000.f;
    float spread=min(2.5f,.85f+.0084f*max(0.f,p.z-dist)/px);
    float z=(p.z-px*(.244f+1.18f*(1.f-nl)))*(1.f/48000.f);
    constexpr sampler sp(coord::normalized,address::clamp_to_edge,compare_func::less_equal,filter::linear);
    float sum=0;
    for(int y=0;y<2;y++)for(int x=0;x<2;x++){
        float2 uv=(q+(float2(x,y)-.5f)*spread)/n;
        if(u.weather.x>0.f)uv.y=.5f*uv.y+(row?.5f:0.f);
        sum+=depth.sample_compare(sp,uv,z,level(0.f));
    }
    return sum*.25f;
}
inline float visibility10(depth2d<float> depth,constant Uniform10 &u,float3 P,float3 flat,float nl){
    float wide=visibilityLayer10(depth,u,u.shadow,0,P,flat,nl);
    if(u.weather.x<=0.f)return wide;
    View10 fine=u.shadow;
    fine.eye_near.xyz=float3(fine.eye_near.w,fine.u_x.w,fine.d_y.w);
    fine.r_focal.w=float(u.dim.z)/405.f;
    float deck=visibilityLayer10(depth,u,fine,u.dim.z,P,flat,nl);
    return mix(wide,deck,u.weather.x);
}
inline float obscurity10(depth2d<float> depth,constant Uniform10 &u,float3 P,float3 N,uint2 pos,float z,float mpp){
    View10 cam=u.camera;
    float amount=0;
    float horizon=min(18.f,max(2.8f,mpp*14.f));
    for(int j=0;j<20;j++){
        float a=float(j)*2.39996323f;
        float offset=1.3f+square10(j*(1.f/19.f))*min(32.f,horizon/mpp);
        int2 px=int2(pos)+int2(round(float2(cos(a),sin(a))*offset));
        if(any(uint2(px)>=u.dim.xy))continue;
        float h=depth.read(uint2(px));
        if(h<=0)continue;
        float dist=cam.eye_near.w/h;
        if(abs(z-dist)>horizon*2.7f)continue;
        float3 v=ray10(cam,float2(px)+.5f)*dist+(cam.eye_near.xyz-P);
        float d2=dot(v,v);
        amount+=saturate(dot(N,v)*rsqrt(max(d2,1e-10f))-.074f)/(1.f+d2/square10(horizon));
    }
    return exp(-amount*.251f);
}
// MAGAZINE10 GENERATED
// Rest centre indexed by XPBD plate.
constant float4 centre10[152]={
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
inline float3 metalHeat10(uint gid,float3 p,float3 color,float frame){
    float age=frame-1724.f;
    float3 c=p+centre10[gid-242u].xyz;
    float3 delta=c-float3(36.08649f,-21.0174f,14.87052f);
    float scar=dot(delta,delta);
    float fire=smoothstep(.72f,6.81f,age);
    float raw=noise10(c*.377f)*.7f+noise10(c*1.387f)*.3f;
    float n=raw-.5f;
    float coarse=noise10(c*.112f);
    float hot=exp(-max(0.f,age-11.f)*.074f);
    if(scar<463.f){
        float3 u=float3(-.951876f,.185047f,-.244316f);
        float3 r=delta-u*dot(u,delta);
        float edge=length(r)+1.772f*n+.674f*(coarse-.5f);
        float rho=edge-3.37f-.83f*fire;
        float hit=smoothstep(-.037f,.445f,age)*(1.f-smoothstep(12.f,20.f,sqrt(scar)));
        float interior=(1.f-smoothstep(-.65f,.354f,rho))*hit;
        float anneal=hit*exp(-abs(rho)*1.12f);
        float black=hit*(1.f-smoothstep(1.46f,7.88f,rho+n));
        color=mix(color,color*.117f+float3(.025f,.016f,.013f),black);
        color=mix(color,float3(.029f,.002f,.0009f),interior);
        color+=float3(5.96f,.311f,.013f)*(anneal*(.37f+1.26f*raw)*hot);
        color+=float3(4.1f,.282f,.038f)*(interior*hot*smoothstep(.44f,.98f,coarse+n));
    }
    float radius=length(c.xy);
    float below=1.f-smoothstep(3.f,13.f,c.z+5.17f*n);
    float depth=1.f-smoothstep(27.f,42.f,radius+6.6f*n);
    float bursts=smoothstep(1.24f,6.f,age-1.6f*coarse);
    float charred=smoothstep(.24f,.83f,coarse+.73f*n+.15f);
    float inside=1.f-smoothstep(35.f,41.f,radius);
    float burn=fire*(.13f+.55f*charred+.29f*depth);
    float soot=(1.f-smoothstep(8.f,27.f,c.z+21.f*n))*(.21f+.56f*coarse);
    float oxide=saturate(max(below*bursts*charred,burn*(.41f+.43f*inside)+soot*fire));
    color=mix(color,color*.163f+float3(.027f,.016f,.012f)*(.66f+raw),oxide);
    float fracture=exp(-abs(c.z-4.1f+n*1.52f)*1.61f);
    float vent=bursts*hot*(.37f+.68f*raw)*(1.f-smoothstep(44.f,49.f,radius));
    color+=float3(2.137f,.183f,.017f)*(vent*(fracture*charred*1.93f*smoothstep(.22f,.68f,coarse+n)+.031f*below+.115f*depth));
    color+=float3(.37f,.039f,.007f)*(hot*fire*charred*depth*smoothstep(.53f,.76f,raw));
    return color;
}
// MAGAZINE10 END
// S2-XPBD-DECODE10
inline float3 s2Cell10(float3 x){
    return float3(floor(x.x*(1.f/128.f)+.5f),floor(x.y*(1.f/128.f)+.5f),floor(x.z*(1.f/128.f)+.5f));
}

// VECTOR10 BEGIN: the XPBD driver updates position only. Faceted triangles
// retain rest position, solved load time, torn edge and bend in the unused
// normal slot, so scorches and incandescent lips stay attached to the metal.
inline float3 vectorRead10(float3 data) {
    return float3(abs(data.x)-128.f,data.y-64.f*floor(data.y/64.f+.5f),
                  data.z-64.f*floor(data.z/64.f+.5f));
}
inline float3 vectorLight10(float3 color,float3 a,float3 b,float3 c,float3 weights,float3 faceN,float3 pos,float frame) {
    if(frame<672.0505f)return color;
    float3 rest=vectorRead10(a)*weights.x+vectorRead10(b)*weights.y+vectorRead10(c)*weights.z;
    float edge=saturate(dot(weights,float3(a.x<0.f?1.f:0.f,b.x<0.f?1.f:0.f,c.x<0.f?1.f:0.f)));
    float3 meta=a*weights.x+b*weights.y+c*weights.z-rest;
    float loaded=meta.y/512.f;
    float bend=saturate(meta.z/2048.f);
    float age=frame-672.0505f;
    float phase=10.f+(frame-672.f)*.38461538f+.52f*max(0.f,frame-685.f);
    float3 channel=float3(.37455f,.92710f,-.01173f);
    float3 contact=float3(10.43292f,-14.20850f,.16817f);
    float3 q=rest-contact;
    float along=dot(q,channel);
    float3 side=q-channel*min(15.365f,max(0.f,along));
    float off=dot(side,side);
    float3 mid=float3(16.17f,0.f,-.18f);
    float3 fromFuse=rest-mid;
    float deep=dot(fromFuse,fromFuse);
    float3 diff=pos-rest;
    float strain=smoothstep(.03f,1.96f,dot(diff,diff));
    float3 tangent=norm10(faceN);
    float plate=abs(dot(tangent,channel));
    float ore=noise10(rest*1.35f);
    float pits=noise10(rest*6.151f);
    float iron=ore*.63f+pits*.37f;
    float flare=smoothstep(.0f,.65f,age)*exp(-.395f*square10(age-1.6f));
    float burr=smoothstep(loaded-.36f,loaded+.81f,phase);
    float fuse=max(0.f,frame-680.866f);
    float ignite=smoothstep(.0f,.29f,fuse);
    float settle=exp(-.063f*fuse);
    float hot=ignite*settle;
    float through=exp(-off*.107f)*smoothstep(-2.f,.20f,along+1.12f);
    float work=saturate(.38f*strain+.48f*bend+.68f*edge);
    float oxidized=(.25f+.53f*work+.22f*iron)*burr;
    float burned=ignite*(1.f-smoothstep(130.f,470.f,deep+144.f*(iron-.51f)));
    float black=saturate((.54f*burned+.84f*through+.45f*bend*bend)*oxidized);
    float3 oxide=color*(.12f+.21f*pits)+float3(.025f,.016f,.013f)*(.38f+.72f*ore);
    color=mix(color,oxide,black);
    // Specular splash from the short contact flash on the nearby folded skin.
    float distance2=dot(q,q);
    float incidence0=(.23f+.77f*plate*plate)*smoothstep(10.f,13.7f,-rest.y);
    float bounce0=(.67f+.48f*iron)*(.44f+.71f*saturate(dot(color,float3(.36f,.59f,.24f))));
    float flash=flare*exp(-distance2*.013f)*incidence0*bounce0/(1.f+.26f*distance2);
    color+=float3(11.9f,6.42f,2.88f)*flash;
    float ring=smoothstep(.09f,.76f,age)*exp(-.114f*age);
    float wall=smoothstep(.3f,3.7f,pos.y+14.28f);
    float lip=(.08f+.73f*edge+.41f*bend+.28f*(1.f-plate))*strain;
    float core=saturate(.09f+.73f*wall+.68f*lip);
    float flow=exp(-off*.23f)*(1.f-smoothstep(9.4f,15.f,along));
    // A hot drilling channel is already visible through narrow splits.
    // The full internal source is gated separately by the measured fuze.
    float sideLight=through*(.29f+.27f*strain+.16f*plate)*ring;
    float arc=flow*core*ring*(.69f+.61f*pits)*smoothstep(.41f,2.4f,age);
    color+=float3(1.38f,.521f,.168f)*sideLight;
    color+=float3(6.91f,1.82f,.42f)*arc*(.33f+1.29f*lip)*(.54f+.81f*pits);
    float3 r=pos-mid;
    float flux=hot/(1.f+.024f*dot(r,r));
    float incidence=.23f+.77f*abs(dot(tangent,norm10(r)));
    float vent=through*(.041f+.19f*strain+.91f*wall);
    float bounce=(.25f+.75f*incidence)*(.27f+.73f*work);
    float peak=ignite*exp(-.235f*fuse);
    color+=float3(8.13f,2.72f,.789f)*(flux*bounce+peak*vent*(.48f+1.68f*core));
    color+=float3(14.f,7.97f,3.61f)*(peak*vent*lip*wall);
    // Fractured, hot metal cools individually as the pieces continue falling.
    float cooling=ignite*exp(-.027f*fuse)*smoothstep(.255f,.711f,iron);
    float retained=(1.f-smoothstep(15.f,62.f,fuse))+.49f*(1.f-smoothstep(44.f,402.f,deep));
    float molten=cooling*(.42f*burned+.58f*burr)*work*work*min(1.f,retained+.16f);
    color+=float3(1.89f,.153f,.013f)*molten*(.09f+.89f*edge+.37f*bend);
    return color;
}
// VECTOR10 END
inline float3 paint10(constant Uniform10 &u,const device Vertex10 *v,const device uint *root,
    const device Pose10 *poses,const device uint4 *tri,const device Coat10 *materials,
    depth2d<float> shadow,depth2d<float> depth,texture2d<half> sky,texture2d_array<float> atlas,texture2d_array<float> maps,
    uint2 pos,float3 line,float z,uint2 face,thread float4 &normalRough,thread float4 &albedoMetal,thread float3 &selfLight){
    uint4 idx=tri[face.x-1];
    Pose10 a=poses[root[idx.x]];
    Vertex10 A=v[idx.x],B=v[idx.y],C=v[idx.z];
    float3 t=vector10(a,B.p_nx.xyz-A.p_nx.xyz);
    float3 b=vector10(a,C.p_nx.xyz-A.p_nx.xyz);
    // Evaluate perspective-correct weights from the hit ray. No per-vertex
    // interpolation attachments or barycentric GPU feature are required.
    float3 anchor=u.camera.eye_near.xyz-affine10(a,A.p_nx.xyz);
    float3 rv=cross(line,b);
    float fact=dot(t,rv);
    float2 bc=saturate(float2(dot(anchor,rv),dot(line,cross(anchor,t)))/copysign(max(abs(fact),1.e-14f),fact));
    float3 w=float3(1-bc.x-bc.y,bc);
    float4 pn=A.p_nx*w.x+B.p_nx*w.y+C.p_nx*w.z;
    float4 pu=A.nYZ_uv*w.x+B.nYZ_uv*w.y+C.nYZ_uv*w.z;
    float3 flat=norm10(cross(t,b)),n=norm10(vector10(a,float3(pn.w,pu.xy)));
    float3 eye=-norm10(line);
    if(dot(n,n)<.5f||abs(A.p_nx.w)>100.f||B.p_nx.w<-635.f||C.p_nx.w<-635.f)n=flat;
    if(dot(n,eye)<0)n=-n;
    if(dot(flat,eye)<0)flat=-flat;
    if(u.plan.w && (root[idx.x]<5u ? u.stamp.y>1895.f : root[idx.x]>=62u)){
        float influence=smoothstep(.003f,.14f,1.f-dot(n,flat));
        n=norm10(mix(n,flat,.74f*influence));
    }
    float3 p=u.camera.eye_near.xyz+line*z;
    float mpp=z/u.camera.r_focal.w;
    Coat10 m=materials[idx.w];
    float3 albedo=m.paint_metal.xyz;
    float micro=1.f,rough=m.emission_rough.w,metalness=m.paint_metal.w;
    if(m.tint_layer.w>=0){
        float2 h=B.nYZ_uv.zw-A.nYZ_uv.zw,k=C.nYZ_uv.zw-A.nYZ_uv.zw;
        float det=h.x*k.y-h.y*k.x;
        float area=max(length(cross(t,b)),1e-5f);
        float footprint=mpp*sqrt(abs(det)/area)*rsqrt(max(.08f,dot(flat,eye)));
        float lod=log2(max(1.f,footprint*atlas.get_width()))-.24f;
        constexpr sampler s(coord::normalized,address::repeat,filter::linear,mip_filter::linear);
        float4 tex=atlas.sample(s,pu.zw,uint(m.tint_layer.w),level(lod));
        float4 bump=maps.sample(s,pu.zw,uint(m.tint_layer.w),level(lod));
        float3 painted=pow((tex.rgb+.055f)/1.055f,float3(2.4))*m.tint_layer.xyz;
        micro=mix(.32f,1.f,tex.a);
        rough=clamp(bump.x*m.maps_glass.x,.15f,.97f);
        metalness=saturate(bump.y*m.maps_glass.y);
        albedo=mix(painted*micro,albedo,.09f);
        // The large external graphite, blued-steel and slate sheets have
        // a worn non-metallic topcoat. The mask remains in plate UVs when
        // a panel separates. Exposed metal shows at the worn edges.
        uint turntable=root[idx.x];
        bool shell=turntable==53u||turntable==56u||turntable==59u||turntable==60u||
                   (turntable>=82u&&turntable<166u&&u.stamp.y>=901.f);
        if(u.plan.w && shell&&(idx.w==28u||idx.w==29u||idx.w==31u)){
            float coat=smoothstep(.33f,.92f,micro)*(.68f+.32f*smoothstep(.14f,.54f,rough));
            float lamina=.45f+.55f*coat;
            rough+=.91f*lamina*max(.0f,.638f-rough);
            metalness*=1.f-.36f*lamina;
            albedo=albedo*(1.f-.126f*lamina);
        }
        if(abs(det)>1.e-11f){
            float3 tangent=(t*k.y-b*h.y)*sign(det);
            tangent=norm10(tangent-n*dot(tangent,n));
            float3 other=cross(n,tangent);
            if(dot(other,b*h.x-t*k.x)*sign(det)<0)other=-other;
            float2 q=(bump.zw*255.f-128.f)/127.f;
            n=norm10(n+(tangent*q.x+other*q.y)*m.maps_glass.z);
        }
    }
    if(u.plan.w && pu.w < -8.97f && m.tint_layer.w<0.f){
        // Secondary armour retains panel seams, scale and irregular scorching
        // through its tumble. No polygon ID enters the damage field.
        float3 pv=pn.xyz;
        float3 f=abs(norm10(cross(B.p_nx.xyz-A.p_nx.xyz,C.p_nx.xyz-A.p_nx.xyz)));
        float2 uv=(f.x>max(f.y,f.z)?pv.zy:f.y>f.z?pv.xz:pv.xy)/28.66f;
        float lod=log2(max(1.f,mpp*36.f))-.14f;
        constexpr sampler s0(coord::normalized,address::repeat,filter::linear,mip_filter::linear);
        float4 skin=atlas.sample(s0,uv,0u,level(lod));
        float4 iron=atlas.sample(s0,uv*1.41f,1u,level(lod+.54f));
        float4 relief=maps.sample(s0,uv,0u,level(lod));
        bool fanPlate=pu.w< -10.5f;
        float panel=saturate(-pu.w-(fanPlate?11.f:9.f));
        float micro0=noise10(pv*2.83f);
        float pit=noise10(pv*.88f);
        float thumb=noise10(pv*float3(.272,.221,.713));
        float layer0=noise10(pv*float3(.091f,.123f,.113f));
        float baked=pu.z+(thumb-.5f)*.242f+(pit-.5f)*.194f+(micro0-.5f)*.142f+(layer0-.5f)*.617f;
        float scorch=smoothstep(.328f,.69f,baked);
        float3 shell=pow((skin.rgb+.055f)/1.055f,float3(2.4))*float3(.735,.72,.68)*(.59f+.41f*skin.a);
        float3 oxide=pow((iron.rgb+.055f)/1.055f,float3(2.4))*float3(.385,.272,.199);
        oxide=mix(oxide,float3(.029,.024,.021),smoothstep(.525f,.912f,baked));
        float3 shade=mix(shell,oxide,scorch);
        float weld=exp(-abs(baked-.631f)*18.5f)*(.23f+.77f*pit);
        shade=mix(shade,float3(.246f,.111f,.048f),weld*.61f);
        float chips=smoothstep(.63f,.855f,.4f*thumb+.6f*micro0);
        shade=mix(shade,float3(.288,.268,.24),chips*(.47f+.25f*scorch));
        float damage=fanPlate?smoothstep(1415.f,1426.f,u.stamp.y):smoothstep(1409.f,1420.f,u.stamp.y);
        albedo=mix(albedo,shade,panel*damage);
        rough=mix(rough,.29f*relief.x+.39f+.19f*scorch,panel*damage);
        metalness=mix(metalness,.19f+.32f*pit+.41f*chips,damage);
        n=norm10(n+vector10(a,float3(relief.z-.5f,relief.w-.5f,.063f*(micro0-.5f)))*.21f);
    }
    // BAY-XPBD-FINISH10 BEGIN
    // BW0 XPBD data carries the two physical frame stamps and edge/strain
    // masks below the flat-normal fallback threshold. No actor-index shift.
    if(u.plan.w && root[idx.x]==0u && A.p_nx.w < -1.02e-11f && A.p_nx.w > -1.29e-11f && abs(A.nYZ_uv.x)>1.e-11f){
        float plate=min(u.stamp.y,1283.f);
        float age=plate+pn.w*1.e14f;
        float tear=plate-abs(pu.x)*1.e14f;
        bool raw=A.nYZ_uv.x<0.f;
        uint surface=idx.w;
        float3 packedMasks=floor(float3(A.nYZ_uv.y,B.nYZ_uv.y,C.nYZ_uv.y)*1.e16f+.5f);
        float3 wear=floor(packedMasks*(1.f/256.f));
        float bend=dot(w,wear)*(1.f/255.f);
        float edge=dot(w,packedMasks-256.f*wear)*(1.f/255.f);
        float2 texel=A.nYZ_uv.zw-32.f+(B.nYZ_uv.zw-A.nYZ_uv.zw)*w.y+(C.nYZ_uv.zw-A.nYZ_uv.zw)*w.z;
        float3 q=float3(texel,.062f*float(surface));
        if(surface==35u){
            // The ceiling bus opens as this beam takes load.
            float cut=1.f-smoothstep(.713f,4.729f,age);
            m.emission_rough.xyz=m.emission_rough.xyz*(.004f+.622f*cut);
            albedo=albedo*(.51f+.49f*cut);
        }else if(surface!=22u && (age>0.f||raw)){
            // UV-space soot and exposed steel follow the measured lattice,
            // including the late reverse angle. Fade only fine unresolved grain.
            float broad=noise10(q*6.143f);
            float fine=noise10(q*32.8f);
            float flake=noise10(q*178.644f);
            float resolved=1.f/(1.f+square10(mpp*8.3f));
            float fibre=.5f+(flake-.5f)*resolved;
            if(raw){
                float3 nick=mix(float3(.092f,.075f,.062f),float3(.589f,.514f,.421f),fibre);
                if(surface==26u)nick=mix(nick,float3(.043f,.038f,.033f),.81f);
                albedo=nick*(.71f+.33f*fine);
                metalness=.897f;
                rough=.227f+.454f*smoothstep(.23f,.718f,fibre);
            }else{
                float stain=.079f+.888f*smoothstep(.236f,.713f,.77f*broad+.23f*fine);
                float rate=.861f*saturate((age-.426f)/14.874f);
                float gap=edge*.765f*smoothstep(-.183f,1.326f,tear);
                float3 oxide=mix(albedo,float3(.0091f,.0077f,.0069f),stain*rate);
                albedo=mix(oxide,float3(.314f,.306f,.287f),gap);
                rough=saturate(rough+bend*.163f*rate+.074f*rate*(fibre-.5f));
            }
        }
    }
    // BAY-XPBD-FINISH10 END
    // S2-XPBD-FINISH10 BEGIN
    // The local coating follows steel even across the departing lid. Decode
    // per vertex before interpolation, never from a folded world position.
    float3 s2Rest10=pn.xyz;
    if(u.plan.w && root[idx.x]>=242u && root[idx.x]<394u && u.stamp.y>1726.75f){
        if(A.p_nx.w>400.f){
            float3 sa=float3(A.p_nx.w,A.nYZ_uv.xy),sb=float3(B.p_nx.w,B.nYZ_uv.xy),sc=float3(C.p_nx.w,C.nYZ_uv.xy);
            float3 ca=s2Cell10(sa),cb=s2Cell10(sb),cc=s2Cell10(sc);
            s2Rest10=(sa-ca*128.f)*w.x+(sb-cb*128.f)*w.y+(sc-cc*128.f)*w.z;
            float3 history=(ca*w.x+cb*w.y+cc*w.z-float3(4.f,0.f,0.f))*(1.f/127.f);
            float3 plate=s2Rest10+centre10[root[idx.x]-242u].xyz;
            float age=u.stamp.y-1726.75f;
            float grainA=noise10(plate*.139f);
            float stain=noise10(plate*.314f+float3(grainA,grainA,-grainA)*.66f);
            float flake=noise10(plate*1.07f);
            float microGrain=noise10(plate*3.79f);
            float grit=.5f+(microGrain-.5f)/(1.f+square10(mpp*2.7f));
            float oxide=.39f*grainA+.33f*stain+.19f*flake+.09f*grit;
            float edge=saturate(history.x);
            float bend=saturate(history.y);
            float pull=saturate(history.z);
            float delay=1.97f*grainA+.67f*(1.f-pull);
            float heat=smoothstep(.04f,4.87f,age-delay);
            float cook=smoothstep(1.02f,7.36f,age-delay);
            bool facePaint=idx.w==24u||idx.w==40u||idx.w==13u;
            bool seam=idx.w==32u||idx.w==18u||idx.w==26u;
            float bare=smoothstep(.74f,.99f,edge+.31f*(grit-.5f));
            float pitting=.37f*flake+.26f*stain+.19f*microGrain+.18f*grainA;
            float score=oxide+.19f*edge+.124f*bend+.118f*pull+.076f*(1.f-smoothstep(7.f,15.f,plate.z));
            // The fourth leak on the rotating bearing occurs at +0.321 s.
            // Soot rises onto this cheek only after that actual release.
            float3 jet=plate-float3(3.1016f,-38.3046f,2.515f);
            jet.x-=jet.z*.39f;
            score+=.191f*exp(-dot(jet,jet)*.00452f)*smoothstep(4.704f,8.35f,age);
            float charDepth=smoothstep(.475f,.789f,score);
            float chips=smoothstep(.544f,.79f,pitting+.13f*edge+.083f*bend);
            float3 carbon=mix(float3(.071f,.054f,.042f),float3(.009f,.0095f,.010f),smoothstep(.306f,.68f,pitting));
            float3 steel=mix(float3(.091f,.081f,.074f),float3(.465f,.439f,.41f),grit);
            float reveal=seam?.51f+.49f*grit:chips*(.36f+.38f*bend+.33f*bare);
            float mark=facePaint?.15f+.828f*charDepth:.61f+.33f*charDepth;
            float3 coat=mix(albedo*(.66f-.21f*charDepth),carbon,mark);
            coat=mix(coat,steel,saturate(reveal));
            albedo=mix(albedo,coat,heat);
            rough=rough+(saturate(.49f+.39f*charDepth-.48f*reveal+.12f*(grit-.5f))-rough)*heat;
            metalness=metalness+(saturate(.46f-.32f*charDepth+.72f*reveal)-metalness)*heat;
            float temper=heat*(1.f-.38f*cook)*exp(-.073f*max(0.f,age-8.6f));
            float spark=smoothstep(.52f,.724f,.51f*flake+.26f*stain+.23f*grit+.18f*bend);
            float rind=(seam?.84f:.31f*bare*bare)*(spark+.077f)*(.18f+.71f*pull+.32f*bend);
            m.emission_rough.xyz+=float3(1.74f,.197f,.024f)*(rind*temper);
        }
    }
    // S2-XPBD-FINISH10 END
    // Z-PLATING. Two afterbursts deform individual hull panels. The
    // displaced UV patches carry a packed rest position in their normals.
    if(u.plan.w && u.stamp.y>=1726.f && (root[idx.x]==0u||root[idx.x]==4u)){
        bool side=root[idx.x]==4u;
        bool peel=A.p_nx.w<-635.f && B.p_nx.w<-635.f && C.p_nx.w<-635.f;
        float3 plate=peel?float3(pu.x,pu.y,-768.f-pn.w):pn.xyz-float3(-231.f,-158.f,68.16f);
        float age=u.stamp.y-(peel?(side?1751.f:1738.f):1726.32f);
        float reach=peel?(side?31.f:29.f):81.f;
        float3 pos=plate*float3(.88f,1.04f,1.79f);
        if(age>0.f && (!side||peel) && dot(pos,pos)<reach*reach){
            float dust=noise10(plate*.208f);
            float pore=noise10(plate*1.126f);
            float chip=noise10(plate*5.77f);
            float seed=.45f*dust+.34f*pore+.21f*chip;
            float radius=length(pos);
            float radial=radius/reach;
            float blastRadius=radial+(seed-.51f)*.49f;
            float front=smoothstep(.03f,2.51f,age-3.63f*radial);
            float dark=front*(1.f-smoothstep(.45f,.99f,blastRadius))*(1.f-smoothstep(.76f,1.f,radial));
            float flash=front*exp(-.073f*age);
            float hotFace=(1.f-smoothstep(.12f,.64f,blastRadius))*smoothstep(.396f,.71f,seed);
            float3 soot=mix(float3(.018f,.014f,.012f),float3(.067f,.059f,.051f),seed);
            float buckle=peel?smoothstep(1.09f,6.45f,pn.z-68.f-plate.z):0.f;
            float scrape=noise10(plate*float3(.97f,8.17f,4.36f)+.68f*seed);
            float scoria=noise10(plate*3.86f)*.49f+.24f*scrape+.27f*pore;
            float charDepth=dark*(peel?.97f:.74f);
            float annealed=dark*smoothstep(.417f,.763f,scoria);
            if(peel){
                // Local shearing removes paint on the folded lips. Keep
                // highlights on the creases and no permanent orange light.
                float abrasion=smoothstep(.61f,.84f,scoria+.07f*scrape);
                float naked=front*smoothstep(.12f,.63f,buckle+.19f*scrape)*(.81f+.12f*pore);
                charDepth=max(charDepth,naked);
                float smelt=(.41f+.43f*pore+.11f*scrape);
                soot=mix(soot*.6f,float3(.36f,.333f,.31f),abrasion*smelt);
                float hot=smoothstep(.44f,.811f,.31f*dust+.27f*pore+.42f*scoria+.041f*buckle);
                hotFace*=.24f+.76f*hot;
                hotFace+=.26f*hot*dark*exp(-.066f*age);
                flash*=.72f;
            }
            float3 steel=mix(soot,albedo*.54f+.041f,(peel?.42f:1.f)*smoothstep(.59f,.78f,pore));
            albedo=mix(albedo,steel,charDepth);
            rough=rough+(.81f-.21f*chip-.31f*annealed-rough)*charDepth;
            metalness=metalness+(.116f+.37f*chip+.35f*annealed-metalness)*charDepth;
            m.emission_rough.xyz+=float3(2.94f,.192f,.012f)*((peel?.82f:.49f)*flash*hotFace);
        }
    }
    // Z-PLATING END

    // RAIL-WEAR10. Decode each vertex before interpolation: the spare
    // normal lanes hold the rest coordinate, bare edge, bend and release time.
    float3 railIncandescence=float3(0.f);
    if(u.plan.w &&  root[idx.x]>=82u && root[idx.x]<166u && u.stamp.y>=901.f && float3(A.p_nx.w,A.nYZ_uv.xy).x>1800.f){
        float3 rA=float3(A.p_nx.w,A.nYZ_uv.xy),rB=float3(B.p_nx.w,B.nYZ_uv.xy),rC=float3(C.p_nx.w,C.nYZ_uv.xy);
        float3 cell=float3(512.f,256.f,128.f);
        float3 ra=floor(rA/cell+.5f),rb=floor(rB/cell+.5f),rc=floor(rC/cell+.5f);
        float3 data=ra*w.x+rb*w.y+rc*w.z;
        float3 plate=(rA-cell*ra)*w.x+(rB-cell*rb)*w.y+(rC-cell*rc)*w.z+float3(480.f,0.f,96.f);
        float edge=saturate((data.x-4.f)/63.f);
        float bend=saturate(data.y/63.f);
        float life=u.stamp.y-(900.f+data.z*.20f);
        float3 site=plate-float3(414.29f,57.64f,78.2f);
        float3 route=plate-float3(444.f,0.f,92.f);
        float chamber=exp(-dot(route,route)*.000357f);
        float cutThrough=exp(-dot(site,site)*.00173f);
        float impulse=.91f*chamber+.83f*cutThrough;
        float fleck=noise10(plate*.865f);
        float shell=noise10(plate*.156f);
        float chips=noise10(plate*2.355f);
        float film=(.44f*shell+.33f*fleck+.23f*chips);
        float pits=film+.16f*bend+.18f*edge;
        float press=smoothstep(.03f,5.9f,life);
        float bloom=smoothstep(.026f,2.1f,life);
        float soot=smoothstep(.27f,.85f,.48f*impulse+.39f*bend+.43f*edge+.50f*film);
        float lip=smoothstep(.314f,.948f,.856f*edge+.39f*bend+.17f*(chips-.5f));
        float peel=smoothstep(.63f,.86f,pits+.021f*shell)*(.21f+.46f*lip);
        float grit=.5f+(chips-.5f)/(1.f+square10(mpp*2.1f));
        float3 oxide=mix(float3(.047f,.041f,.039f),float3(.0051f,.0057f,.0062f),smoothstep(.294f,.679f,film));
        float3 blade=mix(float3(.076f,.068f,.061f),float3(.537f,.47f,.373f),grit);
        float3 coat=mix(oxide,blade,peel);
        float mask=press*saturate(.89f*soot+.17f*bend+.22f*cutThrough);
        albedo=mix(albedo,coat,mask);
        rough=rough+(.616f+.24f*soot-.423f*peel-rough)*mask;
        metalness=metalness+(.34f+.64f*peel-metalness)*mask;
        // A thin torn edge radiates first. The web stays warm in the soot.
        float split=lip*smoothstep(.418f,.742f,film+.12f*bend);
        float hot=(.85f*split+.42f*cutThrough+.052f*bend)*(.286f+1.037f*impulse);
        hot*=1.f-.936f*smoothstep(493.f,548.f,plate.x);
        float localAge=max(0.f,life-2.f*shell);
        float glow=hot*bloom*exp(-localAge*(.039f+.061f*(1.f-grit)));
        railIncandescence=float3(4.361f,.317f,.041f)*glow
                +float3(1.63f,.851f,.193f)*glow*glow*exp(-localAge*.119f);
        if((root[idx.x]==82u || root[idx.x]==83u) && u.stamp.y>=946.6f){
            bool left=root[idx.x]==82u;
            float3 shoe=plate-(left?float3(501.86f,-1.58f,82.f):float3(499.2f,16.39f,81.91f));
            float3 stop=plate-(left?float3(637.06f,14.81f,100.99f):float3(537.31f,21.33f,85.86f));
            float splitAge=u.stamp.y-(left?952.704f:961.444f);
            float contactAge=u.stamp.y-(left?946.667f:964.593f);
            float scrape=exp(-.066f*dot(shoe,shoe))*smoothstep(0.f,.283f,splitAge);
            float blip=exp(-.18f*dot(stop,stop))*smoothstep(0.f,.161f,contactAge);
            float friction=scrape*exp(-.245f*max(0.f,splitAge))+blip*exp(-.382f*max(0.f,contactAge));
            railIncandescence+=float3(5.465f,.87f,.089f)*friction*(.151f+.943f*grit);
            albedo=mix(albedo,blade,.731f*saturate(scrape+blip));
        }
    }
    // A scrape is laid down on fixed ship coordinates, at measured support
    // points. Finite release times prevent marks ahead of the sliding edge.
    if(u.plan.w &&  root[idx.x]==5u && u.stamp.y>952.7f && pn.xyz.x>341.f && pn.xyz.y<0.f){
        float3 point=pn.xyz;
        float residual=99.f;
        float elapsed=-20.f;
        if(point.z>31.f && point.x<490.f){
            {
                float3 rel=point-float3(379.7100f,-114.6800f,43.7700f), axis=float3(-9.0900f,-0.2100f,-0.0100f);
                float h=saturate(dot(rel,axis)*0.0120959499f);
                float age=u.stamp.y-(952.7040f+h*4.5920f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.55249f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                float3 rel=point-float3(370.6200f,-114.8900f,43.7600f), axis=float3(-6.6900f,1.3400f,0.5300f);
                float h=saturate(dot(rel,axis)*0.0213526475f);
                float age=u.stamp.y-(957.2960f+h*3.7410f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.65359f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                float3 rel=point-float3(363.9300f,-113.5500f,44.2900f), axis=float3(-0.6900f,7.7600f,0.9600f);
                float h=saturate(dot(rel,axis)*0.0162297351f);
                float age=u.stamp.y-(961.0370f+h*1.1480f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.84746f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                float3 rel=point-float3(447.5200f,-63.7700f,55.5300f), axis=float3(0.0700f,-1.9200f,0.0000f);
                float h=saturate(dot(rel,axis)*0.2709072684f);
                float age=u.stamp.y-(961.4440f+h*2.3710f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.72993f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                float3 rel=point-float3(464.7900f,-31.9300f,56.0400f), axis=float3(2.6900f,6.1200f,0.1200f);
                float h=saturate(dot(rel,axis)*0.0223689126f);
                float age=u.stamp.y-(964.5930f+h*0.7770f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.81301f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
        }else if(point.z< -15.f && point.x>540.f && u.stamp.y>=1806.83f){
            {
                float3 rel=point-float3(593.0700f,-126.0500f,-33.8500f), axis=float3(-9.6500f,-1.1000f,4.7900f);
                float h=saturate(dot(rel,axis)*0.0085268502f);
                float age=u.stamp.y-(1806.9330f+h*0.3670f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.45662f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                float3 rel=point-float3(574.5300f,-131.3500f,-41.3700f), axis=float3(-2.3200f,-0.5100f,0.1000f);
                float h=saturate(dot(rel,axis)*0.1769128704f);
                float age=u.stamp.y-(1807.8120f+h*0.0880f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.34247f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                float3 rel=point-float3(661.6400f,-102.5700f,-25.7500f), axis=float3(-12.6500f,-4.0100f,-5.0000f);
                float h=saturate(dot(rel,axis)*0.0049725861f);
                float age=u.stamp.y-(1817.0000f+h*1.6000f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.46948f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                float3 rel=point-float3(692.4000f,-66.7000f,-62.4900f), axis=float3(-9.1400f,3.9100f,-2.9700f);
                float h=saturate(dot(rel,axis)*0.0092894845f);
                float age=u.stamp.y-(1816.8000f+h*1.0000f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.44248f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
            {
                float3 rel=point-float3(736.1600f,-62.9200f,-56.8400f), axis=float3(-3.1500f,-0.1200f,-1.0900f);
                float h=saturate(dot(rel,axis)*0.0898876404f);
                float age=u.stamp.y-(1813.0670f+h*0.2330f);
                float3 tangent=rel-axis*h;
                float dst=sqrt(dot(tangent,tangent))*0.67568f;
                if(age>0.f && dst<residual){residual=dst;elapsed=age;}
            }
        }
        if(residual<2.8f && elapsed>0.f){
            float grainA=noise10(point*2.07f);
            float ash=noise10(point*.52f);
            float ri=residual+.49f*(grainA-.5f)+.22f*(ash-.5f);
            float load=smoothstep(0.f,.226f,elapsed);
            float carve=1.f-smoothstep(.242f,1.112f,ri);
            float gap=1.f-smoothstep(.043f,.627f,ri);
            float burnt=(1.f-smoothstep(.54f,1.96f,ri))*load;
            float3 bruise=mix(float3(.011f,.008f,.009f),float3(.363f,.296f,.213f),gap*(.57f+.49f*grainA));
            albedo=mix(albedo,bruise,burnt);
            rough=rough+(.85f-.58f*carve-rough)*burnt;
            metalness=metalness+(.19f+.74f*gap-metalness)*burnt;
            float cooling=exp(-elapsed*.228f);
            railIncandescence=float3(6.11f,.691f,.058f)*gap*cooling*load*(.53f+.604f*ash)
                +float3(.64f,.074f,.013f)*burnt*exp(-.0606f*elapsed)*carve;
        }
    }
    // RAIL-WEAR10 END

    // Detached Cannon and Prism profiles. Read only the existing static UVs.
    if(u.plan.w && u.stamp.y>=1900.f && root[idx.x]>=327u && root[idx.x]<=585u){
        const unsigned rollMask[9]={0xdcfa0315u,0x418020acu,0x00000007u,0x14a1a000u,0x907c9821u,0x480200e0u,0x02803001u,0x00000000u,0x00000004u};
        unsigned rib=root[idx.x]-327u;
        if((rollMask[rib>>5u]&(1u<<(rib&31u)))!=0u){
            float weather=smoothstep(1900.f,1946.f,u.stamp.y);
            float3 railUV=float3(pu.z,pu.w,float(rib)*.081f);
            float ash=noise10(railUV*float3(6.7f,9.3f,4.7f));
            float heat=noise10(railUV*float3(15.7f,8.1f,11.3f));
            float peel=noise10(railUV*float3(51.5f,42.1f,13.2f));
            float crust=smoothstep(.309f,.687f,.63f*ash+.42f*heat+.12f*(peel-.5f));
            float scab=smoothstep(.623f,.842f,.67f*peel+.33f*heat);
            float3 burn=mix(float3(.115f,.071f,.043f),float3(.019f,.017f,.016f),crust);
            float3 film=mix(albedo*(.51f-.32f*crust),burn,.55f+.31f*crust);
            film=mix(film,float3(.296f,.243f,.184f),.51f*scab);
            albedo=mix(albedo,film,weather);
            rough=mix(rough,.54f+.31f*crust-.206f*scab,weather);
            metalness=mix(metalness,.47f-.26f*crust+.32f*scab,weather);
            m.emission_rough.xyz=m.emission_rough.xyz*(1.f-.96f*weather);
        }
    }
    // The survivor carries the same two-tone recognition tape on its wings and rudders.
    if(u.plan.w && root[idx.x]==22u&&idx.w>=75u&&idx.w<=81u){
        bool fin=idx.w>=79u;
        float d=(fin?pn.z:abs(pn.y))+(fin?.28f:.17f)*(pn.x+6.3f);
        float lo=fin?1.68f:6.29f,hi=fin?3.47f:8.13f;
        float wlo=fin?3.63f:8.32f,whi=fin?4.257f:8.93f;
        float a=clamp(.42f*mpp,.013f,.18f);
        float red=smoothstep(lo-a,lo+a,d)*(1.f-smoothstep(hi-a,hi+a,d));
        float white=smoothstep(wlo-a,wlo+a,d)*(1.f-smoothstep(whi-a,whi+a,d));
        albedo=mix(albedo,float3(.781f,.024f,.013f),.87f*red);
        albedo=mix(albedo,float3(.893f,.906f,.877f),.87f*white);
        metalness=mix(metalness,.136f,max(red,white));
    }
    // IGNITER10: on f1104 the physical liners move from the intact Kite
    // to the Ljet and Rjet rigid bodies. Each keeps its own heat history.
    if(u.plan.w && u.stamp.y>=1017.5f && u.stamp.y<1282.5f){
        uint sleeve=root[idx.x];
        bool intact=sleeve==20u&&pn.x<-9.30f;
        bool torn=sleeve==3189u||sleeve==3197u;
        if(intact||torn){
            bool right=intact?pn.y<0.f:sleeve==3197u;
            float v=intact?abs(pn.y)-1.725f:pn.x-(right?.035f:-.012f);
            float h=intact?pn.z-.096f:pn.z-(right?-.006f:-.072f);
            float r=sqrt(v*v+h*h);
            if(r<1.026f&&(intact||pn.y>.55f)){
                float t=u.stamp.y,off=t-(right?9.55f:0.f);
                float idle=smoothstep(1028.f,1048.f,t);
                float fuel=smoothstep(1046.f,1060.f,t);
                float heat=(.62f+.38f*idle+1.11f*fuel)*(1.f-smoothstep(1112.f,1134.f,off));
                float coal=.115f*exp(-.094f*max(0.f,off-1131.f));
                float ember=heat+coal;
                // Keep the star, thin igniter ring and drilled, copper throat distinct.
                bool ring=idx.w==(intact?62u:97u);
                bool spoke=idx.w==(intact?19u:105u);
                bool core=idx.w==(intact?63u:93u);
                if(ring||spoke||core){
                    float3 base=core?float3(8.f,2.77f,1.08f):
                                (spoke?float3(4.42f,1.04f,.37f):float3(4.64f,.735f,.299f));
                    m.emission_rough.rgb=base*ember;
                    albedo*=.09f+.29f*saturate(heat);
                }else if(idx.w==(intact?59u:89u)||idx.w==(intact?14u:119u)){
                    float inner=smoothstep(.53f,.67f,r)*(1.f-smoothstep(.734f,.775f,r));
                    float cup=1.f-smoothstep(.268f,.38f,r);
                    m.emission_rough.rgb+=float3(.379f,.022f,.001f)*(cup*ember*(.51f+.49f*idle));
                    albedo*=1.f-.47f*cup;
                    float mottled=.61f+.49f*noise10(pn.xyz*16.1f);
                    float axial=intact?(-pn.x-9.5f):(pn.y-(right?.83f:1.f));
                    float lip=.41f+.56f*smoothstep(-.043f,.59f,axial);
                    m.emission_rough.rgb+=float3(.539f,.043f,.002f)*(ember*inner*mottled*lip);
                }else if(idx.w==(intact?58u:92u)){
                    float strut=exp(-4.27f*abs(r-.31f))*(.44f+.61f*noise10(pn.xyz*16.5f));
                    m.emission_rough.rgb+=float3(1.34f,.134f,.016f)*(strut*ember*(.13f+.87f*idle));
                }else if(idx.w==(intact?18u:117u)||idx.w==(intact?20u:102u)){
                    // Bounce from the hot liner catches only the inner bevel
                    // on each of the 22 separate steel nozzle leaves.
                    float axial=intact?(-pn.x-9.59f):(pn.y-(right?.82f:1.f));
                    float faceHot=smoothstep(.383f,.497f,axial)*(1.f-smoothstep(.994f,1.023f,r));
                    m.emission_rough.rgb+=float3(.553f,.206f,.043f)*(faceHot*heat*(.014f+.529f*fuel)*(.58f+.68f*noise10(pn.xyz*9.39f)));
                }
            }
        }
    }
    // Warm lamps, powered instruments and exhaust cores decay on distinct clocks.
    if(u.plan.w && root[idx.x]<5u && u.stamp.y>=1798.f){
        float x=pn.x,frame=u.stamp.y;
        float section=abs(x+201.f)-max(0.f,x-329.f)*.51f;
        float t=frame-(1804.f+.0617f*section);
        float cutoff=1.f-smoothstep(-1.7f,3.8f,t);
        cutoff*=1.f-.78f*smoothstep(-5.4f,-3.3f,t)*(1.f-smoothstep(-3.2f,-1.7f,t));
        if((root[idx.x]==3u||root[idx.x]==4u)&&idx.w>=62u&&idx.w<=64u){
            float after=frame-(root[idx.x]==3u?1831.f:1833.f);
            float overt=max(0.f,after);
            float current=1.f-smoothstep(-2.2f,4.6f,after);
            float heat=(1.f-current)*.238f*exp(-overt*.054f);
            float3 emission=m.emission_rough.rgb;
            float3 residual=emission*float3(1.f,.31f,.067f);
            m.emission_rough.rgb=(emission*current+residual*heat)*smoothstep(-2.f,4.f,p.z);
            albedo=mix(albedo,float3(.034f,.025f,.02f),.88f*(1.f-current));
        }else m.emission_rough.rgb*=cutoff;
    }
    if(max(max(m.emission_rough.r,m.emission_rough.g),m.emission_rough.b)<.05f){
        float3 uvw=pn.xyz;
        float mask=noise10(uvw*.076f);
        float run=noise10(uvw*float3(.83,.83,.043));
        float grit=noise10(uvw*3.9f);
        float oxide=smoothstep(.41f,.84f,mask+.19f*run-.075f);
        albedo*=.834f+.164f*mask+.147f*run+(grit-.5f)*.139f/(1.f+square10(mpp*1.73f));
        albedo=mix(albedo,albedo*float3(1.09,.87,.731),oxide*.37f);
        rough=min(.96f,rough+.069f*(run-.52f)+.041f*oxide);
    }
    normalRough=float4(n,rough);
    albedoMetal=float4(albedo,metalness);
    selfLight=m.emission_rough.xyz;
    Sun10 sun=u.sun;
    float3 l=sun.d_power.xyz;
    float ao=obscurity10(depth,u,p,n,pos,z,mpp);
    float nv=max(.03f,dot(n,eye)),nl=saturate(dot(n,l));
    float a2=square10(rough*rough);
    float3 hh=norm10(l+eye);
    float nh=saturate(dot(n,hh)),vh=saturate(dot(eye,hh));
    float3 base=mix(float3(.04f),albedo,metalness);
    float3 fresnel=mix(base,float3(1.f),P510(1.f-vh));
    float d=a2/(M_PI_F*square10(1.f+(a2-1.f)*nh*nh)+1.e-7f);
    float g=.5f/max(1.e-5f,nl*sqrt(nv*nv*(1-a2)+a2)+nv*sqrt(nl*nl*(1-a2)+a2));
    float3 diff=albedo*((1-metalness)/M_PI_F)*(1.f-fresnel);
    float lit=nl>0?visibility10(shadow,u,p,flat,nl):0;
    float3 direct=(diff+fresnel*(g*d))*sun.color_sky.xyz*(sun.d_power.w*nl*lit);
    float3 refl=n*(2.f*nv)-eye;
    float3 fre=mix(base,float3(max(.13f,1-rough)),P510(1.f-nv));
    float3 dome=sun.haze_ambient.yzw;
    float3 localEnv=clamp(sky10(refl,sun,sky),float3(.009),float3(2.7));
    float3 reflection=mix(localEnv,dome,saturate(rough*1.1f))*(.49f+.39f*(1.f-rough));
    float3 ambient=albedo*((1.f-metalness)*.94f)*dome*(1.12f+.63f*n.z)+fre*reflection*(.69f+.31f*micro);
    float3 color=ambient*ao+direct*(.74f+.26f*ao)+m.emission_rough.rgb;
    color+=railIncandescence;
    // The hoist vents through the bearing well. Scorch travels on local
    // steel and stays behind as the vessel moves; no screen-aligned mark.
    if(u.plan.w && (root[idx.x]==51u||root[idx.x]==5u) && u.stamp.y>900.59f){
        float3 site=pn.xyz-float3(444.f,0.f,61.f);
        if(dot(site,site)<14641.f && site.z>-13.f){
            float heatAge=u.stamp.y-900.59f;
            float soot=noise10(site*.197f)*.65f+.35f*noise10(site*1.17f);
            float vent=length(site.xy)+16.f*(soot-.5f);
            float nearIn=length(site.xy-float2(-29.71f,57.64f));
            float flash=smoothstep(.03f,5.1f,heatAge);
            float lag=smoothstep(5.6f,12.5f,heatAge);
            float cinder=1.f-smoothstep(16.f,46.f,nearIn+14.f*(soot-.5f));
            float ash=max(cinder*flash,(1.f-smoothstep(52.f,87.f,vent))*lag);
            color=mix(color,color*.224f+float3(.025f,.016f,.013f)*soot,ash*.94f);
            float ember=exp(-abs(vent-28.f)*.19f)*lag+.427f*cinder*flash;
            color+=float3(1.14f,.104f,.011f)*(ember*exp(-heatAge*.031f)*smoothstep(.41f,.84f,soot));
        }
    }
    if(u.plan.w && root[idx.x]==48u && u.stamp.y>461.85f && u.stamp.y<483.f){
        float age=u.stamp.y-462.f+pn.x*(2.70f/73.65f);
        float fleck=noise10(pn.xyz*2.39f);
        color+=float3(2.93f,.52f,.054f)*(smoothstep(-.31f,.04f,age)*exp(-max(0.f,age)*.289f)*smoothstep(.35f,.83f,fleck));
    }
    if(u.plan.w && u.stamp.y>=1724.f && root[idx.x]>=242u && root[idx.x]<394u)color=metalHeat10(root[idx.x],s2Rest10,color,u.stamp.y);
    if(u.plan.w && root[idx.x]>=14u && root[idx.x]<=16u && abs(A.p_nx.w)>100.f){
        float3 localNormal=cross(B.p_nx.xyz-A.p_nx.xyz,C.p_nx.xyz-A.p_nx.xyz);
        color=vectorLight10(color,float3(A.p_nx.w,A.nYZ_uv.xy),float3(B.p_nx.w,B.nYZ_uv.xy),
                            float3(C.p_nx.w,C.nYZ_uv.xy),w,localNormal,pn.xyz,u.stamp.y);
    }else if(u.plan.w && root[idx.x]==16u && u.stamp.y>=672.0505f && u.stamp.y<=745.f){
        // The metal opens at the measured plate, before the internal blast.
        float3 w=pn.xyz-float3(10.43292,-14.20850,.16817);
        float age=u.stamp.y-672.0505f;
        float3 s=pn.xyz*1.93f;
        float roughness=noise10(s*1.52f)*.58f+noise10(s*.79f)*.74f-.652f;
        float heading=atan2(w.z,w.x);
        float rip=pow(.5f+.5f*cos(17.f*heading+sin(7.f*heading)*2.8f+1.4f*roughness),7.f);
        float r=length(float3(w.x*.89f,w.y,w.z))+.611f*roughness+.18f*sin(5.f*heading+.6f)+.102f*cos(11.f*heading)-rip*.487f;
        float radius=.77f+.672f*smoothstep(.04f,1.58f,age)+.215f*smoothstep(4.f,10.f,age);
        float ds=r-radius;
        float glow=exp(-abs(ds)*5.31f);
        float scorch=1.f-smoothstep(-.4f,1.87f,ds+.47f*roughness);
        float cut=1.f-smoothstep(-.26f,.11f,ds);
        float heat=(.781f+.218f*noise10(s*.9f+age*.283f))*(1.f-smoothstep(12.f,48.f,age));
        color=mix(color,float3(.052,.031,.023),scorch*.97f);
        color=mix(color,float3(.017,.004,.002),cut);
        float metal=exp(-abs(ds-.34f)*6.31f)*(1.f-.86f*rip)*saturate(.6f+roughness);
        color+=float3(.72,.687,.65)*metal;
        color+=float3(2.91,.236,.015)*(glow+.106f*scorch)*heat*(.61f+.33f*cos(7.f*heading)+.19f*roughness);
        color+=float3(1,.43,.077)*exp(-r*r/7.7f)*(2.84f*exp(-age*1.93f)+.268f*smoothstep(6.f,10.f,age));
    }
    float fog=saturate((z-sun.roll_ev_mist_range.z)/sun.roll_ev_mist_range.w)*sun.haze_ambient.x;
    return mix(color,float3(.326,.416,.531),fog);
}
