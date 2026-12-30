#include "Metal10.hpp"
#include <numeric>
#include <cstdio>
using namespace ll;
int main(int argc,char** argv){
    @autoreleasepool {
    try{
        bool pipeFrames=false;
        for(int i=1;i<argc;++i)if(std::string(argv[i])=="--pipe")pipeFrames=true;
        if(pipeFrames){
            std::ios::sync_with_stdio(false);
            std::cout.rdbuf(std::cerr.rdbuf());
            std::setvbuf(stdout,nullptr,_IOFBF,1024*1024);
        }
        std::cout.setf(std::ios::unitbuf);
        std::cout<<std::fixed<<std::setprecision(4);
        Set10 o;
        bool stats=false;
        int first=1,last=-1,step=1,pre=1,loops=1,slices=1;
        std::vector<int> list;
        fs::path out;
        for(int i=1;i<argc;i++){
            std::string flag(argv[i]);
            auto next=[&](){ensure(i+1<argc,"Missing argument");return std::string(argv[++i]);};
            if(flag=="--scene")o.shot=next();
            else if(flag=="--samples")o.samples=std::stoi(next());
            else if(flag=="--width")o.width=std::stoi(next());
            else if(flag=="--shadow")o.soft=std::stoi(next());
            else if(flag=="--steps")o.march=std::stoi(next());
            else if(flag=="--home")o.home=next();
            else if(flag=="--ev")o.ev=std::stof(next());
            else if(flag=="--shutter")o.shutter=std::stof(next());
            else if(flag=="--overcrank")slices=std::stoi(next());
            else if(flag=="--camera")o.camera=std::stoi(next());
            else if(flag=="--lens")o.externalCamera=next();
            else if(flag=="--rt")o.rayMode=std::stoi(next());
            else if(flag=="--pressure")o.pulse=std::stoi(next())!=0;
            else if(flag=="--cull"){
                auto value=next();ensure(value=="0"||value=="1","Expected --cull 0 or 1");
                o.cull=value=="1";
            }
            else if(flag=="--cycles-rd")o.cyclesRD=true;
            else if(flag=="--yaw")o.yaw=std::stof(next());
            else if(flag=="--pitch")o.pitch=std::stof(next());
            else if(flag=="--zoom")o.zoom=std::stof(next());
            else if(flag=="--start")first=std::stoi(next());
            else if(flag=="--stop")last=std::stoi(next());
            else if(flag=="--step")step=std::stoi(next());
            else if(flag=="--warmup")pre=std::stoi(next());
            else if(flag=="--repeat")loops=std::stoi(next());
            else if(flag=="--frames"){
                std::stringstream s(next());std::string t;
                while(std::getline(s,t,','))list.push_back(std::stoi(t));
            }
            else if(flag=="--out")out=next();
            else if(flag=="--pipe")pipeFrames=true;
            else if(flag=="--bench")stats=true;
            else throw std::runtime_error("Invalid argument "+flag);
        }
        ensure(loops>=1&&loops<=500&&step>0&&pre>=0&&pre<25,"Render count");
        o.saveReadback=pipeFrames||!stats||!out.empty();
        auto boot=clock10::now();
        ensure(slices>=1&&slices<=16,"Expected --overcrank 1 to 16");
        o.shutter/=slices;
        Metal10 world(o);
        double load=ms10(boot);
        std::cout<<"DEVICE "<<world.gpuName()<<"\nSCENE "<<o.shot<<" "<<world.triangles()<<" triangles "<<world.N()<<" frames "<<world.count()<<" bodies\n";
        std::cout<<"RESOLUTION "<<world.W()<<"x"<<world.H()<<" AA "<<o.samples<<" shadow "<<o.soft<<" steps "<<o.march<<"\n";
        std::cout<<"LOAD_MS "<<load<<" MTL_ALLOC_MB "<<world.vram()<<"\n";
        if(list.empty()){
            if(last<0)last=world.N();
            ensure(first>0&&last<=world.N()&&first<=last,"Exposure range");
            for(int i=first;i<=last;i+=step)list.push_back(i);
        }
        if(!out.empty())fs::create_directories(out);
        for(int i=0;i<pre;i++)world.draw(list.front());
        double gpu=0,issue=0,copy=0,io=0;
        std::vector<double> times;
        auto t=clock10::now();
        for(int it=0;it<loops;it++)for(int f:list)for(int sub=0;sub<slices;sub++){
            world.opt.phase=(sub+.5f)/slices-.5f;
            auto a=world.draw(f);
            gpu+=a.gpu;issue+=a.issue;copy+=a.copy;times.push_back(a.cpu);
            double file=0;
            if(pipeFrames){
                auto q=clock10::now();
                size_t bytes=size_t(world.W())*world.H()*4;
                ensure(std::fwrite(world.pixels(),1,bytes,stdout)==bytes,"Frame pipe closed");file=ms10(q);io+=file;
            }
            if(!out.empty()){
                char id[32];
                if(slices>1)std::snprintf(id,sizeof(id),"f%04d-%02d.bgra",f,sub);
                else std::snprintf(id,sizeof(id),"f%04d.bgra",f);
                auto q=clock10::now();world.save(out/id);file=ms10(q);io+=file;
            }
            std::cout<<"FRAME "<<f<<" "<<a.cpu<<" "<<a.gpu<<" "<<a.issue<<" "<<a.copy<<" "<<file<<"\n";
        }
        if(pipeFrames)ensure(std::fflush(stdout)==0,"Frame pipe flush failed");
        double wall=ms10(t);std::sort(times.begin(),times.end());int n=times.size();
        double cpu=std::accumulate(times.begin(),times.end(),0.)/n;
        if(o.rayMode)std::cout<<"RAY_STATS builds "<<world.rebuilds()<<" refits "<<world.refits()<<"\n";
        std::cout<<"RESULT "<<n<<" mean_ms "<<cpu<<" gpu_ms "<<gpu/n<<" issue_ms "<<issue/n<<" read_ms "<<copy/n
                 <<" median_ms "<<times[n/2]<<" p95_ms "<<times[std::min(n-1,int(n*.95))]<<" io_ms "<<io/n<<" total_ms "<<wall<<"\n";
        return 0;
    }catch(const std::exception& e){std::cerr<<"ERROR "<<e.what()<<"\n";return 1;}
    }
}
