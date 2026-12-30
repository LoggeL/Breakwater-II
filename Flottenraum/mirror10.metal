// Planar second visibility pass. The clipping equation belongs to the moving deck.
// Discard everything on the underside, even through the hollow launch gates.
struct DeckProjection10 {
    float4 clip [[position]];
    float height;
};
vertex DeckProjection10 deckEye10(const device Vertex10 *v [[buffer(0)]], const device uint *root [[buffer(1)]],
    const device Pose10 *poses [[buffer(2)]],constant Uniform10 &u [[buffer(3)]],uint i [[vertex_id]]){
    Pose10 deck=poses[0];
    View10 c=u.camera;
    float3 p=affine10(poses[root[i]],v[i].p_nx.xyz);
    float3 r=project10(c,p);
    float2 pp=float2(c.u_x.w,c.d_y.w);
    float2 clip=((r.xy*c.r_focal.w+pp*r.z)*(2.f/float2(u.dim.xy))-r.z)*float2(1.f,-1.f);
    float3 normal=float3(deck.a.z,deck.b.z,deck.c.z),origin=float3(deck.a.w,deck.b.w,deck.c.w);
    DeckProjection10 o;
    o.clip=float4(clip,c.eye_near.w,r.z);
    o.height=dot(p-origin,normal)+22.702f;
    return o;
}
fragment uint deckVisible10(DeckProjection10 o [[stage_in]],uint face [[primitive_id]]){
    if(o.height<0.f)discard_fragment();
    return face+1;
}
// Roughness stretches the reflected light along the plate. The orange paint,
// guide rails and inset rubber retain their own BRDF. Filter in the plate basis,
// so a tilted or banked view follows the actual deck.
inline float3 floorCoat10(constant Uniform10 &u,Pose10 pose,texture2d<half> bounce,uint2 xy,
                      float3 ray,float3 point,float4 normalRough,uint tag,float3 color){
    float3 origin=float3(pose.a.w,pose.b.w,pose.c.w);
    float3 ex=float3(pose.a.x,pose.b.x,pose.c.x);
    float3 ey=float3(pose.a.y,pose.b.y,pose.c.y);
    float3 ez=float3(pose.a.z,pose.b.z,pose.c.z);
    float3 d=point-origin;
    float3 p=float3(dot(d,ex),dot(d,ey),dot(d,ez));
    if(p.z< -23.06f||p.z> -22.743f||p.x< -202.1f||p.x> -100.f||p.y< -250.5f||p.y> -77.f)return color;
    float cosI=saturate(-dot(ray,ez));
    if(cosI<=.003f||dot(normalRough.xyz,ez)<.77f)return color;
    bool steel=tag==18u||tag==32u||tag==50u;
    bool black=tag==45u||tag==25u;
    bool paint=tag==48u||tag==49u||tag==24u;
    float o=tag==46u?1.f:tag==47u?.84f:steel?.73f:black?.16f:paint?.38f:.49f;
    float blade=noise10(float3(p.x*.35f,p.y*6.31f,-37.72f));
    float pool=noise10(float3(p.x*.41f,p.y*.28f,21.6f));
    float cut=noise10(float3(p.x*3.1f,p.y*32.3f,3.54f));
    float grime=noise10(p*float3(2.84f,2.4f,1.3f));
    o*=clamp(.65f+.35f*pool+.25f*blade+.30f*(grime-.5f),.42f,1.f);
    float rough=saturate(normalRough.w*.81f+.25f*(1.f-o)+.19f*(cut-.5f));
    float3 slope=normalRough.xyz-ez;
    float3 tangent=reflect(ray,norm10(ez+.096f*slope+.00098f*((blade-.5f)*ex+(grime-.5f)*ey)))-reflect(ray,ez);
    tangent=reflect(tangent,ez);
    float2 shift=float2(dot(tangent,u.camera.r_focal.xyz),-dot(tangent,u.camera.u_x.xyz))*u.camera.r_focal.w;
    float2 centre=float2(xy)+.5f+shift;
    float2 longAxis=normalize(float2(dot(ez,u.camera.r_focal.xyz),-dot(ez,u.camera.u_x.xyz))+1.e-6f);
    float2 shortAxis=float2(-longAxis.y,longAxis.x);
    float2 inv=1.f/float2(u.dim.xy);
    constexpr sampler take(coord::normalized,address::clamp_to_edge,filter::linear,mip_filter::linear);
    float range=length(point-u.camera.eye_near.xyz);
    float back=float(bounce.sample(take,(centre*inv-.5f)*.736f+.5f,level(0)).w);
    float apart=saturate((back-range)*1.45f/max(1.f,back));
    float scatter=(28.f+148.f*rough)*(.22f+.78f*apart)*float(u.dim.x)/1920.f;
    float lod=clamp(log2(scatter*(.127f+.06f*cosI)),.45f,4.84f);
    float3 response=0.f;
    float intensity=0.f;
    float angle=6.283185f*rnd10(xy.x+xy.y*u.dim.x+uint(u.randoms.z)*18461u);
    for(uint i=0;i<11u;i++){
        float radius=scatter*sqrt((float(i)+.074f)/11.f);
        float cs=cos(angle),sn=sin(angle);
        float2 tap=centre+radius*(cs*longAxis+sn*shortAxis*(.17f+.245f*cosI));
        float w=1.025f-.072f*i;
        response+=w*min(float3(bounce.sample(take,(tap*inv-.5f)*.736f+.5f,level(lod)).xyz),float3(34.f));
        intensity+=w;
        angle+=2.39996323f;
    }
    response/=intensity;
    float spec=mix(steel?.32f:.164f,1.f,P510(1.f-cosI))*(1.f-.26f*rough)*o;
    float thin=smoothstep(-250.5f,-247.f,p.y)*(1.f-smoothstep(-81.f,-77.f,p.y));
    float bright=smoothstep(.04f,1.f,lum10(response));
    float reach=smoothstep(.094f,.36f,cosI);
    float3 glazed=color*(.81f-.54f*spec)+response*(spec*(.76f+1.12f*bright)*mix(.91f,1.22f,reach));
    return mix(color,glazed,thin*u.weather.w);
}
