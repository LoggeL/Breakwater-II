#pragma once
// GPU water for the fleet. Matches spectrum10.metal and sea10.metal.
// The baked RGBA16F pressure atlas and the three fresh FFT bands sample the
// same world coordinates in both camera passes. No cuFFT or host FFT required.
#include "common10.cuh"

namespace bw {
DEVICE float4 tideSample10(cudaTextureObject_t tide,float2 xy,float slice){
    return tex3D<float4>(tide,(xy.x+2048.f)*(1.f/4096.f)+.5f/384.f,
                        (xy.y+2880.f)*(1.f/4032.f)+.5f/288.f,
                        slice*(1.f/224.f)+.5f/224.f);
}

namespace wave10_detail {
constexpr unsigned n=256,bands=3,levels=9;
struct XY {
    float x,y;
    HD XY(float a,float b):x(a),y(b){}
    HD XY operator+(XY b)const{return XY(x+b.x,y+b.y);}
    HD XY operator-(XY b)const{return XY(x-b.x,y-b.y);}
    HD XY operator*(float a)const{return XY(x*a,y*a);}
    HD XY& operator+=(XY b){x+=b.x;y+=b.y;return *this;}
    HD XY& operator-=(XY b){x-=b.x;y-=b.y;return *this;}
};
DEVICE float inner(XY a,XY b){return a.x*b.x+a.y*b.y;}
DEVICE float length2(XY a){return sqrtf(inner(a,a));}
DEVICE XY xy(v3 p){return XY(p.x,p.y);}
// Metal returns half after texture filtering. Match that rounding so grazing
// rays pick the same side of a moving crest before root refinement.
DEVICE float fp16(float x){return __half2float(__float2half_rn(x));}
DEVICE float4 waterCell(cudaTextureObject_t tide,XY p,float k){
    float4 a=tideSample10(tide,make_float2(p.x,p.y),k);
    return make_float4(fp16(a.x),fp16(a.y),fp16(a.z),fp16(a.w));
}
DEVICE float bandSize(unsigned k){return k==0?947.51f:(k==1?153.73f:16.65f);}
DEVICE float bandGain(unsigned k){return k==0?3.080661f:(k==1?.800387f:.096165f);}
DEVICE XY cmul(XY a,XY b){return XY(a.x*b.x-a.y*b.y,a.x*b.y+a.y*b.x);}
DEVICE XY gaussian(unsigned index){
    float angle=2.f*PI*random01(index*109u+13u);
    float s,c;sincosf(angle,&s,&c);
    return XY(c,s)*sqrtf(-logf(fmaxf(1.e-7f,random01(index*73u+429157u))));
}
DEVICE float4 spectrum(unsigned x,unsigned y,unsigned band,float t){
    // Hermitian pairs in the positive-exponent inverse transform. Both
    // Nyquist axes and the DC term vanish. Pack both slopes in zw.
    if(x==128u||y==128u||!(x|y))return make_float4(0.f,0.f,0.f,0.f);
    XY k(float(x>128u?int(x)-256:int(x)),float(y>128u?int(y)-256:int(y)));
    float r=length2(k),low=band==0?7.36f:(band==1?7.7f:7.64f);
    float nd=inner(k,XY(.46f,-.8879f))/r;
    float envelope=expf(-sq(low/r)-sq(sq(r/77.f)))*(.16f+.84f*nd*nd)*powf(r,-3.8f);
    float amplitude=bandGain(band)*sqrtf(envelope);
    float plus=sqrtf(.09f+.91f*sq(fmaxf(nd,0.f)));
    float minus=sqrtf(.09f+.91f*sq(fmaxf(-nd,0.f)));
    XY a=gaussian(x+256u*y+65536u*band)*plus;
    XY b=gaussian(((256u-x)&255u)+256u*((256u-y)&255u)+65536u*band)*minus;
    k=k*(2.f*PI/bandSize(band));
    float s,c;sincosf(t*sqrtf(9.81f*length2(k)),&s,&c);
    XY phase(c,-s);
    XY ap=cmul(a,phase),bp=cmul(b,phase);
    XY h=XY(ap.x+bp.x,ap.y-bp.y)*amplitude;
    XY slope=cmul(h,XY(-k.y,k.x));
    return make_float4(h.x,h.y,slope.x,slope.y);
}
DEVICE float4 sum4(float4 a,float4 b){
    return make_float4(a.x+b.x,a.y+b.y,a.z+b.z,a.w+b.w);
}
DEVICE void butterflies(float4* v,unsigned ix){
    #pragma unroll
    for(unsigned step=1u;step<n;step*=2u){
        __syncthreads();
        unsigned j=ix&(step-1u),pair=ix*2u-j;
        float s,c;sincosf(PI*float(j)/float(step),&s,&c);
        float4 a=v[pair],w=v[pair+step];
        float4 b=make_float4(w.x*c-w.y*s,w.y*c+w.x*s,w.z*c-w.w*s,w.w*c+w.z*s);
        v[pair]=sum4(a,b);
        v[pair+step]=make_float4(a.x-b.x,a.y-b.y,a.z-b.z,a.w-b.w);
    }
    __syncthreads();
}
static __global__ void horizontal(float4* tmp,float t){
    __shared__ float4 v[n];
    unsigned y=blockIdx.x,band=blockIdx.y,ix=threadIdx.x;
    unsigned a=__brev(ix)>>24;
    v[ix]=spectrum(a,y,band,t);
    v[ix+128]=spectrum(a+1u,y,band,t);
    butterflies(v,ix);
    tmp[(band*n+ix)*n+y]=v[ix];
    tmp[(band*n+ix+128u)*n+y]=v[ix+128];
}
DEVICE ushort4 packed16(float x,float y,float z,float w){
    return make_ushort4(__half_as_ushort(__float2half_rn(x)),__half_as_ushort(__float2half_rn(y)),
                        __half_as_ushort(__float2half_rn(z)),__half_as_ushort(__float2half_rn(w)));
}
DEVICE void putSlope(cudaSurfaceObject_t dest,int x,int y,int layer,float4 a){
    // xzwy is height, dH/dx, dH/dy and the residual imaginary height.
    surf2DLayeredwrite(packed16(a.x,a.z,a.w,a.y),dest,x*int(sizeof(ushort4)),y,layer);
}
static __global__ void vertical(const float4* tmp,cudaSurfaceObject_t dest){
    __shared__ float4 v[n];
    unsigned x=blockIdx.x,band=blockIdx.y,ix=threadIdx.x,base=(band*n+x)*n;
    unsigned a=__brev(ix)>>24;
    v[ix]=tmp[base+a];v[ix+128]=tmp[base+a+1u];
    butterflies(v,ix);
    putSlope(dest,x,ix,band,v[ix]);
    putSlope(dest,x,ix+128u,band,v[ix+128]);
}
DEVICE float4 read16(cudaSurfaceObject_t src,int x,int y,int layer){
    ushort4 h=surf2DLayeredread<ushort4>(src,x*int(sizeof(ushort4)),y,layer);
    return make_float4(__half2float(__ushort_as_half(h.x)),__half2float(__ushort_as_half(h.y)),
                       __half2float(__ushort_as_half(h.z)),__half2float(__ushort_as_half(h.w)));
}
static __global__ void minify(cudaSurfaceObject_t src,cudaSurfaceObject_t dest,unsigned side){
    unsigned x=threadIdx.x+blockIdx.x*blockDim.x,y=threadIdx.y+blockIdx.y*blockDim.y;
    if(x>=side||y>=side)return;
    unsigned i=2u*x,j=2u*y,k=blockIdx.z;
    float4 a=sum4(read16(src,i,j,k),read16(src,i+1,j,k));
    float4 b=sum4(read16(src,i,j+1,k),read16(src,i+1,j+1,k));
    float4 v=sum4(a,b);
    surf2DLayeredwrite(packed16(v.x*.25f,v.y*.25f,v.z*.25f,v.w*.25f),
                       dest,int(x*sizeof(ushort4)),y,k);
}
} // namespace wave10_detail

class Waves10 {
    cudaArray_t tideGrid=nullptr;
    cudaMipmappedArray_t windGrid=nullptr;
    cudaSurfaceObject_t surfaces[wave10_detail::levels]{};
    DeviceWave10 tex{};
    Array<float4> spectrumTmp;
    void release() noexcept {
        if(tex.tide)cudaDestroyTextureObject(tex.tide);
        if(tex.wind)cudaDestroyTextureObject(tex.wind);
        tex=DeviceWave10{};
        for(auto& obj:surfaces){if(obj)cudaDestroySurfaceObject(obj);obj=0;}
        if(windGrid)cudaFreeMipmappedArray(windGrid);
        if(tideGrid)cudaFreeArray(tideGrid);
        windGrid=nullptr;tideGrid=nullptr;
        spectrumTmp.clear();
    }
    void pressure(const fs::path& home,const cudaChannelFormatDesc& fmt){
        constexpr size_t nx=384,ny=288,nz=224;
        auto raw=load<std::uint64_t>(home/"tidetest"/"tide10.f16",nx*ny*nz);
        auto extent=make_cudaExtent(nx,ny,nz);
        CUDA(cudaMalloc3DArray(&tideGrid,&fmt,extent));
        cudaMemcpy3DParms cp{};
        cp.srcPtr=make_cudaPitchedPtr(raw.data(),nx*sizeof(raw[0]),nx*sizeof(raw[0]),ny);
        cp.dstArray=tideGrid;cp.extent=extent;cp.kind=cudaMemcpyHostToDevice;
        CUDA(cudaMemcpy3D(&cp));
        cudaResourceDesc r{};r.resType=cudaResourceTypeArray;r.res.array.array=tideGrid;
        cudaTextureDesc t{};t.normalizedCoords=1;t.filterMode=cudaFilterModeLinear;
        t.readMode=cudaReadModeElementType;
        t.addressMode[0]=t.addressMode[1]=t.addressMode[2]=cudaAddressModeClamp;
        CUDA(cudaCreateTextureObject(&tex.tide,&r,&t,nullptr));
    }
    void spectrum(const cudaChannelFormatDesc& fmt){
        using namespace wave10_detail;
        spectrumTmp.alloc(n*n*bands);
        auto extent=make_cudaExtent(n,n,bands);
        CUDA(cudaMallocMipmappedArray(&windGrid,&fmt,extent,levels,cudaArrayLayered|cudaArraySurfaceLoadStore));
        for(unsigned l=0;l<levels;l++){
            cudaArray_t mip=nullptr;
            CUDA(cudaGetMipmappedArrayLevel(&mip,windGrid,l));
            cudaResourceDesc r{};r.resType=cudaResourceTypeArray;r.res.array.array=mip;
            CUDA(cudaCreateSurfaceObject(&surfaces[l],&r));
        }
        cudaResourceDesc r{};r.resType=cudaResourceTypeMipmappedArray;r.res.mipmap.mipmap=windGrid;
        cudaTextureDesc t{};t.normalizedCoords=1;t.readMode=cudaReadModeElementType;
        t.addressMode[0]=t.addressMode[1]=cudaAddressModeWrap;
        t.addressMode[2]=cudaAddressModeClamp;
        t.filterMode=cudaFilterModeLinear;t.mipmapFilterMode=cudaFilterModeLinear;
        t.minMipmapLevelClamp=0.f;t.maxMipmapLevelClamp=float(levels-1);
        CUDA(cudaCreateTextureObject(&tex.wind,&r,&t,nullptr));
    }
public:
    Waves10()=default;
    Waves10(const Waves10&)=delete;
    Waves10& operator=(const Waves10&)=delete;
    ~Waves10(){release();}
    void init(const fs::path& home){
        release();
        cudaChannelFormatDesc fmt=cudaCreateChannelDesc(16,16,16,16,cudaChannelFormatKindFloat);
        try{pressure(home,fmt);spectrum(fmt);}
        catch(...){release();throw;}
    }
    void update(float seconds){
        using namespace wave10_detail;
        if(!tex.wind)throw std::runtime_error("Waves10::init is required before update");
        horizontal<<<dim3(n,bands),128>>>(spectrumTmp.p,seconds);
        vertical<<<dim3(n,bands),128>>>(spectrumTmp.p,surfaces[0]);
        for(unsigned l=1;l<levels;l++){
            const unsigned side=n>>l,tile=(side+15u)/16u;
            minify<<<dim3(tile,tile,bands),dim3(16,16)>>>(surfaces[l-1],surfaces[l],side);
        }
        CUDA(cudaGetLastError());
    }
    DeviceWave10 sample()const{return tex;}
};
} // namespace bw

namespace bw {
namespace wave10_detail {
DEVICE v3 oceanMode(cudaTextureObject_t wind,int layer,XY p,float radius){
    float size=bandSize(layer);
    float lod=log2f(fmaxf(.01f,radius*256.f/size));
    float4 a=tex2DLayeredLod<float4>(wind,p.x/size+.5f/256.f,p.y/size+.5f/256.f,layer,lod);
    return v3(fp16(a.x),fp16(a.y),fp16(a.z));
}
DEVICE XY oceanSlope(cudaTextureObject_t wind,XY p,float t,float radius,XY current){
    XY sh(grain(v3(p.x*.00283f,p.y*.00283f,t*.037f))-.5f,
          grain(v3(p.x*.00383f,p.y*.00383f,19.f+t*.0151f))-.5f);
    XY offset=sh*98.f;
    v3 a=oceanMode(wind,0,p+offset,radius*.85f);
    XY q=p+offset*.67f-current*.46f+XY(a.y,a.z)*11.f;
    v3 b=oceanMode(wind,1,q,radius*.74f);
    v3 c=oceanMode(wind,2,q+XY(a.y+b.y,a.z+b.z)*2.1f,radius*.7f);
    return (XY(a.y,a.z)+XY(b.y,b.z)*.765f+XY(c.y,c.z)*.745f)*(1.02f+.58f*sh.x+.178f*a.x);
}
// Only the height channel of wind10 is used for crossings. The visible
// normals come from the three filtered bands in the transform above.
DEVICE float windHeight(XY p,float t){
    XY d(.501f,-.8655f);
    float h=0.f,len=144.f,amp=.748f,ch=1.f;
    #pragma unroll
    for(int k=0;k<6;k++){
        float w=2.f*PI/len;
        float phase=w*inner(p,d)-t*sqrtf(9.81f*w)+k*1.713f;
        float s,c;sincosf(phase,&s,&c);
        h+=amp*(s+.149f*s*s);
        p-=d*(amp*c*.75f);
        float m=.345f+sinf(7.21f*k)*.97f;
        ch=-ch;
        d=XY(cosf(m*ch+1.314f),-sinf(m*ch+1.314f));
        len*=.638f;amp*=.708f;
    }
    return h;
}
DEVICE float planet(v3 eye,v3 ray){
    if(ray.z>=-.00001f)return 1.e15f;
    float q=ray.z*ray.z-eye.z*(1.f/3185500.f)*(1.f-ray.z*ray.z);
    if(q<0.f)return 1.e15f;
    return 2.f*eye.z/(sqrtf(q)-ray.z);
}
DEVICE v3 submerged(const Scope10& u,v3 eye,v3 ray,float limit,v3 body,float localHeight){
    float t=u.stamp.z;
    float d=fmaxf(.1f,localHeight-eye.z);
    float fade=.34f*smooth(49.f,142.f,t)+.66f*smooth(77.f,183.f,t);
    float upward=smooth(-.86f,.57f,ray.z);
    float surface=expf(-d*.0054f);
    v3 blue=mix(v3(.003f,.022f,.038f),v3(.036f,.163f,.232f),upward*upward*surface);
    v3 waterLight=v3(.0009f,.008f,.016f)+blue*(.34f+.654f*surface);
    float sun=powf(sat(dot(ray,u.sun.d)),13.f);
    waterLight+=v3(.051f,.149f,.158f)*(sun*surface);
    v3 pp=eye+ray*fminf(limit,2020.f);
    float shaft=grain(v3(pp.x*.006f-pp.z*.004f,pp.y*.006f+pp.z*.003f,t*.064f));
    waterLight*=.837f+.31f*shaft;
    // Diffuse shafts projected through the moving surface. Accumulation
    // stops at the near hull so the background never shines through steel.
    float range=fminf(1930.f,limit);
    float bands=0.f;
    v3 sunAxis=v3(.413f,-.351f,0.f);
    for(int k=0;k<4;k++){
        v3 o=eye+ray*(range*(.085f+.243f*k));
        o=o-sunAxis*o.z;
        v3 u=v3(o.x*.0094f+t*.012f,o.y*.0072f-t*.0026f,t*.013f);
        float broad=grain(u),fine=grain(u*3.1f+v3(.63f*broad,.19f*t,-.28f));
        bands+=smooth(.41f,.84f,broad*.729f+fine*.271f)*.25f;
    }
    float veil=(.385f+.615f*upward)*smooth(16.f,115.f,d);
    waterLight*=.92f+.08f*shaft+.087f*bands;
    waterLight+=v3(.0019f,.015f,.024f)*(.18f+bands)*veil*smooth(0.f,1020.f,range);
    v3 color=waterLight;
    if(limit<1.e5f){
        float depth=fmaxf(0.f,localHeight*(1.f-smooth(58.f,200.f,limit))-pp.z);
        v3 a(expf(-limit*.00126f),expf(-limit*.00059f),expf(-limit*.000525f));
        v3 c=body*v3(.137f,.578f,.742f)*expf(-depth*.00095f);
        c*=.93f+.13f*bands;
        v3 steel=mix(c,v3(.006f,.026f,.037f),.148f*fade);
        color=waterLight*(v3(1.f)-a)+steel*a*1.8f;
        float shine=sq(sat(1.f-depth*.00216f));
        color+=v3(.01f,.033f,.038f)*(shine*(.5f+.5f*shaft));
    }
    // Suspended specks remain tied to the same four world-space shells.
    #pragma unroll
    for(int i=0;i<4;i++){
        float dist=17.f+18.52f*i*i;
        v3 sp=(eye+ray*dist)*(1.f/(.56f+.5f*i));
        sp.z+=t*(.09f+.02f*i);
        sp.x-=.22f*sinf(t*.34f+float(i));
        int ix=__float2int_rd(sp.x),iy=__float2int_rd(sp.y);
        unsigned h=unsigned(ix)*31571u+unsigned(iy)*112579u;
        float r=random01(h+9037u);
        XY v(sp.x-ix-(.173f+.613f*random01(h)),sp.y-iy-(.173f+.613f*random01(h+371u)));
        float air=expf(-inner(v,v)*(195.f+i*55.f))*(1.f-smooth(.32f,.92f,fabsf(sinf(sp.z+r*431.f))));
        color+=v3(.008f,.025f,.03f)*(air*(.19f+.81f*r)*float(r>.93f));
    }
    return color*(1.16f-.632f*fade);
}
DEVICE float shortCap(XY p,float h,float t){
    if(t<5.7f||h<19.f)return 0.f;
    XY q(p.x-5.67f*t,p.y+t*(66.81f-.157f*t));
    float low=grain(v3(q.x*.052f,q.y*.052f,t*.613f));
    float high=grain(v3(q.x*.196f+.98f*low,q.y*.145f,t*1.263f));
    return smooth(5.7f,9.3f,t)*smooth(19.f,52.f,h)*(2.68f*low+1.23f*high-1.955f);
}
DEVICE float heightAt(cudaTextureObject_t tide,XY p,float slice,float t,bool wet){
    float z=wet?waterCell(tide,p,slice).x:0.f;
    return z+windHeight(p,t)+shortCap(p,z,t);
}
DEVICE float safeInverse(float q){
    return 1.f/(fabsf(q)>.00001f?q:copysignf(.00001f,q));
}
// Begin BOREWATER. These isolated footprints are kilometres beyond the
// principal flood. The closest point on the moving, wetted strip sets the
// phase of the outgoing gravity wave and the lifetime of entrained air.
namespace barrelWave10 {
struct Strip {
    float first,mid,dt,x,y,ux,uy,halfLength,breadth,mass,vx,vy;
};
static __device__ __constant__ Strip paths[11]={
    {10.464125f,10.844483f,0.005443f,-3817.920936f,-51.296561f,-0.974608f,-0.223919f,63.463417f,10.608263f,1.f,-3.663435f,0.318693f},
    {9.052021f,9.159542f,0.002696f,-3393.693068f,-58.992472f,-0.903539f,0.428506f,33.718641f,3.269247f,0.39f,-3.599787f,0.445546f},
    {9.234616f,9.373783f,0.003026f,-3223.798747f,-80.881382f,-0.995055f,0.099328f,39.626279f,4.159876f,0.34f,-3.344464f,0.434163f},
    {9.409373f,9.485499f,0.004911f,-3600.148345f,-391.418467f,-0.022485f,0.999747f,13.506882f,3.297312f,0.22f,-3.826147f,-0.186532f},
    {9.509343f,9.618083f,0.001671f,-3385.737187f,14.976664f,-0.3636f,0.931555f,15.185446f,15.f,0.41f,-3.494806f,0.638145f},
    {9.727783f,9.858468f,0.002681f,-3469.519491f,220.648219f,-0.847815f,-0.530292f,30.633394f,15.f,0.47f,-3.503771f,0.803357f},
    {10.113273f,10.215283f,0.003409f,-3488.078048f,-6.556139f,-0.95477f,0.297345f,16.144662f,15.f,0.42f,-3.447743f,0.520961f},
    {10.337199f,10.405126f,0.002462f,-3573.496845f,122.424741f,-0.373945f,-0.927451f,23.022789f,11.807699f,0.33f,-3.759312f,0.783432f},
    {11.98619f,11.992805f,0.000019f,-4022.383195f,-169.241844f,-0.761449f,-0.648225f,21.568111f,3.819007f,0.29f,-4.0676f,0.263533f},
    {12.540185f,12.625181f,0.001578f,-3828.317441f,-59.913259f,0.003651f,0.999993f,13.688262f,15.f,0.63f,-3.601397f,0.38612f},
    {17.195954f,17.280975f,0.000868f,-4979.600549f,53.619314f,-0.995151f,0.098363f,75.667223f,12.795614f,1.04f,-4.426076f,0.599699f},
};
struct Wash {float height,foam,gx,gy,shade;};
DEVICE bool inFootprints(float x,float y,float t){
    return t>9.052f && t<25.f && y>-614.f && y<451.f &&
           ((t<20.25f && x>-4250.f && x<-2920.f) ||
            (t>17.195f && x>-5330.f && x<-4620.f));
}
// A ray samples at most a handful of strips. Build a conservative mask
// only once for all the steps, so untouched water takes its normal path.
DEVICE unsigned candidates(float x,float y,float t,float margin){
    if(!inFootprints(x,y,t))return 0u;
    int start=x<-4490.f?10:0;
    int stop=start==10?11:10;
    unsigned mask=0u;
    for(int k=start;k<stop;k++){
        Strip s=paths[k];
        float age=t-s.first;
        if(age<=0.f || age>7.5f)continue;
        float px=x-s.x-s.vx*age,py=y-s.y-s.vy*age;
        float arc=px*s.ux+py*s.uy;
        float reach=s.breadth+34.f+age*16.f+margin;
        if(fabsf(arc)<=s.halfLength+reach&&fabsf(px*s.uy-py*s.ux)<=reach)mask|=1u<<k;
    }
    return mask;
}
DEVICE Wash field(float x,float y,float t,unsigned mask){
    Wash w={0.f,0.f,0.f,0.f,0.f};
    while(mask!=0u){
        unsigned k=unsigned(__ffs(mask)-1);
        mask&=mask-1u;
        Strip s=paths[k];
        float age=t-s.first;
        float px=x-s.x-s.vx*age,py=y-s.y-s.vy*age;
        float arc=px*s.ux+py*s.uy;
        float edge=fmaxf(-s.halfLength,fminf(s.halfLength,arc));
        float a=t-s.mid-s.dt*edge;
        if(a<=0.f)continue;
        float dx=px-edge*s.ux,dy=py-edge*s.uy;
        float d=sqrtf(dx*dx+dy*dy+2.25f);
        float mass=s.mass;
        float radius=.63f*s.breadth+(7.4f+5.7f*mass)*a+(3.6f+6.9f*mass)*(1.f-expf(-4.3f*a));
        float spread=2.76f+1.93f*mass+.46f*a;
        if(d>radius+4.f*spread)continue;
        // Erode the fronts along the strip rather than drawing a circular ring.
        float fold=sinf(.184f*px-.116f*py+.88f*a);
        float rag=sinf(.068f*px+.273f*py+.7f*fold-1.42f*a);
        float corr=.46f*fold+.54f*rag;
        float q=(d-radius+2.41f*corr)/spread;
        float fade=smooth(0.f,.174f,a)*(1.f-smooth(3.45f,7.44f,age));
        float core=1.f-smooth(-1.25f,.54f,q);
        float front=expf(-q*q*.78f);
        float trough=expf(-(q+1.89f)*(q+1.89f)*.76f);
        float back=expf(-(q+3.68f)*(q+3.68f)*1.13f);
        float gain=mass*fade*(1.9f+.35f*corr)*expf(-.242f*a);
        w.height+=gain*(front-.51f*trough+.35f*back-.22f*core);
        float derivative=gain*(-1.56f*q*front+.775f*(q+1.89f)*trough-.791f*(q+3.68f)*back)/(spread*d);
        w.gx+=dx*derivative;
        w.gy+=dy*derivative;
        float air=fade*(.37f+.63f*mass)*expf(-.278f*a)*(.88f+.22f*corr);
        w.foam=fmaxf(w.foam,air*(.59f*core+.59f*front+.36f*back));
        w.shade=fmaxf(w.shade,fade*mass*(.28f*core+.11f*front)*expf(-1.36f*a));
    }
    return w;
}
DEVICE Wash sampleWash(float x,float y,float t){
    return field(x,y,t,candidates(x,y,t,0.f));
}
// Tear persistent froth into filaments with the current. Avoid steering
// the ocean's colour, reflectance or tide vector outside of the wake.
DEVICE float froth(v3 p,float t,float foam){
    if(foam<.009f)return 0.f;
    float px=p.x+3.46f*t,py=p.y-.73f*t;
    v3 pos(.128f*px,.137f*py,.095f*p.z+.37f*t);
    float eddy=grain(pos);
    v3 bent(.52f*px+.095f*py+2.6f*eddy,.44f*py-.094f*px+1.88f*eddy,.12f*p.z+.77f*t);
    float curl=grain(bent);
    float lace=grain(bent*2.35f+v3(1.2f*curl));
    float bubbles=.41f*(eddy-.5f)+.41f*(curl-.5f)+.27f*(lace-.5f);
    return foam*(.22f+1.49f*smooth(-.21f,.164f,bubbles));
}
} // namespace barrelWave10
// Diffracted contact waves tied to the same sampled drum as the primary hit.
// Work in the tilted drum frame. Short wind waves scatter off the rim, then
// drift downwind. Wetting vanishes as the pressure front clears the deck.
namespace bellRipple10 {
struct Water {float h,u,v;};
DEVICE Water sample(float x,float y,float z,float t,float4 bell,float4 axis){
    Water empty={0.f,0.f,0.f};
    x-=bell.x;y-=bell.y;z-=bell.z;
    if(fabsf(x)>5.5f||fabsf(y)>5.5f||fabsf(z)>1.87f||axis.z<.39f)return empty;
    float height=x*axis.x+y*axis.y+z*axis.z;
    float hwet=smooth(-1.01f,-.351f,height)*(1.f-smooth(.57f,.96f,height));
    if(hwet<.0005f)return empty;
    float r=sqrtf(fmaxf(.002f,x*x+y*y+z*z-height*height));
    float off=r-1.566f;
    if(off>3.64f||off<-.56f)return empty;
    float d=fmaxf(0.f,off);
    float ax=x/r,ay=y/r;
    float gust=.55f*ax-.84f*ay;
    float head=.18f+.65f*smooth(-.9f,.61f,-gust)+.17f*smooth(.1f,1.35f,fabsf(bell.w));
    float crossWind=.844f*ax+.53f*ay;
    float swell=sinf(t*3.925f+4.31f*crossWind+gust*.86f);
    float sm=sinf(t*5.841f+.87f*swell-9.17f*gust+3.19f*crossWind);
    float run=1.f+.77f*gust-.15f*crossWind;
    float phase=d*(11.7f-.61f*gust)-10.71f*t+3.61f*gust+1.11f*swell;
    float wave=.7f*cosf(phase)+.3f*sinf(phase*1.72f-t*2.7f+1.45f*sm);
    float closeRate=1.f-smooth(.27f,3.54f,d);
    float slide=hwet*(.75f+.25f*sm)*(.89f+.11f*swell);
    float caress=.061f*expf(-d*10.18f)*(.75f+.47f*head);
    float ridge=(.0119f+.0287f*head)*wave*expf(-d*(1.46f-.58f*gust))*closeRate;
    float edge=expf(-d*(4.12f+.91f*sm-.82f*run));
    Water outv={(ridge+caress)*slide,slide*edge*head,edge*hwet*.35f};
    return outv;
}
DEVICE barrelWave10::Wash detail(v3 p,float t,float4 bell,float4 axis,float pixel){
    barrelWave10::Wash outv={0.f,0.f,0.f,0.f,0.f};
    if(pixel>.29f)return outv;
    Water g=sample(p.x,p.y,p.z,t,bell,axis);
    if(g.u<=0.f)return outv;
    float e=fmaxf(.018f,pixel*.73f);
    float fx=sample(p.x+e,p.y,p.z,t,bell,axis).h-sample(p.x-e,p.y,p.z,t,bell,axis).h;
    float fy=sample(p.x,p.y+e,p.z,t,bell,axis).h-sample(p.x,p.y-e,p.z,t,bell,axis).h;
    float cover=1.f-smooth(.067f,.28f,pixel);
    v3 flow=v3(p.x-bell.x-.22f*t,p.y-bell.y+.49f*t,(p.z-bell.z)*.58f+t*.42f);
    float foam=.58f*grain(flow*4.85f)+.29f*grain(flow*14.63f)+.13f*grain(flow*33.1f);
    float norm=.5f*cover/e;
    outv.gx=fx*norm;
    outv.gy=fy*norm;
    outv.foam=cover*smooth(.414f,.716f,foam)*smooth(.021f,.43f,g.u)*.695f;
    // Short tangential wakes and the thin, broken aerated seam.
    float lead=.61f*grain(flow*8.15f)+.39f*grain(flow*2.7f);
    float pearls=grain(flow*67.32f+v3(1.38f*lead,.91f*foam,.16f*t));
    float surf=smooth(.0081f,.12f,g.u)*smooth(.21f,.65f,.4f*lead+.28f*foam+.32f*pearls);
    float line=smooth(.062f,.316f,g.v)*(.46f+.54f*lead);
    float rim=cover*(.667f*surf+.37f*line)*smooth(.28f,.61f,.54f*pearls+.46f*foam);
    outv.foam=fmaxf(outv.foam,rim);
    outv.gx+=(pearls-.5f)*.38f*surf;
    outv.gy+=(lead-.5f)*.43f*surf;
    outv.shade=cover*g.v*(.93f+.6f*lead);
    return outv;
}
} // namespace bellRipple10

// End BOREWATER.
DEVICE float locate(v3 eye,v3 r,float end,float slice,float clock,cudaTextureObject_t tide,bool wet,float4 bell,float4 axis){
    float len=planet(eye,r);
    float high=wet?164.f:3.74f;
    if(eye.z<1550.f||wet){
        float lo=0.f,hi=fminf(4.8e4f,end);
        if(eye.z>high){if(r.z>=0.f)return len;lo=(high-eye.z)/r.z;}
        if(r.z<0.f)hi=fminf(hi,(-36.f-eye.z)/r.z);
        else if(r.z>.0001f)hi=fminf(hi,(high-eye.z)/r.z);
        if(wet){
            float rx=safeInverse(r.x),ry=safeInverse(r.y);
            float ax=(-2049.f-eye.x)*rx,ay=(-2881.f-eye.y)*ry;
            float bx=(2049.f-eye.x)*rx,by=(1153.f-eye.y)*ry;
            float enter=fmaxf(lo,fmaxf(fminf(ax,bx),fminf(ay,by)));
            float leave=fminf(hi,fminf(fmaxf(ax,bx),fmaxf(ay,by)));
            // An oblique lens outside the pressure grid can already be
            // under the water where the ray enters. The atlas has no side
            // wall. Include the analytic wind band in the first bracket.
            float windLo=eye.z>3.74f && r.z<0.f ? (3.74f-eye.z)/r.z:0.f;
            if(leave<=enter || (r.z<0.f && eye.z+r.z*enter < -3.74f)){
                wet=false;lo=windLo;
            }else{
                lo=r.z<0.f || eye.z<=3.74f ? fminf(enter,windLo):enter;
                if(r.z>=0.f || eye.z+r.z*leave < -3.74f)hi=leave;
            }
        }
        // The extra strip is offshore. Include its freeboard, then sample
        // the same height at the bracket and during root refinement.
        unsigned rail=0u;
        if(clock>9.05f&&clock<25.f&&r.z<-.00001f&&eye.z>0.f){
            v3 crossing=eye-r*(eye.z/r.z);
            rail=barrelWave10::candidates(crossing.x,crossing.y,clock,-6.6f/r.z);
            float top=(6.6f-eye.z)/r.z;
            if(rail&&top<lo)lo=top>0.f?top:0.f;
        }
        float x=lo,prev=x,lastGap=0.f;
        float denom=1.f/fmaxf(.11f,(wet?3.29f:.377f)*length2(xy(r))+fabsf(r.z));
        float reach=wet?smooth(5.7f,9.3f,clock)*(1.f-smooth(52.f,172.f,eye.z)):0.f;
        if(wet)reach=fmaxf(reach,smooth(-.48f,-.26f,clock)*(1.f-smooth(1.25f,2.5f,clock))*
                           smooth(8.f,24.f,eye.z)*(1.f-smooth(95.f,240.f,eye.z)));
        int budget=88+int(36.f*reach);
        // A grazing lens can see hundreds of metres through the trough
        // before the bore. Do not stop at the old 124 m wind-only limit.
        if(wet && clock>26.f && clock<39.f && eye.z<17.f && r.z<.14f)budget=701;
        if(hi>lo)for(int j=0;j<budget;j++){
            v3 p=eye+r*x;
            float z=wet?waterCell(tide,xy(p),slice).x:0.f;
            if(rail)z+=barrelWave10::field(p.x,p.y,clock,rail).height;
            z+=bellRipple10::sample(p.x,p.y,p.z,clock,bell,axis).h;
            float gap=p.z-z;
            if(gap<4.2f||(clock>5.7f&&z>19.f&&gap<5.5f))
                gap-=windHeight(xy(p),clock)+shortCap(xy(p),z,clock);
            if(gap<0.f){
                float a=prev,b=x,fa=lastGap,fb=gap;
                #pragma unroll 1
                for(int k=0;k<6;k++){
                    float m=(a+b)*.5f;
                    v3 q=eye+r*m;
                    float fm=q.z-heightAt(tide,xy(q),slice,clock,wet);
                    if(rail)fm-=barrelWave10::field(q.x,q.y,clock,rail).height;
                    fm-=bellRipple10::sample(q.x,q.y,q.z,clock,bell,axis).h;
                    if(fm>0.f){a=m;fa=fm;}else{b=m;fb=fm;}
                }
                if(reach>0.f)return blend(a,b,sat(fa/fmaxf(.000001f,fa-fb)));
                return .5f*(a+b);
            }
            prev=x;lastGap=gap;
            float step=fmaxf(wet?(gap>5.f?4.f:1.f):.47f,denom*fmaxf(.001f,gap-(gap>4.2f?2.82f:0.f)));
            if(reach>0.f&&p.z>3.32f&&gap>2.65f&&x>32.f){
                float margin=reach*smooth(3.32f,5.f,p.z)*smooth(2.65f,4.6f,gap);
                margin*=smooth(32.f,68.f,x)*smooth(20.f,75.f,hi-x);
                step=fmaxf(step,margin*(18.f-12.3f*smooth(1.7f,5.6f,z)));
            }
            // The final partial step matters at a floating hull. Otherwise
            // the quantized march leaves dry horizontal shelves in the keel.
            // If the entire interval to the first opaque hit was dry, never
            // let the flat-sea fallback overwrite that known foreground.
            if(x>=hi){if(end==hi)return 1.e9f;break;}
            x=fminf(hi,x+step);
        }
    }
    if(len<5.e4f&&len<end+405.f){
        float h=windHeight(xy(eye+r*len),clock);
        return fmaxf(.001f,len-h/fmaxf(.05f,-r.z));
    }
    return len;
}
// Manual equivalent of the Metal comparison sampler. The orthographic
// light pass stores distance in metres rather than normalized 48 km depth.
DEVICE float visibilityLayer10(const Pass& light,v3 P,v3 N,float nl){
    const View& cam=light.cam;
    float px=1.f/cam.focal;
    float4 q=cam.project(P+N*(px*.89f));
    float edge=fminf(fminf(q.x,q.y),fminf(cam.width-q.x,cam.height-q.y));
    if(edge<4.f||q.z<=0.f)return 1.f;
    float dist=depth(light.z[int(q.x)+cam.width*int(q.y)]);
    float spread=fminf(2.5f,.85f+.0084f*fmaxf(0.f,q.z-dist)/px);
    float z=q.z-px*(.244f+1.18f*(1.f-nl));
    float sum=0.f;
    #pragma unroll
    for(int y=0;y<2;y++){
        #pragma unroll
        for(int x=0;x<2;x++){
            float s=q.x+(x-.5f)*spread-.5f,t=q.y+(y-.5f)*spread-.5f;
            int i=int(s),j=int(t);
            const u64* key=light.z+i+cam.width*j;
            float a=blend(float(depth(key[0])>=z),float(depth(key[1])>=z),s-i);
            float b=blend(float(depth(key[cam.width])>=z),float(depth(key[cam.width+1])>=z),s-i);
            sum+=blend(a,b,t-j);
        }
    }
    return sum*.25f;
}
DEVICE float visibility(const Pass& light,v3 P,v3 N,float nl){
    float wide=visibilityLayer10(light,P,N,nl);
    if(light.localSun.w<=0.f)return wide;
    float deck=visibilityLayer10(deckLight10(light),P,N,nl);
    return blend(wide,deck,light.localSun.w);
}
DEVICE v3 reflectedSky(const Scene& scene,const Sun& sun,v3 dir){
    float u=.5f-(atan2f(dir.y,dir.x)+sun.rotation)*(.5f/PI);
    float v=.5f+asinf(fminf(1.f,fmaxf(-1.f,dir.z)))/PI;
    v3 rgb=from4(tex2D<float4>(scene.env,u,v))*(sun.sky*.65f);
    return rgb/(1.f+.065f*lum(rgb))*v3(.97f,.989f,1.02f);
}
DEVICE v3 ocean(const Scope10& u,const Scene& s,const Pass& light,DeviceWave10 sea,
                v3 p,v3 r,float hit,bool wet,float4& mirror,float4& incident){
    float t=u.stamp.z,slice=u.stamp.w;
    float pixel=fmaxf(.01f,hit/u.camera.focal);
    float4 a=wet?waterCell(sea.tide,xy(p),slice):make_float4(0.f,0.f,0.f,0.f);
    XY flow(a.z,a.w);
    XY swell=oceanSlope(sea.wind,xy(p),t,pixel,flow),grad=swell;
    if(wet&&fabsf(p.x)<2051.f&&p.y>-2890.f&&p.y<1161.f){
        XY dx(6.6f,0.f),dy(0.f,7.5f);
        grad.x+=(waterCell(sea.tide,xy(p)+dx,slice).x-waterCell(sea.tide,xy(p)-dx,slice).x)/13.2f;
        grad.y+=(waterCell(sea.tide,xy(p)+dy,slice).x-waterCell(sea.tide,xy(p)-dy,slice).x)/15.f;
    }
    barrelWave10::Wash spray=barrelWave10::sampleWash(p.x,p.y,t);
        barrelWave10::Wash collar=bellRipple10::detail(p,t,u.bell,u.axis,pixel);
        spray.gx+=collar.gx;spray.gy+=collar.gy;spray.shade+=collar.shade;
    grad.x+=spray.gx;grad.y+=spray.gy;
    spray.foam=barrelWave10::froth(p,t,spray.foam);
    if(spray.foam>a.y)a.y=spray.foam;
    XY litGrad=grad;
    if(t>5.7f&&a.x>19.f){
        XY dx(1.35f,0.f),dy(0.f,1.35f);
        XY slope(shortCap(xy(p)+dx,a.x,t)-shortCap(xy(p)-dx,a.x,t),
                 shortCap(xy(p)+dy,a.x,t)-shortCap(xy(p)-dy,a.x,t));
        litGrad+=slope*.37f;
    }
    v3 normal=unit(v3(-litGrad.x,-litGrad.y,1.f));
    float nv=sat(dot(normal,-r)),nl=sat(dot(normal,u.sun.d));
    v3 refl=r-normal*(2.f*dot(r,normal));
    float openWater=smooth(.018f,.123f,refl.z);
    refl.z=fabsf(refl.z);
    v3 sky=reflectedSky(s,u.sun,refl);
    float shift=grain(v3((p.x-t*3.9f)*.0061f,(p.y+t*3.9f)*.0061f,13.8f));
    sky=mix(sky,u.sun.ambient,.18f+.36f*smooth(2.f,24.f,pixel));
        // The tall breaker hides the strip of bright sky reflected by
        // the nearer ripples. Trace the specular direction in the sampled
        // sea. A cone widens with distance so no atlas cell becomes a step.
        if(wet && t>26.f && t<39.f && hit<700.f && refl.y>-.11f && refl.z<.92f && a.x<11.f){
            float cover=0.f;
            float drift=4.f;
            float snow=0.f;
            for(int j=0;j<22;j++){
                v3 probe=p+refl*drift;
                float4 layer=waterCell(sea.tide,xy(probe),slice);
                float w=smooth(-1.f,.96f,(layer.x-probe.z)/(.81f+.046f*drift));
                w*=smooth(2.5f,14.f,layer.x);
                float best=fmaxf(w-cover,0.f);
                snow+=best*layer.y;
                cover+=best;
                drift=drift*1.112f+5.9f;
                if(probe.z>81.f||cover>.999f)break;
            }
            float ao=cover*(1.f-smooth(417.f,700.f,hit))*smooth(-.11f,.28f,refl.y)*(1.f-smooth(.71f,.918f,refl.z))*(1.f-smooth(6.f,11.f,a.x));
            v3 face=v3(.018f,.062f,.091f)*(.77f+.47f*shift)+v3(.13f,.181f,.206f)*snow;
            sky=mix(sky,face,(.718f+.125f*shift)*ao);
        }
    float fresnel=.022f+.87f*pow5(1.f-nv);
    v3 halfway=unit(u.sun.d-r);
    float rough=.117f+.115f*smooth(1.f,16.f,pixel);
    float q=rough*rough;
    float gloss=q/(PI*sq(1.f+(q-1.f)*sq(sat(dot(normal,halfway))))+.000001f);
    float lit=visibility(light,p,normal,nl);
    float v=.612f+.388f*lit;
    v3 blueWater=v3(.013f,.054f,.072f)*(.63f+.31f*nl+.28f*shift);
    blueWater=mix(blueWater,sky,fresnel)*v;
    blueWater+=u.sun.color*(gloss*lit*fresnel*.32f);
    blueWater*=1.f-spray.shade;
    float bore=wet?smooth(4.14f,9.3f,t)*smooth(.72f,4.6f,a.x)*
                         smooth(.44f,1.90f,-a.w+.23f*fabsf(a.z)):0.f;
    v3 result=blueWater;
    if(bore<.999f){
        v3 drift(p.x-a.z*1.7f-3.1f*t,p.y-a.w*1.7f+3.66f*t,p.z+t*2.88f);
        float q1=grain(drift*.076f);
        float q2=grain(drift*.213f);
        float q3=grain(drift*.577f);
        float mod=.48f*q1+.32f*q2+.2f*q3;
        float crest=smooth(.203f,.405f,length2(litGrad));
        float local=a.y*(.67f+.81f*mod);
        float coverage=smooth(.11f,.86f,local+.69f*(mod-.47f)*a.y);
        float abroad=smooth(.29f,.485f,length2(grad))*smooth(.44f,.76f,mod);
        float foam=fmaxf(abroad*.8f,fmaxf(coverage,.235f*crest*mod));
            foam=fmaxf(foam,collar.foam);
        // Use the same warped coordinates as the long FFT band. Fade this
        // distant detail over the impact field and when subpixel at the horizon.
        float capView=smooth(.071f,.238f,-r.z)*smooth(971.f,2580.f,hit);
        float agitated=a.y+.083f*fabsf(a.x)+.065f*(fabsf(a.z)+fabsf(a.w));
        capView*=(1.f-smooth(.026f,.31f,agitated))*(1.f-smooth(10.f,23.f,pixel));
        if(capView>.001f){
            XY axis=XY(.46f,-.8879f);
            XY sh(grain(v3(p.x*.00283f,p.y*.00283f,t*.037f))-.5f,
                  grain(v3(p.x*.00383f,p.y*.00383f,19.f+t*.0151f))-.5f);
            XY offset=sh*98.f;
            XY at=xy(p)+offset;
            float footprint=pixel*.85f;
            v3 peak=oceanMode(sea.wind,0,at,footprint);
            v3 lee=oceanMode(sea.wind,0,at+axis*12.f,footprint);
            v3 rear=oceanMode(sea.wind,0,at-axis*12.f,footprint);
            // A rise and fall 12 m either side of the wind axis locates
            // a crest. The downwind slope biases foam toward its steep face.
            float ridge=peak.x-.5f*(lee.x+rear.x);
            float steep=inner(XY(rear.y,rear.z)-XY(lee.y,lee.z),axis);
            float face=inner(XY(peak.y,peak.z),axis);
            float cresting=.49f*ridge+.11f*peak.x+1.17f*steep-1.42f*face;
            // Break the line with the second FFT band, filtering out the
            // shortest ripples before they can flicker over a single pixel.
            XY chopAt=xy(p)+offset*.67f-flow*.46f+XY(peak.y,peak.z)*11.f;
            v3 ripple=oceanMode(sea.wind,1,chopAt,fmaxf(2.05f,pixel*.84f));
            float chop=ripple.x-.74f*inner(XY(ripple.y,ripple.z),axis);
            float fray=1.f-smooth(2.f,8.f,pixel);
            float gust=.81f*(shift-.5f)+.53f*sh.x-.29f*sh.y;
            float rip=1.11f*chop+fray*.31f*(q1-.5f);
            float sharp=smooth(.245f,.74f,cresting+.86f*rip+.38f*gust);
            float edge=smooth(-.06f,.56f,cresting+.64f*rip+.18f*gust);
            // White water drawn off the preceding crest, spread over the rear face.
            v3 nextWave=oceanMode(sea.wind,0,at+axis*24.f,footprint);
            float trail=.60f*lee.x-.245f*(peak.x+nextWave.x)
                       +1.17f*inner(XY(peak.y,peak.z)-XY(nextWave.y,nextWave.z),axis)-1.42f*inner(XY(lee.y,lee.z),axis);
            float spent=smooth(.08f,.69f,trail+.35f*rip+.22f*gust);
            float fleck=sat(.78f+1.34f*gust+1.56f*rip);
            fleck*=1.f+.77f*(q2-.5f)*(1.f-smooth(.71f,3.8f,pixel));
            // Bound the apparent path length through the foam at grazing angles.
            float path=.49f/fmaxf(.556f,-r.z);
            float cap=(1.f-expf(-path*(.273f*sharp+.046f*edge+.068f*spent)*fleck))*capView;
            foam=fmaxf(foam,cap);
        }
        v3 froth=mix(v3(.214f,.304f,.334f),v3(.716f,.798f,.811f),.64f*nl+.335f*q1);
        result=mix(result,froth*v,sat(foam));
        openWater*=1.f-sat(foam);
    }
    if(bore>.001f){
        XY dir=flow*rsqrtf(inner(flow,flow)+.07f);
        float profile=-inner(dir,grad-swell);
        float h=a.x;
        float high=smooth(21.f,50.f,h);
        float lip=high*(1.f-smooth(.14f,1.04f,profile));
        float spilling=smooth(10.f,41.f,h)*smooth(-.69f,.18f,profile);
        float x=p.x-5.67f*t;
        float y=p.y+t*(66.81f-.157f*t);
        float z=p.z;
        float broad=grain(v3(.018f*x-.009f*y,.017f*y+.012f*x,.011f*z+.35f*t));
        float bend=24.f*(broad-.5f)+swell.x*1.12f;
        v3 q1(.105f*(x+bend+.173f*z),.044f*y+.006f*z,.05f*z+.64f*t);
        float shear=grain(q1);
        v3 q2(.425f*(x+.152f*z+.43f*bend+4.82f*shear),
              .202f*y+.061f*z+2.7f*broad,.175f*z+.89f*t+.94f*shear);
        float ribbon=grain(q2);
        v3 axis(.56f*swell.x,.56f*swell.y,.74f*shear);
        float broken=grain(q2*v3(3.21f,3.349f,4.742f)+v3(1.4f*ribbon)+axis);
        float detail=1.f-smooth(.23f,1.41f,pixel);
        float fleck=(broken-.5f)*detail;
        XY wrinkle=swell+(litGrad-grad)*.43f;
        float edgeMist=sat(inner(wrinkle,XY(1.1f,1.43f))+.38f)-.38f;
        float folds=.38f*(shear-.5f)+.42f*(ribbon-.5f)+.51f*fleck+.22f*edgeMist;
        float white=smooth(.079f,.89f,lip*(.51f+.49f*broad)+spilling*
                (.19f*a.y+.46f*(broad-.5f)+.59f*folds+.027f));
        float lace=smooth(.11f,.36f,folds+.18f*(shear-.5f)+.08f*(broad-.5f));
        float foam=sat(white*(.31f+.22f*ribbon+.29f*fleck+.36f*edgeMist)+.135f*lace*spilling+.023f*spilling);
        v3 froth=mix(v3(.182f,.297f,.326f),v3(.745f,.844f,.853f),
                  sat(.12f+.63f*nl+.29f*shear+.23f*fleck));
        v3 blue=mix(blueWater,v3(.018f,.119f,.144f)*v,
                  smooth(6.f,35.f,h)*(.19f+.23f*lip+.21f*broad));
        blue*=.864f+.19f*shear+.19f*fleck;
        blue+=v3(.031f,.072f,.081f)*(spilling*fmaxf(.14f,.36f+folds+.225f*broad+.29f*edgeMist));
        result=mix(result,mix(blue,froth*v,foam),bore);
    }
    float visible=fresnel*v*openWater*(1.f-bore)*(1.f-spray.shade);
    incident=with4(sky+u.sun.color*(gloss*lit*.32f/v),1.f);
    mirror=with4(refl,visible);
    return result;
}
} // namespace wave10_detail

// ray is normalized and limit is the Euclidean opaque hit distance in metres.
// Forward the resulting distance to translucent passes, including aerosol.
DEVICE v3 water10(const Scope10& u,const Scene& s,const Pass& light,v3 eye,v3 ray,
                  float& limit,v3 bg,DeviceWave10 sea,float4& mirror,float4& incident){
    float slice=u.stamp.w,t=u.stamp.z;
    bool wet=u.counts.w>0 && slice>.001f&&slice<222.99f;
    float level=wet?wave10_detail::waterCell(sea.tide,wave10_detail::xy(eye),slice).x:0.f;
    // The rays through a port can already be in the entrained foam
    // while the centre of the lens is still above the free surface.
    // Keep the first opaque hit for transmission and for the bubble pass.
    const bool bore=wet && u.randoms.w>-.58f && u.randoms.w<1.98f && eye.z-level<6.f;
    float clearance=eye.z-level;
    const float solid=limit;
    const v3 object=bg;
    if(bore){
        clearance-=wave10_detail::windHeight(wave10_detail::xy(eye),t)+wave10_detail::shortCap(wave10_detail::xy(eye),level,t);
        if(clearance<=.055f)return wave10_detail::submerged(u,eye,ray,limit,bg,level);
    }else if(eye.z<level-1.6f)return wave10_detail::submerged(u,eye,ray,limit,bg,level);
    float hit=wave10_detail::locate(eye,ray,limit,slice,t,sea.tide,wet,u.bell,u.axis);
    v3 haze(.436f,.564f,.67f);
    if(hit>limit||hit>=1.e9f){
        if(limit>1.e6f){
            float angle=ray.z+sqrtf(fmaxf(0.f,eye.z)/3185500.f);
            bg=mix(haze,bg,smooth(-.035f,.138f,angle));
        }else if(limit>22000.f)bg=mix(bg,haze,1.f-expf(-(limit-22000.f)*.00007f));
    }else{
        limit=hit;
        v3 p=eye+hit*ray;
        v3 color=wave10_detail::ocean(u,s,light,sea,p,ray,hit,wet,mirror,incident);
        float fog=1.f-expf(-powf(hit*(1.f/21400.f),1.511f));
        bg=mix(color,haze,fog);
        mirror.w*=(1.f-fog)*smooth(.6f,3.8f,eye.z-level);
    }
    if(bore){
        // Attenuate the surface inside the near focus of an immersed lens.
        // Transmission uses unmodified triangle depth. Nearer geometry still
        // occludes the moving suspended layer when fully submerged.
        float ext=smooth(.055f,1.76f,clearance)*smooth(.34f,3.8f,hit);
        if(ext<1.f){
            v3 through=wave10_detail::submerged(u,eye,ray,solid,object,level);
            bg=mix(through,bg,ext);
            mirror.w*=ext;
            if(ext<.99999f)limit=fminf(solid,fmaxf(limit,6.52f));
        }
    }else if(eye.z<level+2.5f)bg=mix(wave10_detail::submerged(u,eye,ray,limit,bg,level),
                               bg,smooth(-1.6f,2.5f,eye.z-level));
    return bg;
}
} // namespace bw
