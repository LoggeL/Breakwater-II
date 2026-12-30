// OptiX 7.4 host pipeline. No OptiX device libraries or SDK binaries are
// redistributed. Driver entry points are resolved lazily only for --rt.
#pragma once
#include <cuda.h>
#include <optix.h>
#include <optix_function_table_definition.h>
#include <optix_stubs.h>
#include <optix_stack_size.h>
#include "Launch.h"
namespace bw {namespace beam10{
inline void require10(OptixResult r,const char* op,const char* log=""){
    if(r==OPTIX_SUCCESS)return;
    std::string err=std::string(op)+" OptiX code "+std::to_string(int(r));
    if(log&&log[0])err+="\n"+std::string(log);
    throw std::runtime_error(err);
}
#define RTX10(op) ::bw::beam10::require10((op),#op)
template<class T> inline CUdeviceptr ptr10(T* d){return reinterpret_cast<CUdeviceptr>(d);}
struct alignas(OPTIX_SBT_RECORD_ALIGNMENT) Record10{
    char header[OPTIX_SBT_RECORD_HEADER_SIZE];
};
// Static raster ranges include disabled faces. Only build ray geometry from
// distinct index triplets; keep w as reverse lookup into the original scene.
// No inter-block atomics: stable order also when two skins are coplanar.
template<bool Scatter>
static __global__ void packIndexR10(const uint4* src,uint4* dst,unsigned* offsets,unsigned size,
        const raygroup10::Face* loose,const raygroup10::Period* periods,unsigned bin){
    const unsigned i=blockIdx.x*256u+threadIdx.x;
    const unsigned warp=threadIdx.x>>5u,lane=threadIdx.x&31u;
    uint4 f=make_uint4(0,0,0,0);
    if(i<size){
        if(!loose){f=src[i];f.w=i;}
        else {
            auto a=loose[i];auto w=periods[i];
            uint4 mask=src[a.source];
            if(w.begin<=bin&&bin<=w.end&&mask.x!=mask.y&&mask.y!=mask.z&&mask.z!=mask.x)
                f=make_uint4(a.x,a.y,a.z,a.source);
        }
    }
    const bool keep=f.x!=f.y&&f.x!=f.z&&f.y!=f.z;
    const unsigned bits=__ballot_sync(0xffffffffu,keep);
    __shared__ unsigned tally[8];
    if(!lane)tally[warp]=__popc(bits);
    __syncthreads();
    if constexpr(Scatter){
        if(!keep)return;
        unsigned to=offsets[blockIdx.x]+__popc(bits&((1u<<lane)-1u));
        #pragma unroll
        for(unsigned j=0;j<8u;j++)if(j<warp)to+=tally[j];
        dst[to]=f;
    }else if(!threadIdx.x){
        unsigned n=0;
        #pragma unroll
        for(unsigned j=0;j<8u;j++)n+=tally[j];
        offsets[blockIdx.x]=n;
    }
}
// Only needed on topology changes. Prefix-scan eight warps per tile, carrying
// one total to the next tile. Reading the last slot synchronizes the stream.
static __global__ void packPrefixR10(unsigned* offsets,unsigned size){
    __shared__ unsigned sums[8];
    const unsigned lane=threadIdx.x&31u,warp=threadIdx.x>>5u;
    unsigned carry=0;
    for(unsigned base=0;base<size;base+=256u){
        const unsigned i=base+threadIdx.x;
        const unsigned count=i<size?offsets[i]:0u;
        unsigned scan=count;
        #pragma unroll
        for(unsigned k=1;k<32u;k<<=1u){
            const unsigned v=__shfl_up_sync(0xffffffffu,scan,k);
            if(lane>=k)scan+=v;
        }
        if(lane==31u)sums[warp]=scan;
        __syncthreads();
        unsigned local=carry+scan-count;
        #pragma unroll
        for(unsigned k=0;k<8u;k++){
            const unsigned total=sums[k];
            if(k<warp)local+=total;
            carry+=total;
        }
        if(i<size)offsets[i]=local;
        __syncthreads();
    }
    if(!threadIdx.x)offsets[size]=carry;
}
struct Transport10 {
    OptixDeviceContext context=nullptr;
    OptixModule module=nullptr;
    OptixProgramGroup groups[3]{};
    OptixPipeline pipeline=nullptr;
    OptixShaderBindingTable sbt{};
    OptixBuildInput input{};
    OptixAccelBuildOptions build{};
    OptixTraversableHandle scene=0;
    int lastFrame=-100,held=0;
    size_t rebuilds=0,refits=0;
    CUdeviceptr positions=0;
    unsigned flags=OPTIX_GEOMETRY_FLAG_DISABLE_ANYHIT;
    Array<Record10> records;
    Array<v3> world;
    Array<uint4> active;
    Array<unsigned> totals;
    unsigned count=0;
    Array<unsigned char> tree,scratch;
    Array<PrimaryR10> primary;
    Array<BeamsR10> rays;
    Array<TracedR10> hits;
    Array<float4> correction;
    Array<LaunchR10> params;
    #include "Moving.inl"
    Transport10()=default;
    Transport10(const Transport10&)=delete;
    Transport10& operator=(const Transport10&)=delete;
    ~Transport10(){
        if(!context)return;
        cudaDeviceSynchronize();
        if(pipeline)optixPipelineDestroy(pipeline);
        for(auto g:groups)if(g)optixProgramGroupDestroy(g);
        if(module)optixModuleDestroy(module);
        optixDeviceContextDestroy(context);
    }
    void setup(const Scene& s,const fs::path& path,int width,int height,int mode,
               const Cast10& geometry,unsigned firstFaces,unsigned actors){
        static_assert(sizeof(v3)==12 && sizeof(uint4)==16,"Geometry format mismatch");
        if(s.cfg.nt>=16777216)throw std::runtime_error("Triangle limit for RT payload");
        if(!fs::is_regular_file(path)||fs::file_size(path)<100)throw std::runtime_error("Missing build/Walk.ptx");
        std::ifstream inputFile(path,std::ios::binary);
        std::string code{std::istreambuf_iterator<char>(inputFile),std::istreambuf_iterator<char>()};
        CUDA(cudaFree(nullptr));
        RTX10(optixInit());
        OptixDeviceContextOptions options{};
        RTX10(optixDeviceContextCreate(nullptr,&options,&context));
        OptixModuleCompileOptions mo{};
        mo.maxRegisterCount=OPTIX_COMPILE_DEFAULT_MAX_REGISTER_COUNT;
        mo.optLevel=OPTIX_COMPILE_OPTIMIZATION_DEFAULT;
        mo.debugLevel=OPTIX_COMPILE_DEBUG_LEVEL_NONE;
        OptixPipelineCompileOptions po{};
        po.traversableGraphFlags=(mode==4)?OPTIX_TRAVERSABLE_GRAPH_FLAG_ALLOW_SINGLE_LEVEL_INSTANCING:OPTIX_TRAVERSABLE_GRAPH_FLAG_ALLOW_SINGLE_GAS;
        po.numPayloadValues=4;
        po.numAttributeValues=2;
        po.exceptionFlags=OPTIX_EXCEPTION_FLAG_NONE;
        po.pipelineLaunchParamsVariableName="launch10";
        po.usesPrimitiveTypeFlags=static_cast<unsigned>(OPTIX_PRIMITIVE_TYPE_FLAGS_TRIANGLE);
        char log[8192]{}; size_t len=sizeof(log)-1;
        require10(optixModuleCreateFromPTX(context,&mo,&po,code.c_str(),code.size(),log,&len,&module),"Building tracing module",log);
        OptixProgramGroupDesc desc[3]{};
        desc[0].kind=OPTIX_PROGRAM_GROUP_KIND_RAYGEN;
        desc[0].raygen.module=module;
        desc[0].raygen.entryFunctionName="__raygen__world10";
        desc[1].kind=OPTIX_PROGRAM_GROUP_KIND_MISS;
        desc[1].miss.module=module;
        desc[1].miss.entryFunctionName="__miss__world10";
        desc[2].kind=OPTIX_PROGRAM_GROUP_KIND_HITGROUP;
        desc[2].hitgroup.moduleCH=module;
        desc[2].hitgroup.entryFunctionNameCH="__closesthit__world10";
        OptixProgramGroupOptions go{};
        log[0]=0;len=sizeof(log)-1;
        require10(optixProgramGroupCreate(context,desc,3,&go,log,&len,groups),"Linking hit programs",log);
        OptixPipelineLinkOptions lo{};
        lo.maxTraceDepth=1;
        lo.debugLevel=OPTIX_COMPILE_DEBUG_LEVEL_NONE;
        len=sizeof(log)-1;log[0]=0;
        require10(optixPipelineCreate(context,&po,&lo,groups,3,log,&len,&pipeline),"Linking ray pipeline",log);
        OptixStackSizes sizes{};unsigned dcTrav=0,dcState=0,cc=0;
        Record10 host[3]{};
        for(int i=0;i<3;i++){
            RTX10(optixSbtRecordPackHeader(groups[i],&host[i]));
            RTX10(optixUtilAccumulateStackSizes(groups[i],&sizes));
        }
        RTX10(optixUtilComputeStackSizes(&sizes,1,0,0,&dcTrav,&dcState,&cc));
        RTX10(optixPipelineSetStackSize(pipeline,dcTrav,dcState,cc,mode==4?2:1));
        records.alloc(3);records.put(host);
        sbt.raygenRecord=ptr10(records.p);
        sbt.missRecordBase=ptr10(records.p+1);sbt.missRecordStrideInBytes=sizeof(Record10);sbt.missRecordCount=1;
        sbt.hitgroupRecordBase=ptr10(records.p+2);sbt.hitgroupRecordStrideInBytes=sizeof(Record10);sbt.hitgroupRecordCount=1;
        active.alloc(s.cfg.nt);totals.alloc((s.cfg.nt+255u)/256u+1u);
        if(mode==4)buildPlanR10(s,geometry,firstFaces,actors);
        else world.alloc(s.cfg.nv);
        positions=ptr10(world.p);
        input.type=OPTIX_BUILD_INPUT_TYPE_TRIANGLES;
        auto& mesh=input.triangleArray;
        mesh.vertexBuffers=&positions;
        mesh.numVertices=s.cfg.nv;
        mesh.vertexFormat=OPTIX_VERTEX_FORMAT_FLOAT3;
        mesh.vertexStrideInBytes=sizeof(v3);
        mesh.indexBuffer=ptr10(active.p);
        // Allocate once at the upper bound. Subsequent builds use live count.
        mesh.numIndexTriplets=s.cfg.nt;
        mesh.indexFormat=OPTIX_INDICES_FORMAT_UNSIGNED_INT3;
        mesh.indexStrideInBytes=sizeof(uint4);
        mesh.numSbtRecords=1;mesh.flags=&flags;
        build.buildFlags=OPTIX_BUILD_FLAG_PREFER_FAST_BUILD|OPTIX_BUILD_FLAG_ALLOW_UPDATE;
        build.operation=OPTIX_BUILD_OPERATION_BUILD;
        if(mode==4)planStorageR10(s);
        else{
        OptixAccelBufferSizes mem{};
        RTX10(optixAccelComputeMemoryUsage(context,&build,&input,1,&mem));
        tree.alloc(mem.outputSizeInBytes);
        scratch.alloc(std::max(mem.tempSizeInBytes,mem.tempUpdateSizeInBytes));
        }
        size_t area=size_t(width)*height;
        rays.alloc(area);primary.alloc(area);hits.alloc(area);correction.alloc(area);
        params.alloc(1);
        std::cout<<"RAY_TRACING OptiX "<<OPTIX_VERSION<<" triangles "<<s.cfg.nt<<" tree_MiB "<<double(tree.n+localBytes)/1048576.<<" scratch_MiB "<<double(scratch.n)/1048576.<<" stack "<<cc<<"\n";
    }
    void run(Scene s,Pass sun,Scope10 u,DeviceSoot10 soot,jetflow::Field flow,v3 *base,int mode,const Cast10& geometry,const Pose* host){
        const bool meshChanged=geometry.meshChanged;
        const int frame=int(u.plan.x),subsample=int(u.randoms.z);
        const bool chunk=mode==4&&subsample==0&&groupPlan.fresh(frame-1);
        const bool changed=!count||chunk||(subsample==0&&meshChanged);
        if(changed){
            const unsigned total=mode==4?unsigned(remaining.n):unsigned(s.cfg.nt);
            const unsigned blocks=(total+255u)/256u;
            packIndexR10<false><<<blocks,256>>>(s.tri,active.p,totals.p,total,remaining.p,periods.p,unsigned(groupPlan.lastChunk));
            CUDA(cudaGetLastError());
            packPrefixR10<<<1,256>>>(totals.p,blocks);
            CUDA(cudaGetLastError());
            packIndexR10<true><<<blocks,256>>>(s.tri,active.p,totals.p,total,remaining.p,periods.p,unsigned(groupPlan.lastChunk));
            CUDA(cudaGetLastError());
            CUDA(cudaMemcpy(&count,totals.p+blocks,sizeof count,cudaMemcpyDeviceToHost));
            if(!count||count>total)throw std::runtime_error("Invalid ray triangle count");
            input.triangleArray.numIndexTriplets=count;
            if(std::getenv("BW10_EVENTS"))std::cout<<(mode==4?"ACTIVE_RESIDUAL ":"ACTIVE_FACES ")<<count<<"/"<<total<<"\n";
        }
        bool reuse=subsample>0||
            (mode>=3&&!meshChanged&&frame==lastFrame+1&&held<5);
        const bool rebuild=changed||!reuse||mode==2||!scene;
        if(rebuild){rebuilds++;held=0;}else refits++;
        if(subsample==0)held++;
        lastFrame=frame;
        placeWorldR10<<<(unsigned(world.n)+255)/256,256>>>(s,world.p,remap.p,unsigned(world.n));
        CUDA(cudaGetLastError());
        if(mode==4)placeGroupsR10(geometry,host,frame-1,rebuild);
        else{
        build.operation=rebuild||!scene?OPTIX_BUILD_OPERATION_BUILD:OPTIX_BUILD_OPERATION_UPDATE;
        RTX10(optixAccelBuild(context,0,&build,&input,1,ptr10(scratch.p),scratch.n,ptr10(tree.p),tree.n,&scene,nullptr,0));
        }
        LaunchR10 q{scene,primary.p,rays.p,hits.p,u.dim.x,u.dim.y,active.p,mode==4?1u:0u};
        params.put(&q);
        RTX10(optixLaunch(pipeline,0,ptr10(params.p),sizeof(LaunchR10),&sbt,q.width,q.height,1));
        dim3 grid((q.width+15)/16,(q.height+15)/16),block(16,16);
        bounceR10<<<grid,block>>>(s,sun,u,soot,flow,primary.p,rays.p,hits.p,correction.p);
        CUDA(cudaGetLastError());
        resolveR10<<<grid,block>>>(primary.p,correction.p,base,q.width,q.height);
        CUDA(cudaGetLastError());
    }
};
#undef RTX10
}}

