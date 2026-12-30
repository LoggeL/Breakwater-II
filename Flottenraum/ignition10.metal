// Burnt fuel from the torn aircraft in bay 08. Coordinate frame is BW0,
// metres. The lamp keys are evaluated on the original ramped exposure clock.
// The five paths follow the same 120 Hz Bullet records as pc_thermal.py.
namespace bwIgnition10 {
// BEGIN TRACKS
constant float3 paths[210]={
    // Ldrive
    float3(-126.10769f,-169.03115f,-19.33164f),float3(-126.64367f,-170.82902f,-19.08083f),float3(-127.37219f,-172.43835f,-18.67837f),
    float3(-128.24612f,-173.88896f,-18.14877f),float3(-129.18810f,-175.21357f,-17.59889f),float3(-130.18029f,-176.43603f,-17.05166f),
    float3(-131.19310f,-177.63412f,-16.52289f),float3(-132.21502f,-178.82456f,-16.01532f),float3(-133.24158f,-180.00766f,-15.52900f),
    float3(-134.26977f,-181.18365f,-15.06391f),float3(-135.29742f,-182.35267f,-14.61992f),float3(-136.32301f,-183.51493f,-14.19687f),
    float3(-137.34544f,-184.67052f,-13.79461f),float3(-138.36385f,-185.81957f,-13.41292f),float3(-139.37758f,-186.96220f,-13.05160f),
    float3(-140.38610f,-188.09846f,-12.71043f),float3(-141.38898f,-189.22849f,-12.38918f),float3(-142.38591f,-190.35234f,-12.08764f),
    float3(-143.37664f,-191.47013f,-11.80557f),float3(-144.36099f,-192.58195f,-11.54275f),float3(-145.33887f,-193.68789f,-11.29896f),
    float3(-146.31021f,-194.78805f,-11.07400f),float3(-147.27503f,-195.88251f,-10.86766f),float3(-148.23332f,-196.97141f,-10.67977f),
    float3(-149.18517f,-198.05483f,-10.51014f),float3(-150.13066f,-199.13287f,-10.35861f),float3(-151.06989f,-200.20565f,-10.22504f),
    float3(-152.00297f,-201.27327f,-10.10928f),float3(-152.93003f,-202.33585f,-10.01121f),float3(-153.85122f,-203.39346f,-9.93071f),
    float3(-154.76664f,-204.44621f,-9.86766f),float3(-155.67644f,-205.49421f,-9.82197f),float3(-156.58075f,-206.53755f,-9.79354f),
    float3(-157.47969f,-207.57633f,-9.78228f),float3(-158.37338f,-208.61062f,-9.78810f),float3(-159.26195f,-209.64051f,-9.81092f),
    float3(-160.14550f,-210.66608f,-9.85065f),float3(-161.02412f,-211.68740f,-9.90723f),float3(-161.89795f,-212.70456f,-9.98055f),
    float3(-162.76706f,-213.71762f,-10.07056f),float3(-163.63154f,-214.72662f,-10.17718f),float3(-164.49149f,-215.73165f,-10.30031f),
    // Rdrive
    float3(-129.65470f,-169.12052f,-19.52100f),float3(-130.17506f,-171.01731f,-19.37053f),float3(-130.91458f,-172.91652f,-19.21487f),
    float3(-131.92778f,-174.82951f,-19.03209f),float3(-133.25971f,-176.77393f,-18.79941f),float3(-134.77983f,-178.64082f,-18.53530f),
    float3(-136.40960f,-180.42136f,-18.25656f),float3(-138.05173f,-182.17554f,-17.99427f),float3(-139.68761f,-183.91301f,-17.75288f),
    float3(-141.31384f,-185.63421f,-17.53215f),float3(-142.92775f,-187.33954f,-17.33181f),float3(-144.52733f,-189.02937f,-17.15157f),
    float3(-146.11100f,-190.70408f,-16.99115f),float3(-147.67757f,-192.36404f,-16.85025f),float3(-149.22622f,-194.00963f,-16.72857f),
    float3(-150.75639f,-195.64123f,-16.62582f),float3(-152.26778f,-197.25921f,-16.54169f),float3(-153.76026f,-198.86396f,-16.47591f),
    float3(-155.23389f,-200.45585f,-16.42821f),float3(-156.68887f,-202.03526f,-16.39833f),float3(-158.12547f,-203.60255f,-16.38604f),
    float3(-159.54411f,-205.15807f,-16.39110f),float3(-160.94520f,-206.70219f,-16.41331f),float3(-162.32927f,-208.23522f,-16.45246f),
    float3(-163.69680f,-209.75752f,-16.50838f),float3(-165.04765f,-211.26757f,-16.58401f),float3(-166.38233f,-212.76590f,-16.67887f),
    float3(-167.70154f,-214.25351f,-16.79179f),float3(-169.00594f,-215.73100f,-16.92215f),float3(-170.29652f,-217.19912f,-17.06869f),
    float3(-171.57941f,-218.62363f,-17.18022f),float3(-172.85435f,-220.01090f,-17.26592f),float3(-174.11778f,-221.38741f,-17.36418f),
    float3(-175.37013f,-222.75383f,-17.47557f),float3(-176.61188f,-224.11047f,-17.60019f),float3(-177.55427f,-225.45779f,-17.70524f),
    float3(-178.46965f,-226.79916f,-17.82209f),float3(-179.37760f,-228.13528f,-17.95293f),float3(-180.22295f,-229.45250f,-18.07502f),
    float3(-181.02192f,-230.77103f,-18.07052f),float3(-181.81098f,-232.08365f,-18.07245f),float3(-182.59122f,-233.39050f,-18.08071f),
    // Box
    float3(-127.65276f,-178.76289f,-19.66227f),float3(-128.07940f,-180.64274f,-19.57602f),float3(-128.59411f,-182.52397f,-19.49607f),
    float3(-129.15615f,-184.47966f,-19.41980f),float3(-129.77363f,-186.54491f,-19.34189f),float3(-130.42077f,-188.63834f,-19.27146f),
    float3(-131.08519f,-190.71741f,-19.21613f),float3(-131.76211f,-192.78143f,-19.17618f),float3(-132.44758f,-194.83070f,-19.15174f),
    float3(-133.13877f,-196.86540f,-19.14284f),float3(-133.83353f,-198.88576f,-19.14953f),float3(-134.52996f,-200.89215f,-19.17183f),
    float3(-135.22679f,-202.88482f,-19.20976f),float3(-135.92299f,-204.86401f,-19.26328f),float3(-136.61775f,-206.82992f,-19.33237f),
    float3(-137.31042f,-208.78279f,-19.41697f),float3(-138.00049f,-210.72281f,-19.51704f),float3(-138.68756f,-212.65019f,-19.63254f),
    float3(-139.37130f,-214.56515f,-19.76341f),float3(-140.05147f,-216.46788f,-19.90960f),float3(-140.72786f,-218.35854f,-20.07107f),
    float3(-141.40031f,-220.23735f,-20.24776f),float3(-142.06875f,-222.10451f,-20.43963f),float3(-142.73307f,-223.96016f,-20.64661f),
    float3(-143.39750f,-225.79473f,-20.82154f),float3(-144.05847f,-227.59893f,-20.90859f),float3(-144.69646f,-229.37856f,-20.90965f),
    float3(-145.33056f,-231.14450f,-20.90926f),float3(-145.96016f,-232.89738f,-20.90838f),float3(-146.58396f,-234.63842f,-20.91050f),
    float3(-147.20275f,-236.36444f,-20.89883f),float3(-147.81777f,-238.08099f,-20.90413f),float3(-148.42820f,-239.78626f,-20.91457f),
    float3(-149.03370f,-241.47581f,-20.90495f),float3(-149.63561f,-243.15635f,-20.91231f),float3(-150.23515f,-244.82507f,-20.92315f),
    float3(-150.82887f,-246.48154f,-20.92818f),float3(-151.41207f,-248.12475f,-20.91548f),float3(-151.99270f,-249.75730f,-20.90947f),
    float3(-152.57099f,-251.37944f,-20.91063f),float3(-153.14641f,-252.98891f,-20.90610f),float3(-153.71630f,-254.58777f,-20.90204f),
    // LJet
    float3(-126.53536f,-164.74605f,-19.59620f),float3(-127.21849f,-166.57222f,-19.43819f),float3(-127.99057f,-168.22699f,-19.34481f),
    float3(-128.84877f,-169.76318f,-19.25805f),float3(-129.86206f,-170.89523f,-19.09958f),float3(-130.99832f,-171.64551f,-18.85730f),
    float3(-132.16267f,-172.32407f,-18.60421f),float3(-133.33160f,-173.00159f,-18.36304f),float3(-134.50067f,-173.67819f,-18.13448f),
    float3(-135.66724f,-174.35374f,-17.91885f),float3(-136.82974f,-175.02798f,-17.71627f),float3(-137.98740f,-175.70073f,-17.52674f),
    float3(-139.13977f,-176.37169f,-17.35025f),float3(-140.28665f,-177.04065f,-17.18676f),float3(-141.42787f,-177.70732f,-17.03622f),
    float3(-142.56335f,-178.37143f,-16.89864f),float3(-143.69299f,-179.03276f,-16.77402f),float3(-144.81671f,-179.69106f,-16.66238f),
    float3(-145.93448f,-180.34610f,-16.56376f),float3(-147.04630f,-180.99768f,-16.47821f),float3(-148.15221f,-181.64563f,-16.40582f),
    float3(-149.25227f,-182.28976f,-16.34666f),float3(-150.34662f,-182.92996f,-16.30084f),float3(-151.43535f,-183.56607f,-16.26847f),
    float3(-152.51866f,-184.19795f,-16.24968f),float3(-153.59676f,-184.82556f,-16.24459f),float3(-154.66977f,-185.44881f,-16.25336f),
    float3(-155.73795f,-186.06758f,-16.27611f),float3(-156.80147f,-186.68192f,-16.31302f),float3(-157.86053f,-187.29169f,-16.36423f),
    float3(-158.91536f,-187.89693f,-16.42989f),float3(-159.96613f,-188.49760f,-16.51017f),float3(-161.01305f,-189.09370f,-16.60521f),
    float3(-162.05630f,-189.68523f,-16.71517f),float3(-163.09605f,-190.27217f,-16.84020f),float3(-164.13248f,-190.85458f,-16.98046f),
    float3(-165.16568f,-191.43243f,-17.13610f),float3(-166.19585f,-192.00578f,-17.30727f),float3(-167.22311f,-192.57465f,-17.49411f),
    float3(-168.24757f,-193.13905f,-17.69679f),float3(-169.26935f,-193.69904f,-17.91544f),float3(-170.28853f,-194.25462f,-18.15022f),
    // RJet
    float3(-129.49545f,-164.80951f,-19.63743f),float3(-130.03958f,-166.70415f,-19.42271f),float3(-130.87816f,-168.60110f,-19.17885f),
    float3(-131.83780f,-170.49078f,-18.94881f),float3(-132.92377f,-172.35666f,-18.71292f),float3(-134.49126f,-173.92065f,-18.34155f),
    float3(-136.47372f,-175.20515f,-17.84204f),float3(-138.49902f,-176.44954f,-17.34627f),float3(-140.50984f,-177.69020f,-16.87506f),
    float3(-142.50462f,-178.92653f,-16.42796f),float3(-144.48206f,-180.15794f,-16.00451f),float3(-146.44104f,-181.38390f,-15.60426f),
    float3(-148.38078f,-182.60384f,-15.22671f),float3(-150.30072f,-183.81725f,-14.87134f),float3(-152.20056f,-185.02370f,-14.53763f),
    float3(-154.08023f,-186.22278f,-14.22506f),float3(-155.93991f,-187.41405f,-13.93313f),float3(-157.77979f,-188.59720f,-13.66137f),
    float3(-159.60031f,-189.77187f,-13.40930f),float3(-161.40199f,-190.93771f,-13.17653f),float3(-163.18536f,-192.09447f,-12.96265f),
    float3(-164.95099f,-193.24188f,-12.76733f),float3(-166.69952f,-194.37968f,-12.59025f),float3(-168.43153f,-195.50764f,-12.43113f),
    float3(-170.14757f,-196.62564f,-12.28973f),float3(-171.84630f,-197.72867f,-12.17349f),float3(-173.52846f,-198.81630f,-12.08299f),
    float3(-175.19412f,-199.88890f,-12.01836f),float3(-176.84335f,-200.94716f,-11.97932f),float3(-178.47882f,-201.99403f,-11.95944f),
    float3(-180.10172f,-203.03036f,-11.95666f),float3(-181.71228f,-204.05614f,-11.97089f),float3(-183.31081f,-205.07137f,-12.00207f),
    float3(-184.89755f,-206.07605f,-12.05013f),float3(-186.47267f,-207.07030f,-12.11502f),float3(-187.01848f,-208.09683f,-12.08797f),
    float3(-187.47676f,-209.08714f,-12.07355f),float3(-187.93340f,-210.04814f,-12.07981f),float3(-187.98163f,-210.95586f,-12.11196f),
    float3(-187.98077f,-211.85626f,-12.16183f),float3(-187.97536f,-212.75223f,-12.22890f),float3(-187.96713f,-213.64436f,-12.31299f),
};
// END TRACKS

inline float3 position(int id,float t) {
    float q=min(40.999f,max(0.f,t-106.f));
    int a=int(q);
    return mix(paths[id*42+a],paths[id*42+a+1],q-float(a));
}
inline float timed(float a,float b,float t) { return saturate((t-a)/(b-a)); }
inline float envelope(float t,float rise,float hold,float fall) {
    return smoothstep(0.f,rise,t)*(1.f-smoothstep(hold+rise,hold+rise+fall,t));
}
inline float3 deckVector(Pose10 deck,float3 vector) {
    return deck.a.xyz*vector.x+deck.b.xyz*vector.y+deck.c.xyz*vector.z;
}
// Recover a local geometric normal from four neighbouring depth rays. Use
// the shorter one-sided derivative at cut edges so the burning steel never
// borrows the depth of the wall behind it. The lamp itself is in 3D.
inline float3 facing(constant Uniform10 &u,float3 ray,float limit,uint2 xy,depth2d<float> depth) {
    if(limit>900.f || xy.x<1u || xy.y<1u || xy.x+1u>=u.dim.x || xy.y+1u>=u.dim.y)return -ray;
    float3 centre=ray*limit;
    float3 line=ray/dot(ray,u.camera.d_y.xyz);
    float3 tx=u.camera.r_focal.xyz/u.camera.r_focal.w;
    float3 ty=-u.camera.u_x.xyz/u.camera.r_focal.w;
    float z=u.camera.eye_near.w;
    float3 a=centre-(line-tx)*(z/max(1.e-8f,depth.read(xy-uint2(1,0))));
    float3 b=(line+tx)*(z/max(1.e-8f,depth.read(xy+uint2(1,0))))-centre;
    float3 c=centre-(line-ty)*(z/max(1.e-8f,depth.read(xy-uint2(0,1))));
    float3 h=(line+ty)*(z/max(1.e-8f,depth.read(xy+uint2(0,1))))-centre;
    float3 dx=dot(a,a)<dot(b,b)?a:b;
    float3 dy=dot(c,c)<dot(h,h)?c:h;
    if(max(dot(dx,dx),dot(dy,dy))>256.f*square10(limit/u.camera.r_focal.w))return -ray;
    float3 n=norm10(cross(norm10(dx),norm10(dy)));
    return dot(n,ray)>0.f?-n:n;
}
inline float3 spill(float3 o,float3 d,float limit,float3 steel,float3 normal,float strength,float3 color,
                    float3 lamp,float r) {
    // Direct light and the local specular lobe use the surface normal.
    // The deck mirror handles reflected plumes independently.
    if(strength<=.00001f || limit>900.f)return float3(0.f);
    float3 v=lamp-(o+d*limit);
    float q=dot(v,v)/(r*r);
    if(q>44.f)return float3(0.f);
    float att=(1.f-smoothstep(19.f,44.f,q))/(1.f+q);
    float3 incident=color*strength*att;
    float albedo=saturate(.039f+lum10(steel)*3.54f);
    float3 fromLight=norm10(v);
    float cosLight=dot(normal,fromLight);
    float bounce=.049f*(1.f-smoothstep(.12f,1.71f,q));
    float diffuseResponse=.012f+bounce+.994f*smoothstep(-.161f,1.026f,cosLight);
    float lobe=pow(saturate(dot(norm10(fromLight-d),normal)),23.f);
    float3 diffuse=incident*(diffuseResponse*(.012f+albedo*.791f+.215f*lobe));
    return diffuse;
}
inline float3 feeder(float3 o,float3 d,float limit,float3 bg,float3 normal,float f,float t){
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
    float3 hot=float3(-115.45f,-162.42f,-12.34f);
    float3 sum=spill(o,d,limit,bg,normal,(21.3f+17.1f*(1.f-smoothstep(1098.52f,1101.f,f)))*strike,float3(1.f,.538f,.224f),hot,8.52f);
    sum+=spill(o,d,limit,bg,normal,3.98f*broken,float3(1.f,.326f,.076f),
               float3(-110.83f,-169.47f,-12.52f),6.f);
    sum+=spill(o,d,limit,bg,normal,2.4f*sleeve,float3(.472f,.728f,1.f),
               float3(-104.514f,-167.72f,-12.062f),1.25f);
    sum+=spill(o,d,limit,bg,normal,6.7f*liner,float3(1.f,.361f,.076f),
               float3(-107.293f,-168.154f,-12.186f),1.922f);
    // The event-lighting pass takes over when the wall opens.
    return bg+sum*(1.f-smoothstep(1101.74f,1105.f,f));
}
inline float3 vent(float3 o,float3 d,float limit,float3 bg,float3 normal,float t,int id,
                   texture3d<float> atlas,float jitter,float samples) {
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
                      exp(-square10((t-peak)/2.53f))*saturate(age*.42f);
    float venting=hub?flash:envelope(age,2.46f,6.45f,14.18f);
    float hold=hub?flash:envelope(age,.996f,10.6f,19.83f);
    float span=min(age,hub?5.84f:8.61f);
    float3 root=position(id,t);
    float3 earlier=position(id,t-span);
    float3 drift=hub?float3(-2.f,8.f,5.f):float3(-4.8f,8.35f,6.66f);
    float fraction=hub?.461f:.524f;
    float3 trail=mix(earlier,root,fraction)+drift*(span/24.f);
    // Downstream expansion and a little buoyancy. No billboard or
    // lens-centred glow. Everything below is clipped by the mesh depth.
    float3 shift=hub?float3(.21f,.762f,.486f):float3(0.f,.653f,1.08f+.16f*sin(t*1.1f));
    root+=shift;
    trail+=shift+float3(-.21f,.31f,.021f*span*span);
    float3 axis=trail-root;
    float extent=max(.13f,length(axis));
    float3 dir=norm10(axis);
    float wide=hub?.78f:(.43f+2.647f*saturate(age/5.66f))*.834f;
    if(nose)wide*=.851f;
    float strength=hub?1.19f*flash:(.4826f*venting+.8307f*flash)*(nose?.591f:1.f);
    float spread=1.74f*wide;
    float opacity=hub?.681f:.924f;
    float3 heat=spill(o,d,limit,bg,normal,strength*(hub?1.13f:2.01f),float3(1.f,.301f,.057f),
                      root,hub?1.43f:2.91f);
    bg+=heat;
    float3 mid=root+axis*.5f;
    float bound=extent*.5f+spread;
    float3 rel=mid-o;
    float along=dot(rel,d);
    float3 nearLine=rel-d*along;
    float disc=bound*bound-dot(nearLine,nearLine);
    if(disc<=.00001f)return bg;
    float halfSpan=sqrt(disc);
    float enter=max(0.f,along-halfSpan),leave=min(limit,along+halfSpan);
    if(leave<=enter)return bg;
    float n=(leave-enter)*(hub?6.88f:4.51f);
    int count=int(min(samples,max(7.f,n+1.f)));
    float stepLen=(leave-enter)/float(count);
    float3 q=o-root+d*(enter+jitter*stepLen);
    float3 phase=float3(5.217f,13.139f,-7.931f)*float(id+1);
    float3 color=float3(0.f);
    float trans=1.f;
    float envelopeEnd=hub?20.77f:34.79f;
    float tailFade=(1.f-smoothstep(envelopeEnd-5.8f,envelopeEnd,age))*(1.f-smoothstep(141.f,146.6f,t));
    float3 downwind=drift*(1.f/24.f);
    for(int i=0;i<count;++i,q+=d*stepLen){
        float u=saturate(dot(q,dir)/extent);
        float lag=u*span;
        float3 radial=q-axis*u;
        float normR=wide*(.845f+.265f*u);
        if(dot(radial,radial)>3.19f*normR*normR)continue;
        float at=age-lag;
        float carry=hub?envelope(at,.938f,6.687f,8.44f):envelope(at,.996f,10.6f,19.83f);
        if(carry+hold<.0005f)continue;
        float fuel=hub?carry:envelope(at,2.46f,6.45f,14.18f);
        float catchFire=hub?carry:exp(-square10((t-lag-peak)/2.53f))*saturate(at*.42f);
        float3 packet=(q-downwind*age)*1.19f+phase;
        float4 large=bwBillow10::micro(atlas,packet);
        float4 eddy=bwBillow10::micro(atlas,packet*2.83f+large.xyz*1.19f);
        float4 fleck=bwBillow10::micro(atlas,packet*7.64f+eddy.xyz*1.37f);
        float3 v=radial/normR+.52f*large.xyz+.261f*eddy.xyz+.119f*fleck.xyz;
        float turbulence=.53f*large.w+.32f*eddy.y+.223f*fleck.w;
        float radius=dot(v,v);
        float density=saturate((.754f+turbulence-radius)*1.85f);
        if(density<.001f)continue;
        float flow=(.86f*carry+.14f*hold)*(1.f-smoothstep(.42f,1.23f,u));
        float soot=density*opacity*flow*tailFade;
        float attenuation=1.f-exp(-soot*stepLen*(hub?2.26f:1.55f));
        float burn=(.46f*fuel+.57f*catchFire)*(nose?.71f:1.f);
        float flame=saturate((.68f+.48f*large.x+.37f*eddy.z+.29f*fleck.x
                              +.53f*turbulence-.51f*radius-.41f*u)*burn*1.46f);
        float3 smoke=mix(float3(.011f,.009f,.009f),float3(.138f,.146f,.158f),
                         saturate(.47f+.25f*large.z+.18f*eddy.y-.39f*density));
        float3 amber=mix(float3(1.f,.108f,.011f),float3(1.f,.452f,.153f),smoothstep(.17f,.84f,flame));
        float3 hot=mix(amber,float3(1.f,.681f,.396f),smoothstep(.84f,1.f,flame));
        color+=trans*attenuation*(smoke+hot*(5.65f*flame*flame));
        trans*=1.f-attenuation;
        if(trans<.005f)break;
    }
    return bg*trans+color;
}
} // namespace bwIgnition10

inline float3 ignition10(constant Uniform10 &u,const device Pose10 *poses,float3 eye,float3 ray,
                          float limit,float3 bg,uint2 xy,texture3d<float> atlas,depth2d<float> depth) {
    if(u.stamp.y<1096.19f || u.stamp.y>=1213.f)return bg;
    if(u.stamp.y>=1105.f && u.stamp.y<1143.3f)return bg;
    Pose10 deck=poses[0];
    float3 o=bwIgnition10::deckVector(deck,eye-float3(deck.a.w,deck.b.w,deck.c.w));
    float3 d=bwIgnition10::deckVector(deck,ray);
    float3 toBay=float3(-144.f,-187.f,-15.f)-o;
    float3 closest=toBay-d*max(0.f,min(limit,dot(toBay,d)));
    if(dot(closest,closest)>103.f*103.f)return bg;
    float3 normal=bwIgnition10::deckVector(deck,bwIgnition10::facing(u,ray,limit,xy,depth));
    float t=18.f+24.f*(u.stamp.z+38.14f);
    if(u.stamp.y<1105.f)return bwIgnition10::feeder(o,d,limit,bg,normal,u.stamp.y,t);
    if(t<107.866f || t>=146.6f)return bg;
    float jitter=.053f+.894f*rnd10(xy.x+xy.y*u.dim.x+398921u*uint(u.randoms.z)+117u);
    for(int j=0;j<5;++j){
        bg=bwIgnition10::vent(o,d,limit,bg,normal,t,j,atlas,jitter,u.plan.y>2?42.f:31.f);
    }
    return bg;
}
