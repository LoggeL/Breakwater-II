// BW XPBD v1. Decode one independent rest-to-surface map. The original
// lattice is evaluated before interpolating adjacent solved samples.
// The CPU clamps as_type<float>(info.w) to [0, keyCount - 1].
inline float3 xpdSample10(const device uint4 *ctrl,const device float4 *weights,
                          const device float *xf,const device ushort *nodes,
                          uint id,uint key,uint count) {
    const device float *block=xf+6u*key;
    const float3 lo=float3(block[0],block[1],block[2]);
    const float3 step=float3(block[3],block[4],block[5]);
    const device ushort *base=nodes+3u*key*count;
    float3 value=float3(0.f);
    for(uint i=0u;i<2u;i++){
        uint4 ix=ctrl[2u*id+i]; float4 w=weights[2u*id+i];
        for(uint j=0u;j<4u;j++) {
            if(w[j]==0.f)continue;
            const device ushort *p=base+3u*ix[j];
            value+=(lo+step*float3(p[0],p[1],p[2]))*w[j];
        }
    }
    return value;
}
kernel void xpbdSkin(constant uint4 &info [[buffer(0)]],
                    const device uint *lookup [[buffer(1)]],
                    const device uint4 *ctrl [[buffer(2)]],
                    const device float4 *weights [[buffer(3)]],
                    const device float *xf [[buffer(4)]],
                    const device ushort *nodes [[buffer(5)]],
                    device Vertex10 *dest [[buffer(6)]],
                    uint i [[thread_position_in_grid]]) {
    if(i>=info.y)return;
    const uint id=lookup[i];
    const float stamp=as_type<float>(info.w);
    const uint key=uint(stamp);
    const float a=stamp-float(key);
    float3 pos=xpdSample10(ctrl,weights,xf,nodes,id,key,info.z);
    if(a>0.f)pos=mix(pos,xpdSample10(ctrl,weights,xf,nodes,id,key+1u,info.z),a);
    dest[info.x+i].p_nx.xyz=pos;
}

