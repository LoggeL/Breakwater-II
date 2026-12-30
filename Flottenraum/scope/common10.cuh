#pragma once
// Shared CUDA stage interface. Header files are included by renderer10.cu.
#include "../light10.cuh"
#include <vector>
#include <filesystem>
#include <algorithm>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <cstdint>
#include <cstring>
#include <memory>
#include <cmath>
#include <cuda_fp16.h>
namespace bw {
namespace fs=std::filesystem;
struct Event10{float4 a,b,rgbGain,info;};
static_assert(sizeof(Event10)==64,"event record");
// GPU calls see device events. Host setup calls get a pointer to a host array
// (16 rounds, then 32 impacts, then 32 muzzles). counts.x,y,z are live.
struct Scope10 {
    View camera,shadow;
    Sun sun;
    uint4 dim,plan;
    float4 stamp,weather;
    uint4 counts;
    float4 randoms;
    float4 bell,axis;
    const Event10 *events;
};
struct DeviceWave10{cudaTextureObject_t tide=0,wind=0;};
struct DeviceSoot10{cudaTextureObject_t field=0,pulse=0;};
template<class T> struct Array{
    T* p=nullptr; size_t n=0;
    Array()=default;
    Array(const Array&)=delete;
    Array& operator=(const Array&)=delete;
    ~Array(){clear();}
    void clear(){if(p)cudaFree(p);p=nullptr;n=0;}
    void alloc(size_t m){clear();n=m;if(n)CUDA(cudaMalloc((void**)&p,n*sizeof(T)));}
    void put(const T* host){if(n)CUDA(cudaMemcpy(p,host,n*sizeof(T),cudaMemcpyHostToDevice));}
    void attach(const std::vector<T>& data){alloc(data.size());put(data.data());}
    void input(const fs::path& path,size_t count);
};
template<class T> std::vector<T> load(const fs::path& path,size_t n){
    if(fs::file_size(path)!=n*sizeof(T))throw std::runtime_error("Size mismatch in "+path.string());
    std::ifstream f(path,std::ios::binary);
    std::vector<T> v(n);
    if(!f.read((char*)v.data(),n*sizeof(T)))throw std::runtime_error("Cannot read "+path.string());
    return v;
}
template<class T> void Array<T>::input(const fs::path& path,size_t count){attach(load<T>(path,count));}
} // namespace bw

