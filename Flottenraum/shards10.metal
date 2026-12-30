// Finite visible swept metal over this aperture sample, binned per 16x16 tile.
// Alpha and light remain in scene-linear space until the second visibility
// segment has been integrated through the intervening smoke and condensation.
struct Fragment10{float3 light;float opacity;float depth;};
inline Fragment10 flecks10(const device uint *items,uint tile,uint2 xy,float end){
    Fragment10 result={float3(0.f),0.f,end};
    if(!items[0])return result;
    float2 pos=float2(xy)+.5f;
    float3 luminous=0.f;
    float close=end;
    float density=0.f;
    for(uint j=items[tile];j<items[tile+1u];j++){
        const device float4 *q=reinterpret_cast<const device float4*>(items+items[j]);
        float4 a=q[0],b=q[1];
        float2 motion=b.xy-a.xy;
        float t=clamp(dot(pos-a.xy,motion)/max(.0001f,dot(motion,motion)),0.f,1.f);
        float z=a.z*b.z/max(.01f,mix(b.z,a.z,t));
        if(z>end+.009f)continue;
        float2 v=pos-mix(a.xy,b.xy,t);
        float width=mix(a.w,b.w,t);
        if(dot(v,v)>6.25f*width*width)continue;
        float4 e=q[2],spin=q[3];
        float r=length(v)/width;
        if(e.w<.5f){
            float g=exp(-r*r*1.72f)*(.18f+.91f*t)+.042f*exp(-r*r*.41f);
            float3 glow=mix(float3(1,.119f,.011f),float3(1,.581f,.136f),spin.x);
            glow=mix(glow,float3(1,.877f,.56f),smoothstep(.76f,1.f,spin.x));
            luminous+=glow*(e.x*e.y*g);
            close=min(close,z);
        }else if(e.w<1.5f){
            float u=(v.y*motion.x-v.x*motion.y)*rsqrt(max(.01f,dot(motion,motion)))/width;
            float slope=.63f+.31f*sin(4.f*t+spin.y*7.2f)-.15f*cos(t*12.7f+1.92f+e.z*21.f);
            float face=1.f-smoothstep(.55f*slope,slope+.5f/max(.46f,width),r);
            if(face<.002f)continue;
            float hot=min(1.f,.26f*max(0.f,e.x))*.86f;
            float edge=smoothstep(.32f,.92f,r+.21f*u);
            float3 base=mix(float3(.024,.022,.021),float3(.266,.276,.292),edge*.7f+spin.w*.14f);
            base=base*spin.z*(.7f+.36f*u)+float3(1,.095,.006f)*(.79f+edge)*hot;
            float a0=saturate(face*e.y);
            density=density+a0*(1.f-density);
            result.light=mix(result.light,base,a0);
            close=min(close,z);
        }else{
            float weight=exp(-r*r*1.814f)*e.y;
            float3 hue=mix(float3(.089,.078,.073),float3(.232,.165,.124),e.z);
            density=density+weight*(1.f-density);
            result.light=mix(result.light,hue,weight);
            close=min(close,z);
        }
    }
    result.light+=luminous;
    result.opacity=density;
    result.depth=close;
    return result;
}
inline float3 sparks10(constant Uniform10 &u,const device uint *items,uint tile,uint2 xy,float3 eye,float3 ray,float limit,
                      const device Event10 *events,texture3d<float> blast,float3 color){
    Fragment10 fragmentLight=flecks10(items,tile,xy,limit);
    if(fragmentLight.depth>=limit)return color;
    float3 emission=fragmentLight.light;
    float alpha=fragmentLight.opacity;
    if(max(max(emission.x,emission.y),emission.z)<.0008f&&alpha<.004f)return color;
    // Integrate the measured transmittance to the fragment, never to the
    // horizon. Exact ray clipping also works from below in the mirror pass.
    float3 seed=float3(0.f);
    float3 energy=emission;
    for(uint j=0;j<u.counts.y;j++){
        Event10 e=events[16+j];
        int kind=int(e.info.z+.25f);
        if(kind<2||kind==9||kind==13)continue;
        float3 diff=e.a.xyz-eye;
        float q=dot(diff,ray),r=e.a.w*4.86f;
        if(q-r>=fragmentLight.depth||q+r<=0.f||dot(diff,diff)-q*q>r*r)continue;
        seed=expulsion10(u,eye,ray,fragmentLight.depth,e,seed,xy,blast);
        energy=expulsion10(u,eye,ray,fragmentLight.depth,e,energy,xy,blast);
    }
    float3 forward=max(energy-seed,0.f);
    float3 T=clamp(forward/max(emission,1.e-4f),0.f,1.f);
    float3 scattered=sqrt(T)*(1.f-T)*emission;
    return mix(color,seed,alpha)+forward+float3(.434f,.328f,.184f)*scattered;
}
