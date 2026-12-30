// The base mesh is immutable on disk. A small basis of the production P9 and
// XPBD states is reconstructed into vertex memory at the start of a frame.
// Vertex normals are corrected from strained tangents in the deck shader.
kernel void buckling10(const device Vertex10 *rest [[buffer(0)]],device Vertex10 *world [[buffer(1)]],
    const device uint *root [[buffer(2)]],const device uint *slot [[buffer(3)]],const device packed_half3 *table [[buffer(4)]],
    constant float4 *weights [[buffer(5)]],constant uint4 &layout [[buffer(6)]],uint x [[thread_position_in_grid]]){
    if(x>=layout.x)return;
    uint id=layout.y+x;
    uint layer=layout.z==0?root[id]:(id<7745567u?0u:(id<7923236u?1u:2u));
    if(layer>=layout.w)return; // Deck movers are independent of the crushed hull.
    float4 w=weights[layer];
    uint j=slot[x];
    float3 d=mix(float3(table[uint(w.x)+j]),float3(table[uint(w.y)+j]),w.z);
    Vertex10 v=rest[x];v.p_nx.xyz+=d;
    world[id]=v;
}
kernel void distortion10(const device float4 *rest [[buffer(0)]],device Vertex10 *world [[buffer(1)]],
         const device float4 *bend [[buffer(2)]],constant float4 &meta [[buffer(3)]],uint x [[thread_position_in_grid]]){
    if(x>=uint(meta.y))return;
    float4 v=rest[x],d=bend[x];
    world[uint(meta.x)+x].p_nx.xyz=v.xyz+d.xyz*(1.f-smoothstep(d.w,d.w+7.f,meta.z));
}
