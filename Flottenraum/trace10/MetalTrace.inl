// Optional secondary illumination. Build using the exact dynamic vertex/index
// buffers used for raster visibility, refit each additional shutter sample.
id<MTLComputePipelineState> bakePositions,testRays,rollSpec;
id<MTLBuffer> traceWorld,surfaceR,raysR,returnsR,deltaR,buildTraceScratch;
MTLPrimitiveAccelerationStructureDescriptor *traceDesc;
id<MTLAccelerationStructure> traceTree;
// The rasterizer hides a group by writing 0,0,0 triangles. They have
// zero area but can accumulate millions of boxes on a single deck vertex.
// A stable gather preserves the original primitive ID for material lookup.
id<MTLBuffer> traceIndices,traceSources;
uint32_t tracePrims=0;
void indexTrace10(){
    auto input=(const uint32_t*)index.contents;
    auto packed=(uint32_t*)traceIndices.contents;
    auto source=(uint32_t*)traceSources.contents;
    uint32_t n=0,total=uint32_t(cfg.nt+tailTriangles);
    for(uint32_t i=0;i<total;i++){
        uint32_t x=input[3*i],y=input[3*i+1],z=input[3*i+2];
        if(x==y||y==z||z==x)continue;
        source[n]=i;
        packed[3*n]=x;packed[3*n+1]=y;packed[3*n+2]=z;n++;
    }
    ensure(n>0&&n<=total,"No active triangles");
    auto shape=(MTLAccelerationStructureTriangleGeometryDescriptor*)traceDesc.geometryDescriptors.firstObject;
    shape.triangleCount=n;
    traceDesc.geometryDescriptors=@[shape];
    tracePrims=n;
    if(std::getenv("BW10_EVENTS"))std::cerr<<"ACTIVE_FACES "<<n<<"/"<<total<<"\n";
}
int traceTick=-100;
int reuseCount=0;
bool meshChanged=false;
size_t traceBuilds=0,traceRefits=0;
#include "Tiers.inl"
void allocateTrace10(){
    const size_t area=size_t(W())*H();
    auto scratch=[&](size_t n)->id<MTLBuffer>{
        auto p=[d newBufferWithLength:n options:MTLResourceStorageModePrivate];
        ensure(p!=nil,"RT surface allocation failed");return p;
    };
    if(opt.rayMode!=4)traceWorld=scratch((verts.length/sizeof(Vertex10))*12);
    surfaceR=scratch(area*6*16);
    raysR=scratch(area*5*16);
    returnsR=scratch(area*4*16);
    deltaR=scratch(area*16);
    auto shape=[MTLAccelerationStructureTriangleGeometryDescriptor descriptor];
    shape.vertexBuffer=traceWorld;
    shape.vertexStride=12;shape.vertexBufferOffset=0;
    shape.indexType=MTLIndexTypeUInt32;
    traceIndices=buffer((cfg.nt+tailTriangles)*12);
    traceSources=buffer((cfg.nt+tailTriangles)*4);
    if(opt.rayMode==4){deriveTiers10();return;}
    shape.indexBuffer=traceIndices;shape.indexBufferOffset=0;
    shape.opaque=YES;
    shape.triangleCount=cfg.nt+tailTriangles;
    traceDesc=[MTLPrimitiveAccelerationStructureDescriptor descriptor];
    traceDesc.usage=MTLAccelerationStructureUsagePreferFastBuild | MTLAccelerationStructureUsageRefit;
    traceDesc.geometryDescriptors=@[shape];
    MTLAccelerationStructureSizes sizes=[d accelerationStructureSizesWithDescriptor:traceDesc];
    traceTree=[d newAccelerationStructureWithSize:sizes.accelerationStructureSize];
    ensure(traceTree!=nil,"Cannot allocate hardware acceleration structure");
    buildTraceScratch=scratch(std::max(sizes.buildScratchBufferSize,sizes.refitScratchBufferSize));
    std::cout<<"RAY_TRACING Metal "<<shape.triangleCount<<" triangles, structure "<<sizes.accelerationStructureSize/1048576.
             <<" MiB, scratch "<<buildTraceScratch.length/1048576.<<" MiB\n";
}
void hardware10(id<MTLCommandBuffer> cb,Uniform10 u,int k){
    if(k==0){
        if(opt.rayMode==4){
            bool chunk=rayLayout.fresh(u.plan.x-1);
            if(!tracePrims||meshChanged||chunk)gatherTiers10();
        }else if(!tracePrims||meshChanged)indexTrace10();
    }
    auto geo=[cb computeCommandEncoder];
    [geo setComputePipelineState:bakePositions];
    [geo setBuffer:verts offset:0 atIndex:0];[geo setBuffer:root offset:0 atIndex:1];
    [geo setBuffer:pose offset:k*bodies()*sizeof(Pose10) atIndex:2];
    [geo setBuffer:traceWorld offset:0 atIndex:3];
    if(opt.rayMode==4)[geo setBuffer:residualIndices10 offset:0 atIndex:4];
    [geo dispatchThreads:MTLSizeMake(traceWorld.length/12,1,1) threadsPerThreadgroup:MTLSizeMake(256,1,1)];
    [geo endEncoding];
    if(opt.rayMode==4)encodeTiers10(cb,u,k);else{
    id<MTLAccelerationStructureCommandEncoder> build=[cb accelerationStructureCommandEncoder];
    bool reuse=k>0;
    if(k==0&&opt.rayMode==3&&reuseCount<5&&int(u.plan.x)==traceTick+1&&!meshChanged)reuse=true;
    if(reuse&&opt.rayMode!=2){
        [build refitAccelerationStructure:traceTree descriptor:traceDesc destination:nil scratchBuffer:buildTraceScratch scratchBufferOffset:0];
        traceRefits++;
    }else{
        [build buildAccelerationStructure:traceTree descriptor:traceDesc scratchBuffer:buildTraceScratch scratchBufferOffset:0];
        reuseCount=0;
        traceBuilds++;
    }
    [build endEncoding];
    }
    meshChanged=false;
    traceTick=int(u.plan.x);
    if(k==0)reuseCount++;
    u.transport.x=2.f;
    exposure(cb,u,k);
    auto trace=[cb computeCommandEncoder];
    [trace setBuffer:surfaceR offset:0 atIndex:0];[trace setBuffer:raysR offset:0 atIndex:1];
    [trace setBuffer:returnsR offset:0 atIndex:2];[trace setAccelerationStructure:traceTree atBufferIndex:3];
    [trace setBytes:&u length:sizeof(u) atIndex:4];
    [trace setBuffer:traceSources offset:0 atIndex:5];
    if(opt.rayMode==4){
        [trace setBuffer:sourceStart10 offset:0 atIndex:6];
        for(auto& child:sections10)[trace useResource:child.tree usage:MTLResourceUsageRead];
    }
    run(trace,testRays,W(),H());
    auto e=[cb computeCommandEncoder];
    [e setBuffer:verts offset:0 atIndex:0];[e setBuffer:root offset:0 atIndex:1];
    [e setBuffer:pose offset:k*bodies()*sizeof(Pose10) atIndex:2];[e setBytes:&u length:sizeof(u) atIndex:3];
    [e setBuffer:tri offset:0 atIndex:4];[e setBuffer:materials offset:0 atIndex:5];
    [e setBuffer:surfaceR offset:0 atIndex:6];[e setBuffer:raysR offset:0 atIndex:7];
    [e setBuffer:events offset:k*80*sizeof(Event10) atIndex:8];
    [e setBuffer:returnsR offset:0 atIndex:9];[e setBuffer:deltaR offset:0 atIndex:10];
    [e setTexture:shadow atIndex:0];[e setTexture:atlas atIndex:1];
    [e setTexture:(fleet?soot->field():plumes->field()) atIndex:2];
    [e setTexture:sky atIndex:3];
    [e setTexture:plumes->field() atIndex:4];
    [e setBuffer:gas offset:k*cfg.ne*sizeof(Gas10) atIndex:11];
    run(e,rollSpec,W(),H());
    u.transport.x=3.f;
    exposure(cb,u,k);
}

