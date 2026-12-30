// Hardware ray traversal for moving vessels. There is no screen-space
// fallback inside this pass. Both triangles behind the camera and fully
// obscured surfaces participate in visibility.
#include <metal_raytracing>
#define BWRT10
using namespace metal::raytracing;
kernel void placeWorldR10(const device Vertex10 *v [[buffer(0)]],const device uint *root [[buffer(1)]],
    const device Pose10 *poses [[buffer(2)]],device packed_float3* xyz [[buffer(3)]],
#ifdef BW_TIERS10
    const device uint *lookup [[buffer(4)]],
#endif
    uint i [[thread_position_in_grid]]){
#ifdef BW_TIERS10
    uint j=lookup[i];
#else
    uint j=i;
#endif
    xyz[i]=packed_float3(affine10(poses[root[j]],v[j].p_nx.xyz));
}
namespace beam10{
inline Bulb keyLight(constant Uniform10 &u,const device Event10 *ev,const device Gas10 *jets,Pose10 carrier,float3 p,float3 n){
    Bulb c={float3(0.f),0.f,0.f};
    if(u.plan.w){
        for(uint i=0u;i<u.counts.y;++i){
            Event10 e=ev[16u+i];
            int kind=int(e.info.z+.25f);
            float gain=e.rgbGain.w;
            float radius=e.a.w;
            if(gain<=0.f||radius<.1f)continue;
            int id=int(e.info.x+.25f);
            if(kind==13&&id>=145&&id<=148){
                auto light=brass10::leak(e);
                c=choose(c,p,n,light.pos,light.radius,light.flux.x);
                continue;
            }
            if(kind==3&&id==43){
                
                float3 origin=float3(carrier.a.w,carrier.b.w,carrier.c.w);
                float3 ex=float3(carrier.a.x,carrier.b.x,carrier.c.x);
                float3 ey=float3(carrier.a.y,carrier.b.y,carrier.c.y);
                float3 ez=float3(carrier.a.z,carrier.b.z,carrier.c.z);
                auto plug=brass10::scar(origin,ex,ey,ez,e.b.w);
                auto torch=brass10::chamber(origin,ex,ey,ez,e.b.w);
                c=choose(c,p,n,plug.pos,plug.radius,plug.flux.x*gain);
                c=choose(c,p,n,torch.pos,torch.radius,torch.flux.x*gain);
                continue;
            }
            if(kind>=14){
                gain=max(.0f,min(21.f,gain*1.53f/(radius*radius)));
            }else if(kind==1||kind>=7||e.b.w<0.f)continue;
            else{
                float phase=saturate(e.b.w/max(.01f,e.info.w));
                radius*=.23f+.45f*smoothstep(.0f,.12f,phase);
                gain*=12.f*exp(-phase*6.86f);
            }
            c=choose(c,p,n,e.a.xyz,radius,gain);
        }
        if(u.stamp.y>956.f&&u.stamp.y<1175.f){
            for(uint j=67u;j<71u;++j){
                Gas10 m=jets[j];float k=m.u_gain.w;
                if(k<.003f)continue;
                c=choose(c,p,n,m.p_r.xyz+m.d_L.xyz*min(2.2f,.25f*m.d_L.w),1.53f*m.p_r.w,7.f*k);
            }
        }
    }
    return c;
}
inline void record(device PrimaryR10 *scene,device BeamsR10 *rays,constant Uniform10 &u,
                   uint2 xy,bool visible,float3 p,float depth,float3 c,float4 nr,float4 am,float3 emission,float3 add,
                   const device Event10 *ev,const device Gas10 *jets,Pose10 carrier,float coat,brass10::Room10 fixture){
    uint i=xy.y*u.dim.x+xy.x;
    PrimaryR10 q={nr,am,float4(c,visible?depth:0.f),float4(add,coat),float4(emission,0.f),float4(fixture.radiance,0.f)};
    scene[i]=q;
    if(!visible)return;
    Bulb b=keyLight(u,ev,jets,carrier,p,nr.xyz);
    rays[i]=directions(q,p,u.camera.eye_near.xyz,u.sun.d_power.xyz,b,fixture,depth/u.camera.r_focal.w,i,uint(u.randoms.z));
}
#ifdef BW_TIERS10
#define BVH10 instance_acceleration_structure
#define DECLARE_OFFSETS ,const device uint *offsets
#define GET_OFFSETS ,offsets
#else
#define BVH10 primitive_acceleration_structure
#define DECLARE_OFFSETS
#define GET_OFFSETS
#endif
inline float4 intersectR10(BVH10 target,float3 origin,float4 aim,const device uint *source DECLARE_OFFSETS){
    if(aim.w<=0.f)return float4(0.f);
    ray b(origin,aim.xyz,.0021f,aim.w);
#ifdef BW_TIERS10
    intersector<triangle_data,instancing> tracer;
#else
    intersector<triangle_data> tracer;
#endif
    tracer.assume_geometry_type(geometry_type::triangle);
    tracer.force_opacity(forced_opacity::opaque);
#ifdef BW_TIERS10
    auto h=tracer.intersect(b,target,0xffu);
#else
    auto h=tracer.intersect(b,target);
#endif
    if(h.type==intersection_type::none)return float4(0.f);
#ifdef BW_TIERS10
    source+=offsets[h.instance_id];
#endif
    return float4(h.distance,h.triangle_barycentric_coord,float(source[h.primitive_id]+1u));
}
}
kernel void traverseR10(const device PrimaryR10* q [[buffer(0)]],const device BeamsR10 *raypack [[buffer(1)]],
    device TracedR10* out [[buffer(2)]],BVH10 tree [[buffer(3)]],
    constant Uniform10 &u [[buffer(4)]],const device uint *source [[buffer(5)]],
#ifdef BW_TIERS10
    const device uint *offsets [[buffer(6)]],
#endif
    uint2 xy [[thread_position_in_grid]]){
    uint i=xy.x+xy.y*u.dim.x;
    if(q[i].base.w<=0.f)return;
    BeamsR10 b=raypack[i];
    float3 p=b.origin.xyz;
    TracedR10 h;
    h.glint=beam10::intersectR10(tree,p,b.glint,source GET_OFFSETS);
    h.diffuse=beam10::intersectR10(tree,p,b.diffuse,source GET_OFFSETS);
    h.lamp=beam10::intersectR10(tree,p,b.lamp,source GET_OFFSETS);
    h.fixture=beam10::intersectR10(tree,p,b.fixture,source GET_OFFSETS);
    out[i]=h;
}
namespace beam10{
// Secondary materials use the same UV atlas and live pose as primary
// shading, including newly exposed metal and its emissive surfaces.
inline float3 secondaryR10(constant Uniform10 &u,const device Vertex10 *v,const device uint *root,
    const device Pose10 *actors,const device uint4* faces,const device Coat10 *materials,
    depth2d<float> shadow,texture2d_array<float> atlas,float3 origin,float3 direction,
    float4 hit, const device Event10 *ev){
    if(hit.x<=0.f)return float3(0.f);
    uint4 idx=faces[uint(hit.w)-1u];
    Vertex10 a=v[idx.x],b=v[idx.y],c=v[idx.z];
    Pose10 r=actors[root[idx.x]];
    float3 w=float3(1.f-hit.y-hit.z,hit.y,hit.z);
    float3 normal=norm10(cross(vector10(r,b.p_nx.xyz-a.p_nx.xyz),vector10(r,c.p_nx.xyz-a.p_nx.xyz)));
    if(dot(normal,direction)>0.f)normal=-normal;
    Coat10 m=materials[idx.w];
    float3 albedo=m.paint_metal.xyz;
    if(m.tint_layer.w>=0.f){
        float2 t=a.nYZ_uv.zw*w.x+b.nYZ_uv.zw*w.y+c.nYZ_uv.zw*w.z;
        constexpr sampler s(coord::normalized,address::repeat,filter::linear,mip_filter::linear);
        float4 skin=atlas.sample(s,t,uint(m.tint_layer.w),level(clamp(log2(max(.01f,hit.x*.116f)),1.44f,7.f)));
        albedo=mix(pow((skin.rgb+.055f)/1.055f,float3(2.4f))*m.tint_layer.xyz*(.359f+.641f*skin.a),albedo,.122f);
    }
    float3 p=origin+direction*hit.x;
    float nl=saturate(dot(normal,u.sun.d_power.xyz));
    float lit=nl>.001f?visibility10(shadow,u,p,normal,nl):0.f;
    float4 f=circuit(root[idx.x],idx.w,u.plan.w?u.stamp.y:-1.f,
            a.p_nx.x*w.x+b.p_nx.x*w.y+c.p_nx.x*w.z,p.z);
    albedo=mix(albedo,float3(.034f,.025f,.02f),f.w);
    float3 color=m.emission_rough.xyz*f.xyz+albedo*(u.sun.haze_ambient.yzw*(.91f+.56f*normal.z)+u.sun.color_sky.xyz*(nl*lit*u.sun.d_power.w*.28f));
    if(u.plan.w){
        Bulb pick={float3(0.f),0.f,0.f};
        float3 tint=float3(1,.31,.043);
        for(uint i=0u;i<u.counts.y;i++){
            Event10 e=ev[16u+i];
            int kind=int(e.info.z+.25f);
            if(kind==1||(kind>6&&kind<14))continue;
            float radius=e.a.w;
            if(radius<.1f)continue;
            float k=kind>=14?min(26.f,e.rgbGain.w/(radius*radius)):e.rgbGain.w*7.f*exp(-5.1f*e.b.w/max(.01f,e.info.w));
            if(k<.02f)continue;
            Bulb b0=choose(pick,p,normal,e.a.xyz,radius,k);
            if(b0.weight>pick.weight)tint=kind>=14?e.rgbGain.xyz:float3(1.f,.322f,.075f);
            pick=b0;
        }
        if(pick.weight>.0f){
            float g=saturate(.17f+dot(normal,norm10(pick.center-p)));
            color+=albedo*tint*(g*pick.weight*.71f);
        }
        if(root[idx.x]<5u)color*=mix(float3(1.f),float3(.74f,.57f,.44f),smoothstep(1800.f,1935.f,u.stamp.y));
    }
    return color;
}
}
inline float3 gas10(const device Gas10 *, texture3d<float>, uint4, float3,float3,float,float3,int,float,
        constant Uniform10 &,thread float2 &,thread float &);
kernel void bounceR10(const device Vertex10 *v [[buffer(0)]],const device uint *root [[buffer(1)]],
    const device Pose10 *poses [[buffer(2)]],constant Uniform10 &u [[buffer(3)]],
    const device uint4 *tri [[buffer(4)]],const device Coat10 *materials [[buffer(5)]],
    const device PrimaryR10 *scene [[buffer(6)]],const device BeamsR10 *raypack [[buffer(7)]],
    const device Event10 *ev [[buffer(8)]],const device TracedR10 *hits [[buffer(9)]],
    device float4* correction [[buffer(10)]],depth2d<float> shadow [[texture(0)]],
    texture2d_array<float> atlas [[texture(1)]],texture3d<float> blast [[texture(2)]],texture2d<half> skyMap [[texture(3)]],
    texture3d<float> flow [[texture(4)]],const device Gas10 *motors [[buffer(11)]],
    uint2 xy [[thread_position_in_grid]]){
    uint i=xy.x+xy.y*u.dim.x;
    PrimaryR10 g=scene[i];
    if(g.base.w<=0.f){correction[i]=float4(0.f);return;}
    BeamsR10 rays=raypack[i];
    TracedR10 path=hits[i];
    float3 start=rays.origin.xyz;
    float3 fromEye=norm10(u.camera.eye_near.xyz-start);
    float3 spec=beam10::secondaryR10(u,v,root,poses,tri,materials,shadow,atlas,start,rays.glint.xyz,path.glint,ev);
    bool isOcean=g.panels.w>0.f;
    if(isOcean&&path.glint.x<=0.f)spec=g.irradiance.xyz;
    float3 indirect=beam10::secondaryR10(u,v,root,poses,tri,materials,shadow,atlas,start,rays.diffuse.xyz,path.diffuse,ev);
    if(!isOcean&&path.diffuse.x<=0.f&&u.camera.eye_near.z>0.f){
        float3 v=clamp(sky10(rays.diffuse.xyz,u.sun,skyMap),.0f,2.4f);
        indirect=.239f*v;
    }
    if(u.plan.w&&g.irradiance.w<.9f&&u.camera.eye_near.z>0.f){
        float3 rd=rays.glint.xyz;
        float limit=path.glint.x>0.f?path.glint.x:rays.glint.w;
        for(uint j=0u;j<u.counts.y;j++){
            Event10 e=ev[16u+j];int kind=int(e.info.z+.25f);
            if(kind==9||kind==12||kind==16||kind==10||kind==11||kind==13||kind==1)continue;
            float3 d=e.a.xyz-start;
            float t=dot(d,rd),r=e.a.w*2.39f;
            if(t+r<=0.f||t-r>limit||dot(d,d)-t*t>r*r)continue;
            spec=expulsion10(u,start,rd,limit,e,spec,xy,blast);
        }
    }
    if(isOcean){
        // The large ships have nineteen lift and thrust engines. At the
        // sea use their real animated flow, including off-screen emitters.
        float3 rd=rays.glint.xyz;
        float limit=path.glint.x>0.f?path.glint.x:rays.glint.w;
        uint lanes=0;
        if(limit>0.f&&u.plan.z)for(uint j=0;j<min(19u,u.dim.w);j++){
            Gas10 m=motors[j];
            if(m.u_gain.w<.002f||m.d_L.w<.01f)continue;
            if(beam10::shaft(start,rd,limit,m.p_r.xyz,m.d_L.xyz,m.p_r.w,m.d_L.w))lanes|=(1u<<j);
        }
        if(lanes){
            float2 bend=0.f;float front=limit;
            spec=gas10(motors,flow,uint4(lanes,0u,0u,0u),start,rd,limit,spec,min(18,int(u.plan.z)),u.camera.r_focal.w,u,bend,front);
        }
        correction[i]=float4(beam10::silver(g,spec,path.glint.x),1.f);
        return;
    }
    float3 linear=beam10::evaluate(g,rays,fromEye,spec,indirect,path.glint.x,path.diffuse.x,
            path.lamp.x>0.f?1.f:0.f,path.fixture.x>0.f?1.f:0.f,u.sun.haze_ambient.yzw,u.sun.d_power.xyz);
    correction[i]=float4(linear,1.f);
}
inline float3 resolvedR10(const device PrimaryR10 *scene,const device float4 *correction,uint2 xy,uint2 wh){
    uint i=xy.x+xy.y*wh.x;
    PrimaryR10 g=scene[i];
    if(g.base.w<=0.f)return g.base.xyz;
    float3 delta=correction[i].xyz;
    float sum=1.f;
    for(int y=-2;y<=2;y++)for(int x=-2;x<=2;x++){
        if(x==0&&y==0)continue;
        int2 t=int2(xy)+int2(x,y);
        if(t.x<0||t.y<0||t.x>=int(wh.x)||t.y>=int(wh.y))continue;
        uint j=uint(t.x)+uint(t.y)*wh.x;
        float w=beam10::affinity(g,scene[j])*exp(-.371f*float(x*x+y*y));
        sum+=w;delta+=correction[j].xyz*w;
    }
    return max(0.f,g.base.xyz+delta/sum);
}

