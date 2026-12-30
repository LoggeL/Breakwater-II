// Distort only the unoccluded background behind the nearest front, in the
// current exposure, before bloom or accumulation. A near corner is never
// pulled into an edge just because it is at the other end of the offset.
inline float3 opticalTap10(texture2d<half,access::read> src,int2 xy,float3 origin,float horizon){
    int2 dim=int2(src.get_width(),src.get_height());
    int2 safe=clamp(xy,int2(0),dim-1);
    float4 tap=float4(src.read(uint2(safe)));
    float fade=smoothstep(horizon-.013f,horizon+.14f,tap.w);
    return mix(origin,tap.xyz,fade);
}
kernel void optics10(texture2d<half,access::read> src [[texture(0)]],
    texture2d<half,access::read> deflection [[texture(1)]],
    texture2d<half,access::read_write> hdr [[texture(2)]],
    constant Uniform10 &u [[buffer(0)]],uint2 xy [[thread_position_in_grid]]){
    if(any(xy>=u.dim.xy))return;
    float4 current=float4(src.read(xy)),flow=float4(deflection.read(xy));
    float3 c=current.xyz;
    if(dot(flow.xy,flow.xy)>0.0004f&&flow.z<current.w){
        float2 offset=flow.xy;
        int2 ix=int2(xy)+int2(floor(offset));
        float2 q=fract(offset);
        float3 a=opticalTap10(src,ix,c,flow.z);
        float3 b=opticalTap10(src,ix+int2(1,0),c,flow.z);
        float3 d=opticalTap10(src,ix+int2(0,1),c,flow.z);
        float3 e=opticalTap10(src,ix+int2(1,1),c,flow.z);
        c=mix(mix(a,b,q.x),mix(d,e,q.x),q.y);
    }
    c=clamp(c,0.f,72.f)/float(u.plan.y);
    if(u.randoms.z>0.f)c+=float3(hdr.read(xy).rgb);
    hdr.write(half4(half3(c),half(current.w)),xy);
}
