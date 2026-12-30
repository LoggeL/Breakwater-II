"""Emit the same flame, impact and debris anchoring logic for both backends."""
from pathlib import Path
import re
r=Path(__file__).resolve().parent
c=(r/'Cast10.inl').read_text()
s=(r/'Trailing10.inl').read_text()+'\n'+c[c.index('struct FlameAnchor'):]
s=s.replace('if(!fleet)return;','').replace('Pose10','Pose').replace('simd_make_float4','with4').replace('simd_dot','dot')
s=s.replace('float3','v3').replace('v.a.xyz+=(pos-v.a.xyz)*(a*a*(3.f-2.f*a));','v.a=with4(mix(from4(v.a),pos,a*a*(3.f-2.f*a)),v.a.w);')
s=re.sub(r'(\w+(?:\[id\])?\.\w+)\.xyz',r'from4(\1)',s)
assert '.xyz' not in s
pre="""// Generated from Trailing10.inl and Cast10.inl by stageevents10.py
#pragma once
#include "common10.cuh"
#include <map>
namespace bw {
struct StageEvents10 {
    Config cfg{};
    const Pose *poses=nullptr;
    std::vector<Event10> rounds,contacts,flash;
    std::vector<float4> clocks;
    std::vector<float2> waveTime;
    std::vector<Event10> samples;
    Array<Event10> gpu;
    void prepare(const fs::path& home,Config g,const Pose* timeline){
        if(g.nf!=3907||g.nb<17)throw std::runtime_error("Wrong stage for event table");
        cfg=g;poses=timeline;
        auto data=home/"meshtest/tracks";
        rounds=load<Event10>(data/"round.bin",16*cfg.nf);
        contacts=load<Event10>(data/"impact.bin",32*cfg.nf);
        flash=load<Event10>(data/"muzzle.bin",32*cfg.nf);
        clocks=load<float4>(data/"clock.bin",cfg.nf);
        waveTime=load<float2>(home/"tidetest/clock10.f32",cfg.nf);
        gpu.alloc(80);samples.resize(80);
        kindle();
    }
"""
(r/'scope/events10.cuh').write_text(pre+s+'\n};\n}\n')

