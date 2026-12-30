#pragma once
#include "common10.cuh"
#include "billow10.cuh"
namespace bw {
// Burnt fuel from the torn aircraft in bay 08. Coordinate frame is BW0,
// metres. The lamp keys are evaluated on the original ramped exposure clock.
// The five paths follow the same 120 Hz Bullet records as pc_thermal.py.
namespace bwIgnition10 {
// BEGIN TRACKS
static __device__ __constant__ float4 paths[210]={
    // Ldrive
    {-126.10769f,-169.03115f,-19.33164f},{-126.64367f,-170.82902f,-19.08083f},{-127.37219f,-172.43835f,-18.67837f},
    {-128.24612f,-173.88896f,-18.14877f},{-129.18810f,-175.21357f,-17.59889f},{-130.18029f,-176.43603f,-17.05166f},
    {-131.19310f,-177.63412f,-16.52289f},{-132.21502f,-178.82456f,-16.01532f},{-133.24158f,-180.00766f,-15.52900f},
    {-134.26977f,-181.18365f,-15.06391f},{-135.29742f,-182.35267f,-14.61992f},{-136.32301f,-183.51493f,-14.19687f},
    {-137.34544f,-184.67052f,-13.79461f},{-138.36385f,-185.81957f,-13.41292f},{-139.37758f,-186.96220f,-13.05160f},
    {-140.38610f,-188.09846f,-12.71043f},{-141.38898f,-189.22849f,-12.38918f},{-142.38591f,-190.35234f,-12.08764f},
    {-143.37664f,-191.47013f,-11.80557f},{-144.36099f,-192.58195f,-11.54275f},{-145.33887f,-193.68789f,-11.29896f},
    {-146.31021f,-194.78805f,-11.07400f},{-147.27503f,-195.88251f,-10.86766f},{-148.23332f,-196.97141f,-10.67977f},
    {-149.18517f,-198.05483f,-10.51014f},{-150.13066f,-199.13287f,-10.35861f},{-151.06989f,-200.20565f,-10.22504f},
    {-152.00297f,-201.27327f,-10.10928f},{-152.93003f,-202.33585f,-10.01121f},{-153.85122f,-203.39346f,-9.93071f},
    {-154.76664f,-204.44621f,-9.86766f},{-155.67644f,-205.49421f,-9.82197f},{-156.58075f,-206.53755f,-9.79354f},
    {-157.47969f,-207.57633f,-9.78228f},{-158.37338f,-208.61062f,-9.78810f},{-159.26195f,-209.64051f,-9.81092f},
    {-160.14550f,-210.66608f,-9.85065f},{-161.02412f,-211.68740f,-9.90723f},{-161.89795f,-212.70456f,-9.98055f},
    {-162.76706f,-213.71762f,-10.07056f},{-163.63154f,-214.72662f,-10.17718f},{-164.49149f,-215.73165f,-10.30031f},
    // Rdrive
    {-129.65470f,-169.12052f,-19.52100f},{-130.17506f,-171.01731f,-19.37053f},{-130.91458f,-172.91652f,-19.21487f},
    {-131.92778f,-174.82951f,-19.03209f},{-133.25971f,-176.77393f,-18.79941f},{-134.77983f,-178.64082f,-18.53530f},
    {-136.40960f,-180.42136f,-18.25656f},{-138.05173f,-182.17554f,-17.99427f},{-139.68761f,-183.91301f,-17.75288f},
    {-141.31384f,-185.63421f,-17.53215f},{-142.92775f,-187.33954f,-17.33181f},{-144.52733f,-189.02937f,-17.15157f},
    {-146.11100f,-190.70408f,-16.99115f},{-147.67757f,-192.36404f,-16.85025f},{-149.22622f,-194.00963f,-16.72857f},
    {-150.75639f,-195.64123f,-16.62582f},{-152.26778f,-197.25921f,-16.54169f},{-153.76026f,-198.86396f,-16.47591f},
    {-155.23389f,-200.45585f,-16.42821f},{-156.68887f,-202.03526f,-16.39833f},{-158.12547f,-203.60255f,-16.38604f},
    {-159.54411f,-205.15807f,-16.39110f},{-160.94520f,-206.70219f,-16.41331f},{-162.32927f,-208.23522f,-16.45246f},
    {-163.69680f,-209.75752f,-16.50838f},{-165.04765f,-211.26757f,-16.58401f},{-166.38233f,-212.76590f,-16.67887f},
    {-167.70154f,-214.25351f,-16.79179f},{-169.00594f,-215.73100f,-16.92215f},{-170.29652f,-217.19912f,-17.06869f},
    {-171.57941f,-218.62363f,-17.18022f},{-172.85435f,-220.01090f,-17.26592f},{-174.11778f,-221.38741f,-17.36418f},
    {-175.37013f,-222.75383f,-17.47557f},{-176.61188f,-224.11047f,-17.60019f},{-177.55427f,-225.45779f,-17.70524f},
    {-178.46965f,-226.79916f,-17.82209f},{-179.37760f,-228.13528f,-17.95293f},{-180.22295f,-229.45250f,-18.07502f},
    {-181.02192f,-230.77103f,-18.07052f},{-181.81098f,-232.08365f,-18.07245f},{-182.59122f,-233.39050f,-18.08071f},
    // Box
    {-127.65276f,-178.76289f,-19.66227f},{-128.07940f,-180.64274f,-19.57602f},{-128.59411f,-182.52397f,-19.49607f},
    {-129.15615f,-184.47966f,-19.41980f},{-129.77363f,-186.54491f,-19.34189f},{-130.42077f,-188.63834f,-19.27146f},
    {-131.08519f,-190.71741f,-19.21613f},{-131.76211f,-192.78143f,-19.17618f},{-132.44758f,-194.83070f,-19.15174f},
    {-133.13877f,-196.86540f,-19.14284f},{-133.83353f,-198.88576f,-19.14953f},{-134.52996f,-200.89215f,-19.17183f},
    {-135.22679f,-202.88482f,-19.20976f},{-135.92299f,-204.86401f,-19.26328f},{-136.61775f,-206.82992f,-19.33237f},
    {-137.31042f,-208.78279f,-19.41697f},{-138.00049f,-210.72281f,-19.51704f},{-138.68756f,-212.65019f,-19.63254f},
    {-139.37130f,-214.56515f,-19.76341f},{-140.05147f,-216.46788f,-19.90960f},{-140.72786f,-218.35854f,-20.07107f},
    {-141.40031f,-220.23735f,-20.24776f},{-142.06875f,-222.10451f,-20.43963f},{-142.73307f,-223.96016f,-20.64661f},
    {-143.39750f,-225.79473f,-20.82154f},{-144.05847f,-227.59893f,-20.90859f},{-144.69646f,-229.37856f,-20.90965f},
    {-145.33056f,-231.14450f,-20.90926f},{-145.96016f,-232.89738f,-20.90838f},{-146.58396f,-234.63842f,-20.91050f},
    {-147.20275f,-236.36444f,-20.89883f},{-147.81777f,-238.08099f,-20.90413f},{-148.42820f,-239.78626f,-20.91457f},
    {-149.03370f,-241.47581f,-20.90495f},{-149.63561f,-243.15635f,-20.91231f},{-150.23515f,-244.82507f,-20.92315f},
    {-150.82887f,-246.48154f,-20.92818f},{-151.41207f,-248.12475f,-20.91548f},{-151.99270f,-249.75730f,-20.90947f},
    {-152.57099f,-251.37944f,-20.91063f},{-153.14641f,-252.98891f,-20.90610f},{-153.71630f,-254.58777f,-20.90204f},
    // LJet
    {-126.53536f,-164.74605f,-19.59620f},{-127.21849f,-166.57222f,-19.43819f},{-127.99057f,-168.22699f,-19.34481f},
    {-128.84877f,-169.76318f,-19.25805f},{-129.86206f,-170.89523f,-19.09958f},{-130.99832f,-171.64551f,-18.85730f},
    {-132.16267f,-172.32407f,-18.60421f},{-133.33160f,-173.00159f,-18.36304f},{-134.50067f,-173.67819f,-18.13448f},
    {-135.66724f,-174.35374f,-17.91885f},{-136.82974f,-175.02798f,-17.71627f},{-137.98740f,-175.70073f,-17.52674f},
    {-139.13977f,-176.37169f,-17.35025f},{-140.28665f,-177.04065f,-17.18676f},{-141.42787f,-177.70732f,-17.03622f},
    {-142.56335f,-178.37143f,-16.89864f},{-143.69299f,-179.03276f,-16.77402f},{-144.81671f,-179.69106f,-16.66238f},
    {-145.93448f,-180.34610f,-16.56376f},{-147.04630f,-180.99768f,-16.47821f},{-148.15221f,-181.64563f,-16.40582f},
    {-149.25227f,-182.28976f,-16.34666f},{-150.34662f,-182.92996f,-16.30084f},{-151.43535f,-183.56607f,-16.26847f},
    {-152.51866f,-184.19795f,-16.24968f},{-153.59676f,-184.82556f,-16.24459f},{-154.66977f,-185.44881f,-16.25336f},
    {-155.73795f,-186.06758f,-16.27611f},{-156.80147f,-186.68192f,-16.31302f},{-157.86053f,-187.29169f,-16.36423f},
    {-158.91536f,-187.89693f,-16.42989f},{-159.96613f,-188.49760f,-16.51017f},{-161.01305f,-189.09370f,-16.60521f},
    {-162.05630f,-189.68523f,-16.71517f},{-163.09605f,-190.27217f,-16.84020f},{-164.13248f,-190.85458f,-16.98046f},
    {-165.16568f,-191.43243f,-17.13610f},{-166.19585f,-192.00578f,-17.30727f},{-167.22311f,-192.57465f,-17.49411f},
    {-168.24757f,-193.13905f,-17.69679f},{-169.26935f,-193.69904f,-17.91544f},{-170.28853f,-194.25462f,-18.15022f},
    // RJet
    {-129.49545f,-164.80951f,-19.63743f},{-130.03958f,-166.70415f,-19.42271f},{-130.87816f,-168.60110f,-19.17885f},
    {-131.83780f,-170.49078f,-18.94881f},{-132.92377f,-172.35666f,-18.71292f},{-134.49126f,-173.92065f,-18.34155f},
    {-136.47372f,-175.20515f,-17.84204f},{-138.49902f,-176.44954f,-17.34627f},{-140.50984f,-177.69020f,-16.87506f},
    {-142.50462f,-178.92653f,-16.42796f},{-144.48206f,-180.15794f,-16.00451f},{-146.44104f,-181.38390f,-15.60426f},
    {-148.38078f,-182.60384f,-15.22671f},{-150.30072f,-183.81725f,-14.87134f},{-152.20056f,-185.02370f,-14.53763f},
    {-154.08023f,-186.22278f,-14.22506f},{-155.93991f,-187.41405f,-13.93313f},{-157.77979f,-188.59720f,-13.66137f},
    {-159.60031f,-189.77187f,-13.40930f},{-161.40199f,-190.93771f,-13.17653f},{-163.18536f,-192.09447f,-12.96265f},
    {-164.95099f,-193.24188f,-12.76733f},{-166.69952f,-194.37968f,-12.59025f},{-168.43153f,-195.50764f,-12.43113f},
    {-170.14757f,-196.62564f,-12.28973f},{-171.84630f,-197.72867f,-12.17349f},{-173.52846f,-198.81630f,-12.08299f},
    {-175.19412f,-199.88890f,-12.01836f},{-176.84335f,-200.94716f,-11.97932f},{-178.47882f,-201.99403f,-11.95944f},
    {-180.10172f,-203.03036f,-11.95666f},{-181.71228f,-204.05614f,-11.97089f},{-183.31081f,-205.07137f,-12.00207f},
    {-184.89755f,-206.07605f,-12.05013f},{-186.47267f,-207.07030f,-12.11502f},{-187.01848f,-208.09683f,-12.08797f},
    {-187.47676f,-209.08714f,-12.07355f},{-187.93340f,-210.04814f,-12.07981f},{-187.98163f,-210.95586f,-12.11196f},
    {-187.98077f,-211.85626f,-12.16183f},{-187.97536f,-212.75223f,-12.22890f},{-187.96713f,-213.64436f,-12.31299f},
};
// END TRACKS

__device__ inline v3 position(int id,float t) {
    float q=fminf(40.999f,fmaxf(0.f,t-106.f));
    int a=int(q);
    return mix(from4(paths[id*42+a]),from4(paths[id*42+a+1]),q-float(a));
}
DEVICE float timed(float a,float b,float t) { return sat((t-a)/(b-a)); }
DEVICE float envelope(float t,float rise,float hold,float fall) {
    return smooth(0.f,rise,t)*(1.f-smooth(hold+rise,hold+rise+fall,t));
}
__device__ inline v3 deckVector(Pose deck,v3 vector) {
    return from4(deck.a)*vector.x+from4(deck.b)*vector.y+from4(deck.c)*vector.z;
}
// Recover a local geometric normal from four neighbouring depth rays. Use
// the shorter one-sided derivative at cut edges so the burning steel never
// borrows the depth of the wall behind it. The lamp itself is in 3D.
__device__ inline v3 facing(const Scope10 &u,v3 ray,float limit,uint2 xy,const float *depth) {
    if(limit>900.f || xy.x<1u || xy.y<1u || xy.x+1u>=u.dim.x || xy.y+1u>=u.dim.y)return -ray;
    v3 centre=ray*limit;
    v3 line=ray/dot(ray,u.camera.d);
    v3 tx=u.camera.r/u.camera.focal;
    v3 ty=-u.camera.u/u.camera.focal;
    unsigned id=xy.y*u.dim.x+xy.x;
    v3 a=centre-unit(line-tx)*depth[id-1];
    v3 b=unit(line+tx)*depth[id+1]-centre;
    v3 c=centre-unit(line-ty)*depth[id-u.dim.x];
    v3 h=unit(line+ty)*depth[id+u.dim.x]-centre;
    v3 dx=dot(a,a)<dot(b,b)?a:b;
    v3 dy=dot(c,c)<dot(h,h)?c:h;
    if(fmaxf(dot(dx,dx),dot(dy,dy))>256.f*sq(limit/u.camera.focal))return -ray;
    v3 n=unit(cross(unit(dx),unit(dy)));
    return dot(n,ray)>0.f?-n:n;
}
__device__ inline v3 spill(v3 o,v3 d,float limit,v3 steel,v3 normal,float strength,v3 color,
                    v3 lamp,float r) {
    // Direct light and the local specular lobe use the surface normal.
    // The deck mirror handles reflected plumes independently.
    if(strength<=.00001f || limit>900.f)return v3(0.f);
    v3 v=lamp-(o+d*limit);
    float q=dot(v,v)/(r*r);
    if(q>44.f)return v3(0.f);
    float att=(1.f-smooth(19.f,44.f,q))/(1.f+q);
    v3 incident=color*strength*att;
    float albedo=sat(.039f+lum(steel)*3.54f);
    v3 fromLight=unit(v);
    float cosLight=dot(normal,fromLight);
    float bounce=.049f*(1.f-smooth(.12f,1.71f,q));
    float diffuseResponse=.012f+bounce+.994f*smooth(-.161f,1.026f,cosLight);
    float lobe=powf(sat(dot(unit(fromLight-d),normal)),23.f);
    v3 diffuse=incident*(diffuseResponse*(.012f+albedo*.791f+.215f*lobe));
    return diffuse;
}
__device__ inline v3 feeder(v3 o,v3 d,float limit,v3 bg,v3 normal,float f,float t){
    // Inlet, white heat and gallery lamps. Ramp times correspond to
    // shatter.retime applied to ember.hangar_hit and bake_motion.live.
    float strike=.167018f*timed(1096.192f,1099.f,f)
                +.832982f*timed(1099.f,1100.91f,f)
                -.475199f*timed(1100.91f,1109.f,f);
    float broken=.461f*timed(96.f,99.f,t)+.539f*timed(99.f,102.f,t);
    float sleeve=timed(1097.18f,1098.f,f)-.334f*timed(1098.f,1098.74f,f)
                -.666f*timed(1098.74f,1099.165f,f);
    float liner=timed(1098.935f,1099.335f,f)-.386f*timed(1099.335f,1100.46f,f)
                -.438f*timed(1100.46f,1102.36f,f)-.176f*timed(1102.36f,1104.78f,f);
    v3 hot=v3(-115.45f,-162.42f,-12.34f);
    v3 sum=spill(o,d,limit,bg,normal,(21.3f+17.1f*(1.f-smooth(1098.52f,1101.f,f)))*strike,v3(1.f,.538f,.224f),hot,8.52f);
    sum+=spill(o,d,limit,bg,normal,3.98f*broken,v3(1.f,.326f,.076f),
               v3(-110.83f,-169.47f,-12.52f),6.f);
    sum+=spill(o,d,limit,bg,normal,2.4f*sleeve,v3(.472f,.728f,1.f),
               v3(-104.514f,-167.72f,-12.062f),1.25f);
    sum+=spill(o,d,limit,bg,normal,6.7f*liner,v3(1.f,.361f,.076f),
               v3(-107.293f,-168.154f,-12.186f),1.922f);
    // The event-lighting pass takes over when the wall opens.
    return bg+sum*(1.f-smooth(1101.74f,1105.f,f));
}
__device__ inline v3 vent(v3 o,v3 d,float limit,v3 bg,v3 normal,float t,int id,
                   cudaTextureObject_t atlas,float jitter,float samples) {
    bool hub=id>=3;
    bool nose=id==2;
    float birth=id==0?107.866f:id==1?110.493f:id==2?113.32f:id==3?108.91f:110.994f;
    float age=t-birth;
    if(age<=0.f || age>35.f || (hub && age>21.f))return bg;
    // The aft shafts, centre box and two nozzle lips have independent
    // histories. Released parcels retain the prescribed fraction of the
    // source velocity, entrain air and rise as their fuel burns off.
    float peak=id==0?111.93f:id==1?115.313f:115.48f;
    float flash=hub?envelope(age,.938f,6.687f,8.44f):
                      expf(-sq((t-peak)/2.53f))*sat(age*.42f);
    float venting=hub?flash:envelope(age,2.46f,6.45f,14.18f);
    float hold=hub?flash:envelope(age,.996f,10.6f,19.83f);
    float span=fminf(age,hub?5.84f:8.61f);
    v3 root=position(id,t);
    v3 earlier=position(id,t-span);
    v3 drift=hub?v3(-2.f,8.f,5.f):v3(-4.8f,8.35f,6.66f);
    float fraction=hub?.461f:.524f;
    v3 trail=mix(earlier,root,fraction)+drift*(span/24.f);
    // Downstream expansion and a little buoyancy. No billboard or
    // lens-centred glow. Everything below is clipped by the mesh depth.
    v3 shift=hub?v3(.21f,.762f,.486f):v3(0.f,.653f,1.08f+.16f*sinf(t*1.1f));
    root+=shift;
    trail+=shift+v3(-.21f,.31f,.021f*span*span);
    v3 axis=trail-root;
    float extent=fmaxf(.13f,billow::magnitude(axis));
    v3 dir=unit(axis);
    float wide=hub?.78f:(.43f+2.647f*sat(age/5.66f))*.834f;
    if(nose)wide*=.851f;
    float strength=hub?1.19f*flash:(.4826f*venting+.8307f*flash)*(nose?.591f:1.f);
    float spread=1.74f*wide;
    float opacity=hub?.681f:.924f;
    v3 heat=spill(o,d,limit,bg,normal,strength*(hub?1.13f:2.01f),v3(1.f,.301f,.057f),
                      root,hub?1.43f:2.91f);
    bg+=heat;
    v3 mid=root+axis*.5f;
    float bound=extent*.5f+spread;
    v3 rel=mid-o;
    float along=dot(rel,d);
    v3 nearLine=rel-d*along;
    float disc=bound*bound-dot(nearLine,nearLine);
    if(disc<=.00001f)return bg;
    float halfSpan=sqrtf(disc);
    float enter=fmaxf(0.f,along-halfSpan),leave=fminf(limit,along+halfSpan);
    if(leave<=enter)return bg;
    float n=(leave-enter)*(hub?6.88f:4.51f);
    int count=int(fminf(samples,fmaxf(7.f,n+1.f)));
    float stepLen=(leave-enter)/float(count);
    v3 q=o-root+d*(enter+jitter*stepLen);
    v3 phase=v3(5.217f,13.139f,-7.931f)*float(id+1);
    v3 color=v3(0.f);
    float trans=1.f;
    float envelopeEnd=hub?20.77f:34.79f;
    float tailFade=(1.f-smooth(envelopeEnd-5.8f,envelopeEnd,age))*(1.f-smooth(141.f,146.6f,t));
    v3 downwind=drift*(1.f/24.f);
    #pragma unroll 1
    for(int i=0;i<count;++i,q+=d*stepLen){
        float u=sat(dot(q,dir)/extent);
        float lag=u*span;
        v3 radial=q-axis*u;
        float normR=wide*(.845f+.265f*u);
        if(dot(radial,radial)>3.19f*normR*normR)continue;
        float at=age-lag;
        float carry=hub?envelope(at,.938f,6.687f,8.44f):envelope(at,.996f,10.6f,19.83f);
        if(carry+hold<.0005f)continue;
        float fuel=hub?carry:envelope(at,2.46f,6.45f,14.18f);
        float catchFire=hub?carry:expf(-sq((t-lag-peak)/2.53f))*sat(at*.42f);
        v3 packet=(q-downwind*age)*1.19f+phase;
        float4 large=billow::micro(atlas,packet);
        float4 eddy=billow::micro(atlas,packet*2.83f+from4(large)*1.19f);
        float4 fleck=billow::micro(atlas,packet*7.64f+from4(eddy)*1.37f);
        v3 v=radial/normR+.52f*from4(large)+.261f*from4(eddy)+.119f*from4(fleck);
        float turbulence=.53f*large.w+.32f*eddy.y+.223f*fleck.w;
        float radius=dot(v,v);
        float density=sat((.754f+turbulence-radius)*1.85f);
        if(density<.001f)continue;
        float flow=(.86f*carry+.14f*hold)*(1.f-smooth(.42f,1.23f,u));
        float soot=density*opacity*flow*tailFade;
        float attenuation=1.f-expf(-soot*stepLen*(hub?2.26f:1.55f));
        float burn=(.46f*fuel+.57f*catchFire)*(nose?.71f:1.f);
        float flame=sat((.68f+.48f*large.x+.37f*eddy.z+.29f*fleck.x
                              +.53f*turbulence-.51f*radius-.41f*u)*burn*1.46f);
        v3 smoke=mix(v3(.011f,.009f,.009f),v3(.138f,.146f,.158f),
                         sat(.47f+.25f*large.z+.18f*eddy.y-.39f*density));
        v3 amber=mix(v3(1.f,.108f,.011f),v3(1.f,.452f,.153f),smooth(.17f,.84f,flame));
        v3 hot=mix(amber,v3(1.f,.681f,.396f),smooth(.84f,1.f,flame));
        color+=trans*attenuation*(smoke+hot*(5.65f*flame*flame));
        trans*=1.f-attenuation;
        if(trans<.005f)break;
    }
    return bg*trans+color;
}
} // namespace bwIgnition10

__device__ inline v3 ignition10(const Scope10 &u,const Pose *poses,v3 eye,v3 ray,
                          float limit,v3 bg,uint2 xy,cudaTextureObject_t atlas,const float *depth) {
    if(u.stamp.y<1096.19f || u.stamp.y>=1213.f)return bg;
    if(u.stamp.y>=1105.f && u.stamp.y<1143.3f)return bg;
    Pose deck=poses[0];
    v3 o=bwIgnition10::deckVector(deck,eye-v3(deck.a.w,deck.b.w,deck.c.w));
    v3 d=bwIgnition10::deckVector(deck,ray);
    v3 toBay=v3(-144.f,-187.f,-15.f)-o;
    v3 closest=toBay-d*fmaxf(0.f,fminf(limit,dot(toBay,d)));
    if(dot(closest,closest)>103.f*103.f)return bg;
    v3 normal=bwIgnition10::deckVector(deck,bwIgnition10::facing(u,ray,limit,xy,depth));
    float t=18.f+24.f*(u.stamp.z+38.14f);
    if(u.stamp.y<1105.f)return bwIgnition10::feeder(o,d,limit,bg,normal,u.stamp.y,t);
    if(t<107.866f || t>=146.6f)return bg;
    float jitter=.053f+.894f*random01(xy.x+xy.y*u.dim.x+398921u*unsigned(u.randoms.z)+117u);
    #pragma unroll 1
    for(int j=0;j<5;++j){
        bg=bwIgnition10::vent(o,d,limit,bg,normal,t,j,atlas,jitter,u.plan.y>2?42.f:31.f);
    }
    return bg;
}
} // namespace bw
