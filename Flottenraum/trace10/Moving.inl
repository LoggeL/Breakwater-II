// BLAS lifetimes follow solver states. Transforms alone only touch the IAS.
// All calls run on the render stream, so scratch can be reused between builds.
struct MovingR10 {
    raygroup10::Epoch shape;
    CUdeviceptr vertices=0;
    OptixBuildInput input{};
    OptixTraversableHandle handle=0;
    Array<unsigned char> data;
};
raygroup10::Plan groupPlan;
std::unique_ptr<MovingR10[]> entries;
Array<unsigned> remap;
Array<raygroup10::Face> remaining;
Array<raygroup10::Period> periods;
Array<OptixInstance> instances;
OptixBuildInput instanceSet{};
OptixAccelBuildOptions instanceFlags{};
std::vector<OptixInstance> top;
size_t localBuilds=0,localUpdates=0,localBytes=0;
void buildPlanR10(const Scene& s,const Cast10& geometry,unsigned firstFaces,unsigned actors){
    const unsigned total=s.cfg.nt;
    // The setup pass runs once. It reads the final indices after permanent
    // cutouts and crew binding, before any transient visibility change.
    std::vector<uint4> original(total),groups(total);
    std::vector<unsigned> owner(s.cfg.nv);
    CUDA(cudaMemcpy(original.data(),s.tri,total*sizeof(uint4),cudaMemcpyDeviceToHost));
    CUDA(cudaMemcpy(owner.data(),s.object,owner.size()*sizeof(unsigned),cudaMemcpyDeviceToHost));
    geometry.rayLayout10(groupPlan,original.data(),groups.data(),owner.data(),total,firstFaces,s.cfg.nv,actors);
    remap.attach(groupPlan.vertices);remaining.attach(groupPlan.loose);periods.attach(groupPlan.periods);
    active.put(groups.data());
    world.alloc(remap.n);
    groupPlan.vertices.clear();groupPlan.vertices.shrink_to_fit();
    groupPlan.loose.clear();groupPlan.loose.shrink_to_fit();
    groupPlan.periods.clear();groupPlan.periods.shrink_to_fit();
}
void planStorageR10(const Scene& s){
    const auto& groups=groupPlan.sections;
    const unsigned n=unsigned(groups.size());
    top.resize(n);
    entries.reset(new MovingR10[n]);
    size_t maxTemp=0;
    for(unsigned i=0;i<n;++i){
        auto &e=entries[i];
        const auto &g=groups[i];
        e.vertices=i?ptr10(s.verts):positions;
        e.input=input;
        auto& m=e.input.triangleArray;
        m.vertexBuffers=&e.vertices;
        m.numVertices=i?s.cfg.nv:unsigned(world.n);
        m.vertexStrideInBytes=i?sizeof(Vertex):sizeof(v3);
        m.indexBuffer=ptr10(active.p+g.first);
        m.numIndexTriplets=g.count;
        OptixAccelBufferSizes mem{};
        RTX10(optixAccelComputeMemoryUsage(context,&build,&e.input,1,&mem));
        maxTemp=std::max(maxTemp,std::max(mem.tempSizeInBytes,mem.tempUpdateSizeInBytes));
        e.data.alloc(mem.outputSizeInBytes);
        localBytes+=mem.outputSizeInBytes;
    }
    instances.alloc(n);
    instanceSet.type=OPTIX_BUILD_INPUT_TYPE_INSTANCES;
    instanceSet.instanceArray.instances=ptr10(instances.p);
    instanceSet.instanceArray.numInstances=n;
    instanceFlags.buildFlags=OPTIX_BUILD_FLAG_PREFER_FAST_BUILD;
    instanceFlags.operation=OPTIX_BUILD_OPERATION_BUILD;
    OptixAccelBufferSizes mem{};
    RTX10(optixAccelComputeMemoryUsage(context,&instanceFlags,&instanceSet,1,&mem));
    tree.alloc(mem.outputSizeInBytes);
    scratch.alloc(std::max(mem.tempSizeInBytes,maxTemp));
    std::cout<<"RAY_GROUPS "<<n<<" local "<<s.cfg.nt-groups[0].count<<" residual "<<remaining.n<<" worldVertices "<<world.n<<"\n";
}
void placeGroupsR10(const Cast10& geometry,const Pose *host,unsigned frame,bool rebuild){
    const auto& layout=groupPlan.sections;
    const Pose identity{make_float4(1,0,0,0),make_float4(0,1,0,0),make_float4(0,0,1,0)};
    entries[0].input.triangleArray.numIndexTriplets=count;
    for(unsigned i=0;i<layout.size();i++){
        auto &e=entries[i];
        const auto &g=layout[i];
        bool update=i?geometry.shapeChanged10(e.shape,g):true;
        if(!e.handle||update){
            build.operation=(!e.handle||(!i&&rebuild))?OPTIX_BUILD_OPERATION_BUILD:OPTIX_BUILD_OPERATION_UPDATE;
            if(i){if(build.operation==OPTIX_BUILD_OPERATION_BUILD)++localBuilds;else ++localUpdates;}
            RTX10(optixAccelBuild(context,0,&build,&e.input,1,ptr10(scratch.p),scratch.n,ptr10(e.data.p),e.data.n,&e.handle,nullptr,0));
        }
        // OptixInstance uses row-major affine matrices. As for Metal, an
        // inactive (zero basis) object receives a valid but invisible pose.
        const Pose& t=i?host[g.body]:identity;
        const float det=dot(from4(t.a),cross(from4(t.b),from4(t.c)));
        bool enabled=std::abs(det)>1.e-10f&&geometry.activePatch10(g,frame);
        auto &instance=top[i];
        std::memcpy(instance.transform,enabled?&t:&identity,sizeof(Pose));
        instance.visibilityMask=enabled?255u:0u;
        instance.instanceId=g.first;
        instance.flags=OPTIX_INSTANCE_FLAG_DISABLE_TRIANGLE_FACE_CULLING|OPTIX_INSTANCE_FLAG_DISABLE_ANYHIT;
        instance.traversableHandle=e.handle;
    }
    instances.put(top.data());
    RTX10(optixAccelBuild(context,0,&instanceFlags,&instanceSet,1,ptr10(scratch.p),scratch.n,ptr10(tree.p),tree.n,&scene,nullptr,0));
}

