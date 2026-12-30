// nvcc -O3 -std=c++17 -arch=sm_86 --use_fast_math flowtest/bench.cu -o flowtest/bench.exe
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include "../flow10.cuh"
#include <vector>
#include <cstdio>
#include <algorithm>
#include <cstdlib>
#include <chrono>

namespace {
constexpr int N=96*24*24;
constexpr int M=12;
constexpr int F=96;
void ok(cudaError_t r,const char* s){if(r!=cudaSuccess)throw std::runtime_error(std::string(s)+": "+cudaGetErrorString(r));}
void require(bool b,const char* what){if(!b)throw std::runtime_error(what);}
__global__ void inspect(jetflow::Field f,float4* buffer){
    int i=blockDim.x*blockIdx.x+threadIdx.x;
    if(i<N){
        float x=float(i%24-12)*.165f,y=float((i/24)%24-12)*.165f,z=float(i/(24*24))/96.f;
        float2 a=f.sample(x,y,z,4),b=f.sample(x,y,z,5);
        buffer[i]={a.x,a.y,b.x,b.y};
    }else if(i==N){
        for(int p=0;p<M;++p){
            float z[12]={0.f,.06f,.15f,.25f,.40f,.50f,.65f,.82f,.95f,1.f,1.1f,-.1f};
            float2 q=f.sample(0.f,0.f,z[p],4);
            float2 c=f.sample(4.f,0.f,z[p],4);
            buffer[i+p]={q.x,q.y,c.x,c.y};
        }
    }
}
using Sample=std::vector<float4>;
Sample readback(const jetflow::Solver& solver,float4* d) {
    Sample v(N+M);
    inspect<<<(N+M+127)/128,128>>>(solver.field(),d);
    ok(cudaGetLastError(),"inspect");
    ok(cudaMemcpy(v.data(),d,(N+M)*sizeof(float4),cudaMemcpyDeviceToHost),"download");
    return v;
}
inline double light(float d,float t){return d*t*t;}
double delta(const Sample& a,const Sample& b) {
    double d=0;
    for(int i=0;i<N;++i){
        auto x=a[i],y=b[i];
        d+=fabs(light(x.x,x.y)-light(y.x,y.y));
    }
    return d/N;
}
void validate(const Sample& v) {
    for(auto x:v)require(x.x>=0&&x.x<=1&&x.y>=0&&x.y<=1&&x.z>=0&&x.z<=1&&x.w>=0&&x.w<=1,"invalid or unbounded state");
    for(int i=N;i<N+M;++i)require(v[i].z==0&&v[i].w==0,"spill outside nozzle");
    for(int i=N+9;i<N+M;++i)require(v[i].x==0&&v[i].y==0,"spill outside trace interval");
}
}
int main(){
    try{
        int id=0;ok(cudaGetDevice(&id),"device");
        cudaDeviceProp dev={};ok(cudaGetDeviceProperties(&dev,id),"properties");
        using Clock=std::chrono::steady_clock;
        jetflow::Solver sim;
        float4* buf=nullptr;
        ok(cudaMalloc(reinterpret_cast<void**>(&buf),(N+M)*sizeof(float4)),"probes");
        auto t=Clock::now();
        sim.init();
        ok(cudaDeviceSynchronize(),"preroll");
        const auto initMS=std::chrono::duration<double,std::milli>(Clock::now()-t).count();
        Sample first=readback(sim,buf);validate(first);
        sim.advance(0.f);
        require(delta(first,readback(sim,buf))==0.,"dt=0 must preserve state");
        Sample last=first;
        double temporal=0,distinct=0,hot[9]={},den[9]={},minmass=1.e10,maxmass=0;
        for(int frame=0;frame<32;++frame){
            sim.advance(1.f/24.f);
            Sample v=readback(sim,buf);validate(v);
            temporal+=delta(v,last)/32;
            double m=0;
            for(int i=0;i<N;++i){
                auto x=v[i];
                distinct+=fabs(light(x.x,x.y)-light(x.z,x.w))/(32*N);
                m+=x.x;
            }
            minmass=std::min(minmass,m);maxmass=std::max(maxmass,m);
            for(int i=0;i<9;++i){
                den[i]+=v[i+N].x/32.;hot[i]+=v[i+N].y/32.;
            }
            last.swap(v);
        }
        // Time only transport, no probe downloads and no CPU warmup.
        cudaEvent_t a,b;ok(cudaEventCreate(&a),"start");ok(cudaEventCreate(&b),"end");
        ok(cudaEventRecord(a),"start record");
        for(int i=0;i<F;++i)sim.advance(1.f/24.f);
        ok(cudaEventRecord(b),"stop record");ok(cudaEventSynchronize(b),"timing");
        float ms=0;ok(cudaEventElapsedTime(&ms,a,b),"elapsed");
        ok(cudaEventDestroy(a),"destroy a");ok(cudaEventDestroy(b),"destroy b");
        validate(readback(sim,buf));
        sim.free();sim.init();
        double reset=delta(first,readback(sim,buf));
        sim.free();ok(cudaFree(buf),"release");
        std::printf("GPU %s, grid %d x %d x %d, dt 1/%d, Field %zu bytes\n",dev.name,
            jetflow::flow_detail::NX,jetflow::flow_detail::NY,jetflow::flow_detail::NZ,
            jetflow::flow_detail::STEPS,sizeof(jetflow::Field));
        std::printf("Preroll %.3f ms, %.4f ms/24fps frame over %d frames. Target 15 ms.\n",initMS,ms/F,F);
        std::printf("Spatial density extent max/min %.5f, temporal MAD %.6f, seed MAD %.6f, reset %.9g\n",maxmass/minmass,temporal,distinct,reset);
        std::printf("Mean center density:");for(auto d:den)std::printf(" %.4f",d);
        std::printf("\nMean center temperatures at z=0,.06,.15,.25,.40,.50,.65,.82,.95:");
        for(auto h:hot)std::printf(" %.4f",h);std::printf("\n");
        require(minmass>0 && maxmass/minmass<1.6,"unstable integrated plume");
        require(temporal>1.e-5 && temporal<.12 && distinct>1.e-4,"frozen, flickering or synchronized plumes");
        require(reset<1.e-6,"unrepeatable initial plume");
        require(hot[0]>.65 && hot[5]>.22 && hot[6]>.10 && hot[8]<.20,"bad thermal span");
        std::printf("PASS\n");
    }catch(const std::exception& e){std::fprintf(stderr,"FAIL: %s\n",e.what());return 2;}
    return 0;
}
