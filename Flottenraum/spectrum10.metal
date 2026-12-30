// Deep-water wind sea. A separate stochastic travelling-wave spectrum for
// each spatial band, evolved in phase, then transformed to height and slopes.
constant float3 oceanSizes10=float3(947.51f,153.73f,16.65f);
constant float3 oceanScales10=float3(3.080661f,.800387f,.096165f);
inline float2 cmul10(float2 a,float2 b){return float2(a.x*b.x-a.y*b.y,a.x*b.y+a.y*b.x);}
inline float4 product10(float4 a,float2 b){return float4(cmul10(a.xy,b),cmul10(a.zw,b));}
inline float2 gauss10(uint index){
    float angle=2.f*M_PI_F*rnd10(index*109u+13u);
    return sqrt(-log(max(1.e-7f,rnd10(index*73u+429157u))))*float2(cos(angle),sin(angle));
}
inline float4 spectrum10(uint x,uint y,uint band,float t){
    if(x==128u||y==128u||!(x|y))return float4(0.f);
    float2 k=float2(x>128u?int(x)-256:int(x),y>128u?int(y)-256:int(y));
    float size=oceanSizes10[band],r=length(k);
    float low=band==0?7.36f:(band==1?7.7f:7.64f);
    float nd=dot(k,float2(.46f,-.8879f))/r;
    float envelope=exp(-square10(low/r)-square10(square10(r/77.f)))*(.16f+.84f*nd*nd)*pow(r,-3.8f);
    float amplitude=oceanScales10[band]*sqrt(envelope);
    float plus=sqrt(.09f+.91f*square10(max(nd,0.f)));
    float minus=sqrt(.09f+.91f*square10(max(-nd,0.f)));
    float2 a=gauss10(x+256u*y+65536u*band)*plus;
    float2 b=gauss10(((256u-x)&255u)+256u*((256u-y)&255u)+65536u*band)*minus;
    k*=2.f*M_PI_F/size;
    float time=t*sqrt(9.81f*length(k));
    float2 ph=float2(cos(time),-sin(time));
    float2 h=(cmul10(a,ph)+cmul10(b,ph)*float2(1.f,-1.f))*amplitude;
    return float4(h,cmul10(h,float2(-k.y,k.x)));
}
inline void fft10(threadgroup float4 *v,uint ix){
    for(uint step=1u;step<256u;step*=2u){
        threadgroup_barrier(mem_flags::mem_threadgroup);
        uint inner=ix&(step-1u),pair=ix*2u-inner;
        float phase=M_PI_F*inner/step;
        float4 a=v[pair],b=product10(v[pair+step],float2(cos(phase),sin(phase)));
        v[pair]=a+b;v[pair+step]=a-b;
    }
    threadgroup_barrier(mem_flags::mem_threadgroup);
}
kernel void horizontal10(device float4 *tmp [[buffer(0)]],constant float &t [[buffer(1)]],uint ix [[thread_index_in_threadgroup]],uint3 gid [[threadgroup_position_in_grid]]){
    threadgroup float4 v[256];
    uint y=gid.x,band=gid.y;
    uint a=reverse_bits(ix)>>24;
    v[ix]=spectrum10(a,y,band,t);
    v[ix+128]=spectrum10(a+1,y,band,t);
    fft10(v,ix);
    tmp[(band*256u+ix)*256u+y]=v[ix];
    tmp[(band*256u+ix+128u)*256u+y]=v[ix+128];
}
kernel void vertical10(const device float4 *tmp [[buffer(0)]],texture2d_array<half,access::write> field [[texture(0)]],
    uint ix [[thread_index_in_threadgroup]],uint3 gid [[threadgroup_position_in_grid]]){
    threadgroup float4 v[256];
    uint x=gid.x,band=gid.y,base=(band*256u+x)*256u;
    uint a=reverse_bits(ix)>>24;
    v[ix]=tmp[base+a];v[ix+128]=tmp[base+a+1];
    fft10(v,ix);
    field.write(half4(v[ix].xzwy),uint2(x,ix),band);
    field.write(half4(v[ix+128].xzwy),uint2(x,ix+128),band);
}
inline float3 oceanMode10(texture2d_array<half> wind,int k,float2 p,float dx){
    constexpr sampler repeatWave(coord::normalized,address::repeat,filter::linear,mip_filter::linear);
    float w=oceanSizes10[k];
    float lod=log2(max(.01f,dx*256.f/w));
    return float3(wind.sample(repeatWave,p/w+(.5f/256.f),uint(k),level(lod)).xyz);
}
inline float2 oceanSlope10(texture2d_array<half> wind,float2 p,float t,float dx,float2 current){
    float2 sh=float2(noise10(float3(p*.00283f,t*.037f)),noise10(float3(p*.00383f,19.f+t*.0151f)))-.5f;
    float2 offset=sh*98.f;
    float2 pos=p+offset;
    float3 a=oceanMode10(wind,0,pos,dx*.85f);
    float2 q=p+offset*.67f-current*.46f+a.yz*11.f;
    float3 b=oceanMode10(wind,1,q,dx*.74f);
    float3 c=oceanMode10(wind,2,q+(a.yz+b.yz)*2.1f,dx*.7f);
    return (a.yz+b.yz*.765f+c.yz*.745f)*(1.02f+.58f*sh.x+.178f*a.x);
}
