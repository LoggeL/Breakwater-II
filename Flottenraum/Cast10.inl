// Private geometry and deformation state of Metal10. The stage data is also
// readable as ordinary arrays without Metal. All tracks use 0-based samples.
struct Crush {
    std::vector<float> times;
    std::vector<uint32_t> stations;
    uint4 layout{};
    uint32_t cols=0,steps=0;
    id<MTLBuffer> slots=nil,deltas=nil,rest=nil;
    float4 weights[5]{};
    int cached=-100;
    float first=1.e9f,last=-1.e9f;
    bool enabled=false;
    void blocks(float frame,float4* ww)const{
        for(unsigned i=0;i<layout.w;i++){
            const float* t=times.data()+i*steps;
            unsigned n=0;
            while(n+2<steps&&frame>=t[n+1])n++;
            float q=std::clamp((frame-t[n])/(t[n+1]-t[n]),0.f,1.f);
            ww[i]=float4{float(cols*n),float(cols*(n+1)),q,0};
        }
    }
    void hardware(Pose10 *a,int count,float frame)const{
        if(!enabled || frame<first)return;
        float4 ww[5]{};
        blocks(frame,ww);
        auto p=(const __fp16*)deltas.contents;
        for(int i=5;i<count;i++){
            uint32_t parent=stations[2*i],s=stations[2*i+1];
            if(!s||simd_dot(a[i].a.xyz,a[i].a.xyz)<1.e-6f)continue;
            auto w=ww[parent];
            auto hit=[&](uint32_t j){auto q=p+(j+s)*3;return float3{float(q[0]),float(q[1]),float(q[2])};};
            float3 lo=hit(uint32_t(w.x));
            float3 q=lo+(hit(uint32_t(w.y))-lo)*w.z;
            a[i].a.w+=simd_dot(a[parent].a.xyz,q);
            a[i].b.w+=simd_dot(a[parent].b.xyz,q);
            a[i].c.w+=simd_dot(a[parent].c.xyz,q);
        }
    }
};
Crush shell,bracket;
id<MTLComputePipelineState> buckle,flex;
struct Isolation {int frame;uint32_t first,count;bool hidden=false;};
struct Part {uint32_t start,stride,offset,count,first,nv,triangle,nt;};
struct TrackKey {float4 pSize,q;};
std::vector<Part> parts;
std::vector<Isolation> retire;
std::vector<TrackKey> samples;
id<MTLBuffer> scraps=nil,bend=nil;
int tailVerts=0,tailTriangles=0;
xpbd10::Library xpbd;
struct SkinTables {
    id<MTLBuffer> lookup=nil,nodes=nil,weights=nil,box=nil,xyz=nil;
};
std::vector<SkinTables> skins;
id<MTLComputePipelineState> xpbdSkinning;
Deck10 flightCrew;
Gouge10 glancing;
Socket10 plinth;
int bodies()const{return cfg.nb+int(parts.size())+flightCrew.count();}
void deformer(Crush& shape,const char *name,int base,bool hardware){
    fs::path file=opt.home/"meshtest/strain"/name;
    if(!fs::exists(file))return;
    NSData *src=bytes(file);
    auto h=(const uint32_t*)src.bytes;
    ensure(src.length>32&&h[0]==(hardware?0x30315058u:0x30315253u)&&h[1]==1&&h[2]+base<=cfg.nv&&
           h[5]==(hardware?3:5)&&h[4]>=2&&h[4]<=160&&h[3]>0&&h[6]==cfg.nb&&h[7]==3,"Bad deformation table");
    shape.layout=uint4{h[2],unsigned(base),unsigned(hardware),h[5]};
    shape.cols=h[3];shape.steps=h[4];
    auto holds=h[4]*h[5];auto offsets=8+holds+2*cfg.nb;
    size_t dst=offsets+h[2];
    ensure(src.length==dst*4+size_t(h[3])*h[4]*6&&size_t(h[3])*h[4]<16777216,"Size of deformation table");
    shape.times.resize(holds);memcpy(shape.times.data(),h+8,holds*4);
    for(uint32_t k=0;k<h[5];k++){
        for(uint32_t j=1;j<h[4];j++)ensure(shape.times[k*h[4]+j]>shape.times[k*h[4]+j-1],"Unordered deformation keys");
        shape.first=std::min(shape.first,shape.times[k*h[4]]);
        shape.last=std::max(shape.last,shape.times[(k+1)*h[4]-1]);
    }
    shape.stations.assign(h+8+holds,h+offsets);
    for(int i=0;i<cfg.nb;i++)ensure(shape.stations[2*i]<h[5]&&shape.stations[2*i+1]<h[3],"Actuator map");
    ensure(*std::max_element(h+offsets,h+dst)<h[3],"Vertex deformation id");
    shape.slots=buffer(h[2]*4,h+offsets);
    shape.deltas=buffer(src.length-dst*4,h+dst);
    shape.rest=buffer(sizeof(Vertex10)*h[2],(Vertex10*)verts.contents+base);
    shape.enabled=true;
}
void strains(Crush &fx,id<MTLCommandBuffer> cb,int frame){
    if(!fx.enabled)return;
    int tick=std::clamp(frame,int(floor(fx.first)),int(ceil(fx.last)));
    if(tick==fx.cached)return;
    if(frame<=fx.first && fx.cached==-100){fx.cached=tick;return;}
    fx.cached=tick;
    fx.blocks(float(tick),fx.weights);
    auto e=[cb computeCommandEncoder];[e setComputePipelineState:buckle];
    [e setBuffer:fx.rest offset:0 atIndex:0];[e setBuffer:verts offset:0 atIndex:1];
    [e setBuffer:root offset:0 atIndex:2];[e setBuffer:fx.slots offset:0 atIndex:3];[e setBuffer:fx.deltas offset:0 atIndex:4];
    [e setBytes:fx.weights length:sizeof(fx.weights) atIndex:5];[e setBytes:&fx.layout length:16 atIndex:6];
    [e dispatchThreads:MTLSizeMake(fx.layout.x,1,1) threadsPerThreadgroup:MTLSizeMake(256,1,1)];[e endEncoding];
}
void extras(){
    if(!fleet)return;
    auto folder=opt.home/"meshtest/scrap";
    if(fs::exists(opt.home/"meshtest/secondary/scrap.json"))folder=opt.home/"meshtest/secondary";
    deformer(shell,"strain.bin",0,false);
    deformer(bracket,"support.bin",7549322,true);
    if(!fs::exists(folder/"scrap.json"))return;
    auto nrec=[&](const char* path,size_t w){
        size_t bytes=fs::file_size(folder/path);
        ensure(bytes%w==0 && bytes/w<16000000,path);
        return static_cast<int>(bytes/w);
    };
    read(folder/"parts.bin",parts,nrec("parts.bin",sizeof(Part)));
    read(folder/"poses.bin",samples,nrec("poses.bin",sizeof(TrackKey)));
    tailVerts=nrec("vertex.bin",16);
    tailTriangles=nrec("triangle.bin",16);
    int m=nrec("material.bin",64);
    ensure(parts.size()<20000&&m>0&&m<1024,"Unsupported number of extra pieces");
    for(auto g:parts)ensure(g.count>0 && g.stride>0 && g.offset+g.count<=samples.size()&&g.first+g.nv<=tailVerts&&g.triangle+g.nt<=tailTriangles,"Shard ranges");
    for(auto &k:samples)ensure(std::isfinite(simd_dot(k.pSize,k.pSize)+simd_dot(k.q,k.q)),"Non-finite pose");
    auto grow=[&](id<MTLBuffer> before,size_t extra){
        id<MTLBuffer> b=buffer(before.length+extra);
        memcpy(b.contents,before.contents,before.length);
        return b;
    };
    materials=grow(materials,m*64);
    memcpy((Coat10*)materials.contents+cfg.nm,bytes(folder/"material.bin",m*64).bytes,m*64);
    scraps=fileBuffer(folder/"vertex.bin",tailVerts*16);
    if(fs::exists(folder/"bend.bin"))bend=fileBuffer(folder/"bend.bin",tailVerts*16);
    verts=grow(verts,tailVerts*sizeof(Vertex10));root=grow(root,tailVerts*4);
    const auto rest=(const float4*)scraps.contents;
    auto vv=(Vertex10*)verts.contents+cfg.nv;
    auto ids=(uint32_t*)root.contents+cfg.nv;
    for(int i=0;i<tailVerts;i++){
        uint32_t k=uint32_t(rest[i].w);
        ensure(k<parts.size(),"Unknown shard");
        ids[i]=cfg.nb+k;vv[i]={float4{rest[i].x,rest[i].y,rest[i].z,0},float4{}};
    }
    if(fs::exists(folder/"temper.bin")){
        auto thermal=(const float2*)bytes(folder/"temper.bin",tailVerts*8).bytes;
        for(int i=0;i<tailVerts;i++)vv[i].nYZ_uv.zw=thermal[i];
    }
    tri=grow(tri,tailTriangles*16);index=grow(index,tailTriangles*12);
    auto tt=(uint4*)tri.contents+cfg.nt;
    auto indices=(uint32_t*)index.contents+cfg.nt*3;
    auto sc=(const uint4*)bytes(folder/"triangle.bin",tailTriangles*16).bytes;
    for(int i=0;i<tailTriangles;i++){
        uint4 t=sc[i];
        ensure(t.x<tailVerts&&t.y<tailVerts&&t.z<tailVerts&&t.w<m,"Invalid scrap material");
        t+=uint4{uint32_t(cfg.nv),uint32_t(cfg.nv),uint32_t(cfg.nv),uint32_t(cfg.nm)};
        tt[i]=t;
        *indices++=t.x;*indices++=t.y;*indices++=t.z;
    }
    plinth.initialise((uint32_t*)root.contents,(Vertex10*)verts.contents,cfg.nv);
    glancing.initialise((uint32_t*)root.contents,(uint4*)tri.contents,(Vertex10*)verts.contents,cfg.nv,cfg.nt);
    flightCrew.load(opt.home/"meshtest/deck10",(uint32_t*)root.contents,cfg.nv,cfg.nb+uint32_t(parts.size()),cfg.nf);
    auto doc=bytes(opt.home/"meshtest/strain/retire.json");
    NSDictionary *r=[NSJSONSerialization JSONObjectWithData:doc options:0 error:nil];
    for(NSDictionary *item in r[@"intervals"]){
        int frame=[item[@"first_hidden"] intValue];
        uint32_t first=[item[@"triangle"] unsignedIntValue],n=[item[@"nt"] unsignedIntValue];
        ensure(first+n<=cfg.nt&&frame>0&&frame<cfg.nf,"Cutout range");
        retire.push_back({frame,first,n,false});
    }
    xpbd.scan(opt.home/"meshtest/xpbd",cfg.nv+tailVerts,cfg.nt+tailTriangles,cfg.nb);
    if(xpbd.nv){
        verts=grow(verts,xpbd.nv*sizeof(Vertex10));root=grow(root,xpbd.nv*4);
        tri=grow(tri,xpbd.nt*16);index=grow(index,xpbd.nt*12);
        skins.resize(xpbd.domains.size());
        auto upload=[&](const auto& data){
            size_t n=data.size()*sizeof(data[0]);
            id<MTLBuffer> store=buffer(n);
            std::memcpy(store.contents,data.data(),n);
            return store;
        };
        xpbd.fill((Vertex10*)verts.contents,(uint4*)tri.contents,(uint32_t*)root.contents,
                  (uint32_t*)index.contents,cfg.nb,cfg.nm,[&](size_t k,const xpbd10::Binding& a){
            auto& g=skins[k];
            g.lookup=upload(a.lookup);g.nodes=upload(a.nodes);g.weights=upload(a.weights);
            g.box=upload(a.box);g.xyz=upload(a.xyz);
        });
        // The scrap flex kernel owns exactly tailVerts vertices. Only update
        // the total count used to issue indexed visibility and shadow draws.
        tailTriangles+=xpbd.nt;
    }
}
void moveExtras(Pose10 *p,float when,int f)const{
    shell.hardware(p,cfg.nb,when);
    plinth.pose(p);
    xpbd.pose(p,when,f);
    auto hidden=Pose10{float4{},float4{},float4{0,0,0,-1.e5f}};
    Pose10 *dst=p+cfg.nb;
    flightCrew.pose(dst+parts.size(),when,f);
    for(size_t i=0;i<parts.size();i++){
        const Part &b=parts[i];
        if(f<int(b.start)||f>int(b.start+(b.count-1)*b.stride)){
            dst[i]=hidden;continue;
        }
        float x=std::clamp((when-float(b.start))/b.stride,0.f,float(b.count-1));
        uint32_t j=uint32_t(x);float s=x-j;
        const auto A=samples[b.offset+j],B=samples[b.offset+std::min(j+1,b.count-1)];
        float4 pos=A.pSize+s*(B.pSize-A.pSize);
        if(pos.w<.0001f){dst[i]=hidden;continue;}
        float4 q=A.q+(B.q-A.q)*s;
        q/=std::sqrt(std::max(1.e-12f,simd_dot(q,q)));
        float a=q.x,c=q.y,h=q.z,d0=q.w;
        float r=2.f*pos.w;
        dst[i]=Pose10{
            float4{pos.w-r*(c*c+h*h),r*(a*c-h*d0),r*(a*h+c*d0),pos.x},
            float4{r*(a*c+h*d0),pos.w-r*(a*a+h*h),r*(c*h-a*d0),pos.y},
            float4{r*(a*h-c*d0),r*(c*h+a*d0),pos.w-r*(a*a+c*c),pos.z}
        };
    }
}
void sampleXpbd(id<MTLCommandBuffer> cb,int frame,float when){
    for(size_t k=0;k<skins.size();++k){
        auto& table=xpbd.domains[k];const auto& g=skins[k];
        unsigned stamp;
        if(!table.sample(frame,when,stamp))continue;
        uint4 info{table.first,table.nv(),table.nc(),stamp};
        auto compute=[cb computeCommandEncoder];[compute setComputePipelineState:xpbdSkinning];
        [compute setBytes:&info length:16 atIndex:0];
        [compute setBuffer:g.lookup offset:0 atIndex:1];[compute setBuffer:g.nodes offset:0 atIndex:2];
        [compute setBuffer:g.weights offset:0 atIndex:3];[compute setBuffer:g.box offset:0 atIndex:4];
        [compute setBuffer:g.xyz offset:0 atIndex:5];[compute setBuffer:verts offset:0 atIndex:6];
        [compute dispatchThreads:MTLSizeMake(table.nv(),1,1) threadsPerThreadgroup:MTLSizeMake(256,1,1)];
        [compute endEncoding];
    }
}
void deform(id<MTLCommandBuffer> cb,int frame){
    if(!fleet)return;
    strains(shell,cb,frame);strains(bracket,cb,frame);
    if(parts.empty())return;
    auto pp=(uint32_t*)index.contents;auto tt=(uint4*)tri.contents;
    if(plinth.rebuild(frame))std::memcpy((Vertex10*)verts.contents+plinth.first,plinth.current.data(),plinth.current.size()*sizeof(Vertex10));
    if(glancing.rebuild(frame)){
        meshChanged=true;
        for(size_t i=0;i<glancing.partial.size();++i)
            std::memcpy(pp+(glancing.first+i)*3,&glancing.partial[i],12);
    }
    for(auto& q:retire){
        bool hide=frame>=q.frame;
        if(q.hidden==hide)continue;
        q.hidden=hide;meshChanged=true;
        if(hide)memset(pp+q.first*3,0,q.count*12);
        else for(unsigned k=q.first;k<q.first+q.count;k++)memcpy(pp+k*3,tt+k,12);
    }
    xpbd.mask(frame,[&](const xpbd10::Window& q){
        meshChanged=true;
        if(q.hidden)std::memset(pp+q.first*3,0,q.count*12);
        else for(unsigned k=q.first;k<q.first+q.count;k++)std::memcpy(pp+k*3,tt+k,12);
    });
    if(!bend)return;
    auto e=[cb computeCommandEncoder];[e setComputePipelineState:flex];
    [e setBuffer:scraps offset:0 atIndex:0];[e setBuffer:verts offset:0 atIndex:1];[e setBuffer:bend offset:0 atIndex:2];
    float4 meta{float(cfg.nv),float(tailVerts),float(frame),0};
    [e setBytes:&meta length:sizeof(meta) atIndex:3];
    [e dispatchThreads:MTLSizeMake(tailVerts,1,1) threadsPerThreadgroup:MTLSizeMake(256,1,1)];[e endEncoding];
}
struct FlameAnchor{int id,actor,f;float t,r,life;float3 local;};
std::vector<FlameAnchor> fires;
// Pivot of the two ammunition hoists in the parent hull coordinate space.
static float3 socket(int id,float3 p){
    if(id==14)return float3{444.f,0.f,65.94f};
    if(id==43)return float3{-231.f,-158.f,68.155f};
    return p;
}
void kindle(){
    if(!fleet)return;
    std::map<int,bool> seen;
    for(int f=0;f<cfg.nf;f++)for(int k=0;k<32;k++){
        auto &c=contacts[f*32+k];
        int type=int(c.info.z+.25f),id=int(c.info.x+.25f),actor=int(c.info.y+.25f);
        bool small=id==6||id==25||id==32;
        if(c.rgbGain.w<.04f||seen[id]||(type<2&&!small)||(type==6&&id!=35)||actor<0||actor>=cfg.nb)continue;
        seen[id]=true;
        auto &p=poses[f*cfg.nb+actor];float3 tr{p.a.w,p.b.w,p.c.w};
        float3 v=c.a.xyz-tr;
        float3 pos=p.a.xyz*v.x+p.b.xyz*v.y+p.c.xyz*v.z;
        float life=small?(id==6?6.8f:9.f):type==2?7.3f:id==14?41.5f:id==35?26.f:id==22?5.8f:id==20?46.f:34.f;
        fires.push_back({id,actor,f,clocks[f].x-(small?c.b.w:0.f),c.a.w,life,socket(id,pos)});
    }
    // Flash propagation from S2 into adjoining ammunition spaces. Frames
    // are the post-edit shot keys. No extra projectile is spawned.
    if(cfg.nf==3907&&cfg.nb>=5){
        fires.push_back({340,0,1738,clocks[1738].x-.006f,56.f,12.42f,{-369.f,-106.f,68.04f}});
        fires.push_back({341,4,1751,clocks[1751].x-.008f,65.f,10.36f,{-514.f,-177.f,68.12f}});
        fires.push_back({342,0,1746,clocks[1746].x-.004f,16.f,16.3f,{-318.f,-85.f,63.77f}});
    }
}
// Emit a continuous wake in world space. The end and the bend come from
// earlier poses of the wound, so the wake lifts away as the ship falls.
void afterfire10(const FlameAnchor& g,const Pose10 *at,int frame,float stage,Event10 *e,uint4& counts)const{
    const int id=g.id;
    const bool bay=id==20,belt=id==21,fan=id==22,tower=id==35;
    const float age=stage-g.t;
    const bool picket=id==6,vent=id==25||id==32;
    const bool secondary=id==340||id==341,oil=id==342;
    if(secondary&&age>0.f&&counts.y<32){
        const auto& beam=at[g.actor];
        float life=id==340?1.66f:1.88f;
        if(age<life){
            // The first volley travels up through the deck, the next vents along a beam.
            float3 localTip=g.local;
            float a=std::min(1.f,age/.148f);
            float progress=a*a*(3.f-2.f*a);
            localTip.z+=(id==340?-21.8f:4.7f)*(1.f-progress);
            localTip.z+=progress*(id==340?4.7f:7.3f);
            float3 d=id==340?float3{-.87f,-.136f,.752f}:float3{-.61f,-.325f,.94f};
            float3 centre{beam.a.w+simd_dot(beam.a.xyz,localTip),beam.b.w+simd_dot(beam.b.xyz,localTip),beam.c.w+simd_dot(beam.c.xyz,localTip)};
            float3 axis=unit(float3{simd_dot(beam.a.xyz,d),simd_dot(beam.b.xyz,d),simd_dot(beam.c.xyz,d)});
            float gain=(id==340?.89f:.74f)*std::min(1.f,age*68.f);
            e[16+counts.y++]=Event10{simd_make_float4(centre,g.r),simd_make_float4(axis,age),float4{1.f,.364f,.055f,gain},
                float4{float(id),float(g.actor),5.f,life}};
        }
    }
    const float wait=secondary?.358f:oil?.028f:picket?.11f:vent?.08f:bay?.108f:fan?.63f:tower?.73f:1.04f;
    if(age<=wait||age>=g.life||counts.y>=32)return;
    const int body=g.actor;
    const auto& m=at[body];
    if(simd_dot(m.a.xyz,m.a.xyz)<.1f)return;
    auto gate=[](float a,float b,float x){
        float s=std::clamp((x-a)/(b-a),0.f,1.f);
        return s*s*(3.f-2.f*s);
    };
    // BW 31 opens at y=-251. BW 38 is the internal service wall, much
    // farther inside than the opening. The drive vent faces downward.
    float3 site=g.local;
    if(bay)site=float3{-117.f,-248.7f,-10.9f};
    if(fan)site=float3{425.9f,-204.13f,-69.68f};
    if(belt)site=float3{387.f,-207.f,58.4f};
    if(tower)site=float3{-655.f,73.f,86.f};
    auto mount=[](const Pose10& a,float3 point){
        return float3{a.a.w+simd_dot(a.a.xyz,point),a.b.w+simd_dot(a.b.xyz,point),a.c.w+simd_dot(a.c.xyz,point)};
    };
    float3 origin=mount(m,site);
    float gain=gate(wait,wait+(oil?.205f:secondary?.394f:picket||vent?.19f:bay?.25f:.86f),age)*(1.f-gate(g.life-(fan?1.56f:4.7f),g.life,age));
    gain*=gate(2.f,fan?41.f:118.f,origin.z);
    if(gain<.0005f)return;
    auto add=[&](float3 start,float3 line,float3 bend,float r,float R,float span,float weight,float seed){
        if(counts.y>=32||simd_dot(line,line)<4.f||weight<.0005f)return;
        e[16+counts.y++]=Event10{simd_make_float4(start,r),simd_make_float4(line,age),
            simd_make_float4(bend,weight),float4{seed,span,12.f,R}};
    };
    if(bay){
        float3 deep=mount(m,float3{-113.f,-169.f,-13.f});
        float reach=gate(wait,wait+.19f,age);
        add(deep,(origin-deep)*reach,float3{-2.7f,0.f,4.7f},9.1f,11.5f,.77f,.87f*gain*gate(2.f,48.f,deep.z),120.f);
    }
    const float duration=std::min(age-wait,picket?2.36f:vent?1.8f:bay?4.7f:fan?1.54f:tower?3.9f:5.2f);
    const float drag=secondary?.379f:oil?.238f:picket?.176f:vent?.30f:fan?.31f:.49f;
    const float3 air{picket?-5.f:-21.f,-7.3f,picket?6.f:vent?7.f:fan?1.4f:bay?51.f:tower?58.f:66.f};
    // Vent exhaust initially moves away from the hull. The picket rolls,
    // so derive the outward vector from its own starboard plating.
    const float3 side{m.a.y,m.b.y,m.c.y};
    const float3 push=picket?side*19.f+float3{28.f,0.f,17.f}:
        vent?side*(id==32?46.f:13.f)+float3{19.f,0.f,id==32?-38.f:-61.f}:bay?float3{0.f,-104.f,66.f}:fan?float3{0.f,-17.f,-107.f}:float3{0.f,0.f,87.f};
    auto history=[&](float sec){
        int lo=0,hi=frame;
        while(hi-lo>1){
            int mid=(lo+hi)/2;
            if(clocks[mid].x<sec)lo=mid;else hi=mid;
        }
        float w=std::clamp((sec-clocks[lo].x)/std::max(.0001f,clocks[hi].x-clocks[lo].x),0.f,1.f);
        float3 a=mount(poses[lo*cfg.nb+body],site),b=mount(poses[hi*cfg.nb+body],site);
        return a+(b-a)*w;
    };
    auto parcel=[&](float dt){
        float3 a=history(stage-dt);
        float3 speed=(a-history(stage-dt-.115f))*(1.f/.115f);
        float coast=-drag*std::expm1(-dt/drag);
        return a+(speed+push)*coast+air*(dt-coast);
    };
    float3 line=parcel(duration)-origin;
    float sq=simd_dot(line,line);
    if(sq<4.f)return;
    float3 middle=parcel(.56f*duration)-origin;
    float u=std::clamp(simd_dot(middle,line)/sq,.14f,.86f);
    float3 bend=(middle-line*u)*(.25f/(u*(1.f-u)*(1.78f-1.56f*u)));
    float r=secondary?(id==341?19.f:17.f):oil?9.47f:picket?6.48f:vent?9.27f:bay?19.7f:fan?31.f:tower?27.f:belt?41.f:36.f;
    float R=r+(secondary?15.7f:oil?10.3f:picket?11.8f:vent?13.f:bay?19.f:fan?18.f:tower?19.f:24.f)*duration;
    add(origin,line,bend,r,R,duration,gain*(secondary?.817f:oil?.85f:bay?1.21f-.38f*gate(8.f,16.f,age):fan?.93f:tower?.84f:1.f),float(id));
}
uint4 eventList(Event10 *e,const Pose10 *at,int frame,float stage)const{
    auto select=[](Event10* v,int n){
        uint32_t j=0;
        for(int i=0;i<n;i++)if(v[i].rgbGain.w>.0001f)v[j++]=v[i];
        return j;
    };
    uint4 counts{select(e,16),select(e+16,32),select(e+48,32),uint32_t(!waveTime.empty())};
    for(uint32_t i=16;i<16+counts.y;++i){
        auto &v=e[i];
        int id=int(v.info.x+.25f);
        if(int(v.info.z+.25f)!=3 || (id!=14 && id!=43))continue;
        float age=v.b.w/std::max(.01f,v.info.w);
        float a=std::clamp((age-(id==14?.047f:.018f))/(id==14?.17f:.142f),0.f,1.f);
        auto &p=at[int(v.info.y+.25f)];
        float3 q=socket(id,{});
        float3 pos{p.a.w+simd_dot(p.a.xyz,q),p.b.w+simd_dot(p.b.xyz,q),p.c.w+simd_dot(p.c.xyz,q)};
        v.a.xyz+=(pos-v.a.xyz)*(a*a*(3.f-2.f*a));
    }
    if(frame>=672 && frame<687 && counts.y<32){
        auto &m=at[16];
        float3 v{10.43292f,-14.20850f,.16817f};
        float3 pos{m.a.w+simd_dot(m.a.xyz,v),m.b.w+simd_dot(m.b.xyz,v),m.c.w+simd_dot(m.c.xyz,v)};
        float3 outward{-m.a.y,-m.b.y,-m.c.y};
        e[16+counts.y++]=Event10{simd_make_float4(pos,1.12f),simd_make_float4(outward,0.f),float4{1,.39,.09,1},float4{13.f,16.f,9.f,.51f}};
    }
    // Four staggered leaks open along the rotating S2 race. Their flashes
    // are obscured by the plates until the housing has lifted clear.
    if(frame>=1726 && frame<1746){
        const auto &m=at[0];
        for(int i=0;i<4&&counts.y<32;i++){
            float phase=(i==0?.096f:i==1?.141f:i==2?.253f:.321f);
            float age=stage-clocks[1724].x-phase;
            if(age<0.f||age>=.398f)continue;
            float a=i==0?-2.65f:i==1?-2.21f:i==2?-3.31f:-1.49f;
            float x=std::cos(a),y=std::sin(a);
            float3 point{-231.f+38.43f*x,-158.f+38.43f*y,70.67f};
            float3 pos{m.a.w+simd_dot(m.a.xyz,point),m.b.w+simd_dot(m.b.xyz,point),m.c.w+simd_dot(m.c.xyz,point)};
            float3 v{x,y,.096f+i*.049f};
            float3 axis=unit(float3{simd_dot(m.a.xyz,v),simd_dot(m.b.xyz,v),simd_dot(m.c.xyz,v)});
            float r=i==0?4.7f:i==1?3.9f:i==2?5.4f:3.34f;
            float gain=(i==2?.96f:.75f)*std::min(1.f,108.f*age);
            e[16+counts.y++]=Event10{simd_make_float4(pos,r),simd_make_float4(axis,age),float4{1,.42,.1,gain},
                float4{145.f+i,0.f,13.f,.4f}};
        }
    }
    // AV 22 A. Use each barrel's recoiling joint and the actual aperture,
    // including the short delay between discharges. Only spent gas remains.
    if(frame>=425&&frame<452&&cfg.nb>60){
        for(int i=0;i<2&&counts.y<32;i++){
            const auto& m=at[59+i];
            float age=stage-clocks[425].x+(i?.0136f:.03192f);
            if(age<.035f||age>=1.f)continue;
            float3 point{130.32f,i?20.067f:-20.067f,0.f};
            float3 pos{m.a.w+simd_dot(m.a.xyz,point),m.b.w+simd_dot(m.b.xyz,point),m.c.w+simd_dot(m.c.xyz,point)};
            float3 axis{m.a.x,m.b.x,m.c.x};
            float coast=-std::expm1(-age*5.8f);
            float3 line=axis*(61.f*coast-43.f*age)+float3{0.f,-6.8f,37.f}*age;
            float3 bend=axis*(6.3f*age)+float3{0.f,0.f,-6.8f}*age;
            float opacity=.56f*std::min(1.f,(age-.035f)*9.f)*(1.f-age)*(1.f-age);
            e[16+counts.y++]=Event10{simd_make_float4(pos,6.7f),simd_make_float4(line,age),
                simd_make_float4(bend,opacity),float4{130.f+i,age,12.f,9.f+17.f*age}};
        }
    }
    for(auto g:fires){
        if(frame<g.f||counts.y>=32)continue;
        if(g.id!=13){
            afterfire10(g,at,frame,stage,e,counts);
            continue;
        }
        float age=stage-g.t;
        if(age<.51f||age>=g.life)continue;
        auto &p=at[g.actor];
        if(simd_dot(p.a.xyz,p.a.xyz)<.1f)continue;
        float3 pos=float3{p.a.w,p.b.w,p.c.w}+float3{simd_dot(p.a.xyz,g.local),simd_dot(p.b.xyz,g.local),simd_dot(p.c.xyz,g.local)};
        if(pos.z<8.f)continue;
        float3 axis=unit(float3{-.64f*p.a.x,-.64f*p.b.x-.27f,.92f});
        float r=.786f*g.r*(.79f+.21f*std::sin(age*1.91f+g.id));
        float a=std::min({1.f,(age-.51f)*.96f,(g.life-age)*.55f,(pos.z-8.f)/33.f});
        e[16+counts.y++]=Event10{simd_make_float4(pos,r),simd_make_float4(axis,age),float4{.9f,.3f,.14f,a},
                                  float4{float(g.id),float(g.actor),8.f,g.life}};
    }
    trailing10(e,at,frame,stage,counts);
    return counts;
}
