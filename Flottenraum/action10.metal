// Exposure-time fire control. Round trails terminate at the recorded target.
// The same ray limit clips plumes and moving impact volumes against opaque steel.
#define BATTLE10
inline float distanceLine10(float3 eye,float3 dir,float3 a,float3 b,thread float &u,thread float &dist){
    float3 q=a-eye,d=b-a;
    float den=dot(d,dir),s=dot(q,dir);
    float3 dr=d-dir*den,dc=q-dir*s;
    u=saturate(-dot(dr,dc)/max(1.e-7f,dot(dr,dr)));
    dist=s+den*u;
    return length(dc+dr*u);
}
inline float3 trail10(float3 eye,float3 ray,float limit,Event10 e,float3 bg,float focal){
    float3 tip=e.b.xyz,a=e.a.xyz,d=norm10(tip-a);
    float span=distance(tip,a);
    float along,z;
    float3 tail=tip-d*(e.b.w+.61f*span);
    float r=distanceLine10(eye,ray,tail,tip,along,z);
    if(z<0.f||z>limit+1.f)return bg;
    float radius=max(.3f*e.a.w,.62f*z/focal);
    float v=r/radius;
    if(v>6.f)return bg;
    float head=exp(-1.04f*v*v)*(.08f+1.23f*along*along);
    float haze=exp(-.117f*v*v)*(.055f+.026f*along);
    float3 c=mix(e.rgbGain.rgb,float3(1),.42f*along);
    return bg+c*((head*8.46f+haze*1.6f)*e.rgbGain.a);
}
// Optional Cycles #14. Distances measured aft of the nose, in body lengths.
// This is the rounds.primer amber mesh profile, including the two gas cones.
// Intersect the actual scene depth so either barrel or the armour hides it.
inline float3 pitShell14(float3 eye,float3 ray,float limit,float3 bg,float3 tip,
                        float3 d,float span,float radius,float3 sun){
    float3 relative=eye-tip;
    float focus=-dot(relative+d*span,ray);
    float3 ball=relative+d*span+ray*focus;
    if(focus+1.02f*span<=0.f || focus-1.02f*span>=limit ||
       dot(ball,ball)>1.041f*span*span)return bg;
    // Resolve each closed frustum around the closest approach to minimise
    // cancellation across long camera distances. Last two columns are radii.
    const float profile[18][4]={
        {.968f,1.f,.130f,.107f}, {.774f,.968f,.130f,.130f},
        {.733f,.774f,.122f,.130f}, {.695f,.733f,.122f,.122f},
        {.641f,.695f,.123f,.122f}, {.317f,.641f,.123f,.123f},
        {.170f,.317f,.091f,.123f}, {.061f,.170f,.049f,.091f},
        {0.f,.061f,.004f,.049f}, {.977f,1.001f,.126f,.126f},
        {.8855f,.9145f,.132f,.132f}, {.8125f,.8275f,.132f,.132f},
        {.651f,.705f,.129f,.129f}, {.573f,.591f,.128f,.128f},
        {.371f,.385f,.125f,.125f}, {1.002f,1.024f,.111f,.111f},
        {1.0165f,1.4435f,.102f,.049f}, {1.440f,2.002f,.053f,.005f}
    };
    float3 p=relative+ray*focus;
    float h=-dot(p,d),dh=-dot(ray,d),scale=radius/.132f;
    float3 side=p+d*h,dr=ray+d*dh;
    float vr=dot(dr,dr),vx=dot(side,dr),vv=dot(side,side);
    int hit=-1;
    float best=limit;
    float3 normal=float3(0.f);
    for(int i=0;i<18;i++){
        float lo=profile[i][0]*span,hi=profile[i][1]*span;
        float r=profile[i][2]*scale,q=profile[i][3]*scale;
        float k=(q-r)/(hi-lo),r0=r+(h-lo)*k,s=k*dh;
        float A=vr-s*s,B=vx-s*r0,C=vv-r0*r0,det=B*B-A*C;
        if(det>0.f){
            float disc=sqrt(det),div=B<0.f?-B+disc:A;
            if(abs(div)>1.e-10f){
                float at=(B<0.f?C:-B-disc)/div;
                float z=h+at*dh,t=focus+at;
                if(t>0.f&&t<best&&z>=lo-.000025f&&z<=hi+.000025f){
                    best=t;hit=i;
                    normal=norm10(side+dr*at+d*(k*(r0+at*s)));
                }
            }
        }
        if(abs(dh)>.000001f){
            float at=((dh>0.f?lo:hi)-h)/dh,t=focus+at,cap=dh>0.f?r:q;
            float3 xy=side+dr*at;
            if(t>0.f&&t<best&&dot(xy,xy)<=cap*cap){
                best=t;hit=i;normal=dh>0.f?d:-d;
            }
        }
    }
    if(hit<0)return bg;
    // Amber driving rings and heel. Only this prop, no additional muzzle or
    // impact light, synthetic streak, procedural fume or world-space flare.
    if(hit==9||hit==15)return float3(1.f,.62f,.259f)*(31.f*.63f);
    if(hit==10||hit==16)return float3(1.f,.276f,.033f)*(13.9f*.76f);
    if(hit==11||hit==14||hit==17)return float3(1.f,.139f,.076f)*(2.191f*.87f);
    float axial=(h+(best-focus)*dh)/span;
    float3 paint=float3(.058f,.069f,.082f);
    if(hit==1||hit==12)paint=float3(.442f,.191f,.082f);
    if(hit==2||hit==7||hit==13)paint=float3(.145f,.165f,.177f);
    if(hit==3||hit==8)paint=float3(.183f,.209f,.222f);
    if(hit==4)paint=float3(.042f,.047f,.051f);
    if(hit==6)paint=float3(.081f,.094f,.107f);
    float fres=pow(1.f-saturate(dot(-ray,normal)),5.f);
    float glint=pow(saturate(dot(ray-normal*(2.f*dot(ray,normal)),sun)),33.f);
    float sky=saturate(.49f+.51f*normal.z);
    // A broad overcast highlight follows the cylindrical shoulder.
    float3 strip=norm10(d*dot(ray,d)-ray+float3(0.f,0.f,.183f));
    float sheen=pow(saturate(dot(normal,strip)),21.f)*((hit>=6&&hit<=8)?.31f:1.f);
    float turning=.98f+.019f*sin(253.f*axial);
    float3 key=float3(.168f,.216f,.275f)+sky*float3(.541f,.608f,.665f);
    // Short-range colour reflected by the two narrow luminous bands.
    float ring0=(axial-.378f)*61.f,ring1=(axial-.82f)*59.f;
    float reflected=.46f*(exp(-ring0*ring0)+exp(-ring1*ring1));
    return paint*turning*(key+.445f*saturate(dot(normal,sun))*float3(1.f,.914f,.815f))
           +float3(.252f,.278f,.301f)*sheen
           +float3(1.f,.133f,.043f)*reflected
           +float3(.141f,.167f,.196f)*fres+glint*float3(.48f,.41f,.36f);
}
// An actual shell inside the trail. Intersect its moving axisymmetric
// silhouette and shade in object coordinates, so a chase lens sees a
// rotating copper base while a wide lens still sees a brief streak.
inline float3 flight10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,float3 bg){
    float3 tip=e.b.xyz,tail=e.a.xyz,d=norm10(tip-tail);
    float rad=e.a.w,span=e.b.w;
    if(e.info.x==14.f&&e.info.w==-14.f)
        return pitShell14(eye,ray,limit,bg,tip,d,span,rad,u.sun.d_power.xyz);
    float3 base=tip-d*span,o=eye-base;
    float f=u.camera.r_focal.w;
    float pixels=rad*f/max(1.f,length(o));
    if(pixels<2.1f || span<.01f || dot(d,d)<.01f)return trail10(eye,ray,limit,e,bg,f);
    float spin=u.stamp.y*.737f+e.info.x;
    float z=dot(o,d),b=dot(ray,d);
    float3 v=o-z*d,dr=ray-b*d;
    float den=max(1.e-10f,dot(dr,dr));
    float l=-dot(v,dr)/den;
    float3 close=v+l*dr;
    float delta=rad*rad-dot(close,close);
    float limit0=limit,zpos=0,rim=0;
    float3 normal=float3(0.f);
    float3 travel;
    bool cap=false,nose=false;
    // Optional tracking-prop profile. Work in a ray frame close to the
    // shoulder to keep the conic roots stable even from a distant camera.
    bool rd13=e.info.x==13.f && e.info.w==-13.f;
    if(rd13){
        float src13=(u.stamp.y-672.f)*(5.f/13.f);
        spin=.0174532925f*(u.stamp.y<671.5f ? 71.f+(u.stamp.y-608.4f)*(864.f/62.6f)
            : 999.46f+src13*12.47f);
    }
    if(rd13 && delta>=0.f){
        const float h13[13]={0.f,.036f,.068f,.135f,.253f,.352f,.774f,2.642f,3.43f,4.022f,4.659f,5.161f,5.416f};
        const float r13[13]={.269f,.537f,.561f,.579f,.575f,.579f,.574f,.552f,.515f,.417f,.247f,.097f,.006f};
        float focus=-dot(o,ray);
        float3 side=v+dr*focus;
        float height=z+focus*b;
        float vx=dot(side,dr),vv=dot(side,side),vr=dot(dr,dr);
        float size=span/5.416f,rs=rad/.579f;
        for(int i=0;i<12;i++){
            float lo=h13[i]*size,hi=h13[i+1]*size;
            float slope=rs*(r13[i+1]-r13[i])/(hi-lo);
            float r0=rs*r13[i]+slope*(height-lo),s=slope*b;
            float A=vr-s*s,B=vx-s*r0,C=vv-r0*r0;
            float det=B*B-A*C;
            if(det<=0.f)continue;
            float root=sqrt(det);
            float den13=B<0.f ? -B+root : A;
            if(abs(den13)<1.e-10f)continue;
            float u13=(B<0.f ? C : -B-root)/den13;
            float t=focus+u13,h=height+b*u13;
            if(t<=0.f||t>=limit0||h<lo-.00008f||h>hi+.00008f)continue;
            limit0=t;
            normal=norm10(side+dr*u13-d*(slope*(r0+s*u13)));
        }
        // Close both ends of the solid with real discs.
        if(abs(b)>.00001f){
            float plane=b>0.f?-z/b:(span-z)/b;
            float radius13=rs*(b>0.f?.269f:.006f);
            float3 p=v+dr*plane;
            if(plane>0.f&&plane<limit0&&dot(p,p)<=radius13*radius13){
                cap=b>0.f;limit0=plane;normal=cap?-d:d;
            }
        }
        // The small primer disc and the next bevel share the end stamp.
        cap=cap||(limit0<limit && z+limit0*b<.037f*size);
    }else if(delta>=0.f){
        float a=l-sqrt(delta/den),h=z+a*b;
        if(a>0.f && a<limit0 && h>=0 && h<=span-rad){
            limit0=a;normal=norm10(v+a*dr);
        }
        float plane=-z/b;
        if(plane>0.f&&plane<limit0&&b>0.f&&length(v+dr*plane)<=rad){
            cap=true;limit0=plane;normal=-d;
        }
        float3 v2=o-d*(span-rad);
        float centre=-dot(v2,ray);
        float3 dist=v2+ray*centre;
        float offset=square10(rad)-dot(dist,dist);
        float t=centre-sqrt(max(0.f,offset));
        if(offset>0.f && t>0.f && t<limit0){
            cap=false;nose=true;limit0=t;normal=norm10(v2+ray*t);
        }
    }
    float3 result=bg;
    float strength=e.rgbGain.w;
    if(limit0<limit){
        travel=o+ray*limit0;zpos=dot(travel,d);
        float3 off=(travel-d*zpos)/rad;
        float3 x=norm10(cross(d,float3(0,0,1))),y=cross(x,d);
        float2 rot=float2(cos(spin),sin(spin));
        float2 q=float2(dot(off,x),dot(off,y));
        q=float2(dot(rot,q),q.y*rot.x-q.x*rot.y);
        float angle=atan2(q.y,q.x);
        rim=length(q);
        float3 uv=float3(q,zpos/rad);
        float rough=noise10(uv*31.f);
        float scratch=noise10(uv*float3(127,127,7));
        float bands=1.f-smoothstep(.04f,.065f,min(abs(zpos/rad-.4f),abs(zpos/rad-.63f)));
        if(rd13){
            float along=zpos*5.416f/span;
            float bevel=min(abs(along-.135f),min(abs(along-.352f),abs(along-.762f)));
            bands=1.f-smoothstep(.017f,.039f,bevel);
        }
        float scrape=.55f+.286f*rough+.162f*scratch;
        float3 paint=mix(float3(.044,.059,.067),float3(.313,.104,.029),max(bands,float(cap||zpos/rad<.18f)));
        if(rd13 && !cap){
            float along=zpos*5.416f/span;
            float copper=1.f-smoothstep(.785f,.86f,along);
            paint=mix(float3(.034f,.048f,.061f),float3(.307f,.104f,.032f),copper);
            paint*=1.f-.54f*bands;
        }
        if(cap){
            float outerRing=smoothstep(.68f,.71f,rim)*(1.f-smoothstep(.86f,.88f,rim));
            float lip=abs(rim-.779f)-.048f;
            float scratchRing=1.f-smoothstep(.004f,.02f,abs(rim-.452f));
            float stamp=cos(17.f*angle+sin(angle*10.f))*.5f+.5f;
            float lathe=sin(rim*147.f)*.5f+.5f;
            paint*=.82f+.222f*lathe-.637f*outerRing*(.36f+.64f*stamp)-.32f*scratchRing;
            paint*=.86f+.14f*rough-.26f*(1.f-smoothstep(-.05f,.012f,lip));
            paint+=.075f*scratch*scratch*scratch;
            paint=mix(paint,float3(.094,.043,.021),1.f-smoothstep(.177f,.212f,rim));
            normal=norm10(-d+off*(1.17f*smoothstep(.87f,1.f,rim)+.16f*lathe+.9f*outerRing*cos(38.f*rim))+
                y*rough*.14f);
        }else{
            float3 tangent=norm10(cross(d,normal));
            float helical=sin(angle*61.f+zpos*2.f);
            paint*=.76f+.287f*scratch+.147f*helical-.32f*exp(-square10((zpos/rad-2.22f)*9.f));
            normal=norm10(normal+tangent*(helical*.016f+scratch*.05f));
        }
        float fres=.03f+.97f*P510(1.f-saturate(dot(-ray,normal)));
        float glint=pow(saturate(dot(reflect(ray,normal),u.sun.d_power.xyz)),19.f);
        float3 light=float3(.28,.321,.41)*(.82f+.5f*normal.z)+u.sun.color_sky.xyz*(.98f*saturate(dot(normal,u.sun.d_power.xyz)));
        float3 surface=paint*scrape*light+float3(.29,.374,.416)*fres*(.641f+.49f*rough)+glint*float3(2.5,1.9,1.5);
        float glow=cap?(.044f+.077f*rim+.066f*noise10(uv*5.f)):(.047f*bands+.016f);
        if(cap){
            surface+=float3(.617,.06,.008)*smoothstep(.72f,.81f,rim)*(1.f-smoothstep(.82f,.855f,rim))*(.21f+scratch*.4f);
            surface+=float3(1.05,.133,.012)*exp(-square10(rim*7.9f));
        }
        surface+=float3(.72,.143,.025)*glow;

        if(rd13){
            float along=zpos*5.416f/span;
            float patina=smoothstep(.036f,.88f,rough);
            float turning=.5f+.5f*sin(along*366.f+scratch*2.7f);
            float ring=1.f-smoothstep(.008f,.026f,min(abs(along-2.505f),abs(along-3.237f)));
            float grain13=(.65f+.31f*patina+.08f*turning)*(1.f-.52f*ring);
            float edge=smoothstep(.41f,1.f,fres);
            float sky13=smoothstep(-.84f,.77f,normal.z);
            surface*=grain13*(cap?.58f:.79f);
            if(!cap){
                float heel=1.f-smoothstep(.74f,.85f,along);
                float3 fill=mix(float3(.018f,.032f,.041f),float3(.171f,.064f,.022f),heel);
                surface+=fill*grain13*(.29f+sky13+.126f*edge);
            }
        }
        result=mix(bg,surface,strength);
    }
    float streak=smoothstep(2.f,9.f,pixels);
    float3 distant=trail10(eye,ray,limit,e,bg,f);
    if(limit0>=limit){
        float along,dist;
        float3 aft=base-d*min(span*4.f,.5f*length(o));
        float q=distanceLine10(eye,ray,base,aft,along,dist);
        if(dist>0.f&&dist<limit&&q<rad*4.f){
            float3 q3=(o+ray*dist)/rad;
            float turbulence=noise10(q3*1.24f+float3(u.stamp.y*.258f,0.f,.148f*u.stamp.y));
            float halo=exp(-square10(q/rad)*.724f)*(1.f-along)*(turbulence+.06f)*.34f;
            float flare=(e.info.x==13.f?1.f:0.f)*(1.f-smoothstep(674.f,678.9f,u.stamp.y));
            // Narrow tracer inside the wider luminous wake. The tracer
            // terminates at the recessed cap, even in a full profile shot.
            float tracer=exp(-square10(q/rad)*184.f)*(1.f-.35f*along);
            float hotbase=exp(-square10(q/rad)*13.2f)*exp(-along*7.f);
            result+=halo*e.rgbGain.rgb*strength;
            result+=float3(1.f,.624f,.31f)*flare*strength*(1.71f*tracer+1.94f*hotbase);
        }
    }
    return mix(distant,result,streak);
}
inline float3 cannon10(float3 eye,float3 ray,float limit,Event10 e,float3 bg){
    float age=e.b.w,part=saturate(age/max(.001f,e.info.w)),r=e.a.w;
    float3 d=e.b.xyz,mouth=e.a.xyz;
    float z,a;
    float3 head=mouth+d*r*(1.71f+1.45f*part);
    float dx=distanceLine10(eye,ray,mouth,head,a,z);
    if(z<=0||z>=limit+r*2.f||dx>2.4f*r)return bg;
    float3 p=(eye+z*ray-mouth)/r;
    float haze=noise10(3.83f*p+float3(e.info.x,12,-age*6.71f));
    float size=r*(.33f+.427f*sin(a*2.7f)+.44f*part);
    float core=exp(-square10(dx/size)*(1.79f+1.94f*haze))*(1.f-.63f*a);
    float glow=exp(-square10(dx/r)*.61f)*.1f;
    float active=e.rgbGain.w*exp(-2.87f*part);
    float occlude=1.f-smoothstep(limit-r,limit+2.f*r,z);
    float3 flame=mix(float3(1,.31,.06),float3(1,.831,.54),saturate(core*2.f));
    return bg+flame*active*(core*14.f+glow*1.27f)*occlude;
}
inline float plumeNoise10(float3 x,float time){
    float p1=noise10(x*1.83f+float3(0,time*.25f,-time*.83f));
    float p2=noise10(x*4.953f+float3(2*time,2.4,-time*1.44));
    float p3=noise10(x*12.69f+float3(11.13,-time*2.6,-time*2.47));
    float p4=noise10(x*29.12f+float3(1.7,-time*3.1,-time*3.7));
    return p1*.501f+p2*.273f+p3*.15f+p4*.076f;
}
inline float3 volumeFire10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 event,float3 background){
    float age=event.b.w;
    float part=saturate(age/max(.01f,event.info.w));
    int kind=int(event.info.z+.25f);
    bool vent=kind==8,gun=kind==3||kind==6,breach=kind==4||kind==5;
    float3 push=norm10(event.b.xyz);
    float rad=max(2.f,event.a.w);
    float grow=1.f-exp(-age*(gun?6.f:8.f));
    float strength=event.rgbGain.w;
    float scale=vent?rad:rad*(.261f+grow*.871f+.62f*part);
    float3 direction=gun?norm10(push*.29f+float3(.12f,-.21f,.971f)):push;
    if(kind==5)direction=norm10(float3(-.14f,-.27f,1.f));
    if(kind==4)direction=norm10(float3(-.2f,-1.f,.22f));
    if(vent)direction=norm10(push);
    float3 origin=event.a.xyz;
    float3 axis=direction*scale*(vent?1.07f:.79f*grow);
    float3 lift=float3(.03f,-.1f,.45f)*scale*(vent?1.f:part);
    float3 eyeLocal=eye-origin;
    float3 v=axis+lift-eyeLocal;
    float mid=dot(ray,v);
    float3 dv=v-mid*ray;
    float diameter=vent?scale*2.65f:scale*2.37f;
    float spacing=diameter*diameter-dot(dv,dv);
    if(spacing<=0 || mid+diameter<0)return background;
    float halfChord=sqrt(spacing),near=max(.1f,mid-halfChord),far=min(limit,mid+halfChord);
    float3 c=background;
    if(limit<1.e5f){
        float3 w=eyeLocal+limit*ray;
        float falloff=saturate(1.f-length(w)/max(rad*2.11f,scale*1.76f));
        float incident=(vent?.09f:1.75f*exp(-part*4.9f))*strength;
        if(int(event.info.x+.25f)==6)incident*=smoothstep(0.f,.93f,spacing/(diameter*diameter));
        c+=float3(1.1,.254,.052)*falloff*falloff*incident;
    }
    if(far<=near)return c;
    int count=u.plan.y>2?30:24;
    float step=(far-near)/count;
    float3 local=(eyeLocal+ray*near-axis-lift)/scale;
    float3 delta=ray*(step/scale);
    float jitter=.34f+.32f*rnd10(uint(u.plan.x*32839u)+uint(event.info.x*4721.f));
    local+=delta*jitter;
    float3 emission=0;
    float trans=1.f;
    float seed=event.info.x*.93821f;
    float early=vent?.026f:exp(-age*2.57f);
    for(int k=0;k<count;k++,local+=delta){
        float h=dot(local,direction);
        float3 coord=local-direction*h*(vent?.59f:.36f);
        float dst=length(coord);
        if(dst>=1.48f)continue;
        float3 cloud=coord+float3(seed,3.f*seed+4.9f,-age*.38f);
        float n=plumeNoise10(cloud,age);
        float core=(1.03f-dst)+1.4f*(n-.5f);
        float density=smoothstep(.04f,.59f,core);
        if(density<.001f)continue;
        float fade=vent?.85f:1.f-smoothstep(.7f,1.f,part);
        float extinction=density*(4.32f+5.52f*n)*strength*fade;
        float absorb=1.f-exp(-extinction*(step/scale));
        float lambert=saturate(.51f+.42f*dot(coord,u.sun.d_power.xyz));
        float3 smoke=mix(float3(.003,.004,.005),float3(.097,.109,.133),lambert*(.29f+.71f*(1.f-density)));
        float flame=core+.59f*early-.517f*part-.16f*h-.18f;
        if(vent)flame=core-.46f-.452f*h-.2f*part;
        float heat=smoothstep(.39f,1.08f,flame);
        float3 glow=mix(float3(1.1,.089,.009),float3(1.04,.49,.108),heat);
        glow=mix(glow,float3(1,.86,.61),smoothstep(.76f,1.f,heat));
        float light=vent?(1.8f*heat*heat):(15.f*early+3.3f)*(1.f-.804f*part)*heat*heat;
        emission+=trans*absorb*(smoke+glow*light);
        trans*=1.f-absorb;
        if(trans<.005f)break;
    }
    return c*trans+emission;
}
inline float3 contact10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,float3 bg){
    float a=u.stamp.y-672.0505f;
    if(a<0.f||a>=14.9f)return bg;
    float3 pos=e.a.xyz,n=e.b.xyz,w=eye-pos;
    float dist=-dot(ray,w);
    if(dist<0.f || dist>limit+32.f)return bg;
    float3 near=w+dist*ray;
    if(dot(near,near)>29.f*29.f)return bg;
    float3 tangent=norm10(cross(n,float3(0,0,1)));
    float3 bit=cross(n,tangent);
    float3 c=bg;
    float fade=smoothstep(.04f,1.9f,a)*(1.f-smoothstep(8.f,14.9f,a));
    float3 vapour=pos+n*min(8.7f,.69f*a)+bit*(.017f*a*a)-tangent*(.28f*a);
    float d0=dot(vapour-eye,ray);
    float3 q=eye+ray*d0-vapour;
    float f=noise10(q*.8f+float3(0,.29f*a,-.14f*a));
    float haze=exp(-dot(q,q)/square10(1.34f+.77f*a));
    if(d0<=limit+1.f)c=mix(c,float3(.158,.129,.114)*(.51f+.91f*f),fade*.64f*haze*(.49f+.71f*f));
    float pulse=smoothstep(0.f,.44f,a)*(1.f-smoothstep(1.9f,5.641f,a));
    float3 dab=eye+ray*min(dist,limit)-pos;
    float spill=exp(-dot(dab,dab)*.115f);
    c+=float3(1.0f,.586f,.215f)*pulse*(1.57f*spill+.29f*spill*spill);
    // The projected embers now come from the simulated contact.
    return c;
}
// Combustion around the torn S2 hoist. Coordinates in metres relative to
// Cast10's socket, in the moving carrier basis. The cable runs behind the
// lift are exposed, but the centre and the forward half have no fuel.
inline float3 stack20(constant Uniform10 &u,Pose10 carrier,float3 eye,float3 ray,float limit,
                      Event10 e,float3 bg,uint2 xy,texture3d<float> atlas){
    float age=e.b.w;
    float live=e.rgbGain.w*smoothstep(1.857f,2.079f,age)*(1.f-smoothstep(4.25f,8.75f,age));
    if(live<.001f)return bg;
    float3 ex=float3(carrier.a.x,carrier.b.x,carrier.c.x);
    float3 ey=float3(carrier.a.y,carrier.b.y,carrier.c.y);
    float3 ez=float3(carrier.a.z,carrier.b.z,carrier.c.z);
    float3 p=bwTail10::project(eye-e.a.xyz,ex,ey,ez),w=bwTail10::project(ray,ex,ey,ez);
    float2 hit;
    if(!bwTail10::slab(p,w,float3(-51.f,-9.f,-21.f),float3(30.f,37.f,46.f),limit,hit))return bg;
    // The first opaque face caps the integration, including metal inside the hoist.
    // Fix the sample positions to the entrance of the volume. A moving
    // girder behind the fire can shorten only the last interval in front of it.
    float travel=hit.y-hit.x;
    float stride=u.plan.y>2?.7042f:.941f;
    uint steps=uint(1.f+travel/stride);
    float jitter=.053f+.894f*rnd10(xy.x+xy.y*u.dim.x+398921u*uint(u.randoms.z)+811u);
    float3 first=p+w*hit.x;
    float3 color=float3(0.f);
    float tr=1.f;
    float t=age-1.853f;
    float gust=1.f+.17f*sin(8.7f*t)+.08f*sin(14.71f*t+.3f);
    float pulse=.14f*sin(9.31f*t),leak=.19f*sin(13.13f*t+.29f);
    for(uint k=0;k<steps;k++){
        float flown=stride*float(k);
        float ds=min(stride,travel-flown);
        if(ds<=0.f)break;
        float3 q=first+w*(flown+jitter*ds);
        // Below the coaming flames rise along the cable trunks. Only above
        // the break do they catch the crosswind that carries the main column.
        float lift=smoothstep(-3.f,31.f,q.z);
        float3 v=q+float3(max(0.f,q.z+5.f)*(.084f+.346f*lift),lift*3.1f,0.f);
        // Keep the outer support soft even when a gust stretches a tip.
        if(dot(v,v)>2450.f||v.x>25.f||v.x< -26.f||v.y< -4.f||v.y>34.f)continue;
        float3 parcel=v*float3(.145f,.163f,.077f)+float3(.43f*t,-.14f*t,-3.22f*t);
        float4 roll=bwBillow10::micro(atlas,parcel);
        float4 fold=bwBillow10::micro(atlas,parcel*2.25f+roll.xyz*.78f);
        float4 tip=bwBillow10::micro(atlas,parcel*5.61f+fold.xyz*1.12f);
        float4 mist=bwBillow10::micro(atlas,parcel*10.79f+tip.xyz*.83f);
        float3 a=v+(roll.xyz*5.16f+fold.xyz*2.72f+tip.xyz*1.35f+mist.xyz*.78f)*(.82f+.94f*lift);
        float3 l=(a-float3(-10.4f,14.f,1.f))*float3(.147f,.183f,.047f);
        float3 m=(a-float3(1.f,17.f,7.f))*float3(.128f,.131f,.036f);
        float3 r=(a-float3(12.6f,11.8f,1.f))*float3(.175f,.17f,.051f);
        float fuel=max(1.14f+leak-dot(l,l)+.21f*roll.x,max(1.03f+pulse-dot(m,m)+.18f*fold.y,1.04f-.57f*leak-dot(r,r)+.23f*roll.z));
        float rag=.74f*roll.w+.68f*fold.w+.48f*tip.w+.29f*mist.w;
        float mixIn=fuel+rag-.23f*lift;
        float body=smoothstep(-.46f,.58f,mixIn);
        if(body<.0005f)continue;
        float hot=smoothstep(.014f,1.39f,mixIn+.29f*tip.y-.23f*mist.x);
        float heat=hot*hot;
        float fuelBed=smoothstep(-20.9f,-13.8f,q.z);
        float fade=(1.f-smoothstep(1850.f,2430.f,dot(v,v)))*(1.f-smoothstep(37.f,45.f,q.z));
        fade*=smoothstep(-26.f,-20.f,v.x)*(1.f-smoothstep(21.f,25.f,v.x));
        fade*=smoothstep(-4.f,2.f,v.y)*(1.f-smoothstep(27.f,34.f,v.y));
        float density=body*fuelBed*(.078f+.143f*hot)*fade;
        float alpha=1.f-exp(-density*ds*live);
        float3 flame=mix(float3(1.f,.049f,.006f),float3(1.f,.251f,.064f),heat);
        flame=mix(flame,float3(1.f,.611f,.31f),smoothstep(.84f,1.f,hot));
        float3 soot=float3(.031f,.033f,.042f)*(.76f+.59f*roll.w+.36f*mist.x);
        color+=tr*alpha*(soot+flame*(4.92f*gust*heat));
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}

// Continuous fire and advected soot. The curved centreline is reconstructed
// from pose history on the host. Distort it in a co-moving parcel frame.
inline float3 column10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,
                       float3 bg,uint2 xy,texture3d<float> atlas){
    float3 o=eye-e.a.xyz;
    float span=length(e.b.xyz);
    float3 axis=e.b.xyz/span;
    int id=int(e.info.x+.25f);
    bool inner=id==120,bay=id==20,fan=id==22;
    float vented=id==43?smoothstep(1.922f,2.148f,e.b.w):0.f;
    bool magazines=id>=340&&id<=342;
    bool picket=id==6,vent=id==25||id==32,spent=id==130||id==131;
    float3 right=norm10(cross(axis,inner?float3(1,0,0):float3(0,1,0)));
    float3 top=cross(right,axis);
    float3 p=bwTail10::project(o,right,top,axis),w=bwTail10::project(ray,right,top,axis);
    float2 arc=float2(dot(e.rgbGain.xyz,right),dot(e.rgbGain.xyz,top));
    float r0=e.a.w,r1=e.info.w;
    float age=e.b.w,seed=e.info.x;
    float duration=e.info.y;
    float3 phase=fract(seed*float3(.1731f,.4237f,.7021f))*31.f;
    float flicker=.86f+.12f*sin(age*7.23f+seed)+.08f*cos(age*14.23f-seed*.87f);
    // The local soot patch follows the same socket as the flame. Keep it
    // off the sea surface once the opening reaches the waterline.
    if(!spent&&limit<1.e5f&&eye.z+ray.z*limit>4.f){
        float3 v=(o+ray*limit)/r0;
        float d2=dot(v,v);
        if(d2<21.f){
            float3 zone=v;
            if(bay)zone=(zone+float3(.88f,0.f,-.46f))*float3(.61f,1.f,.89f);
            float4 soot=bwBillow10::micro(atlas,v*1.72f+phase);
            float4 fleck=bwBillow10::micro(atlas,v*6.37f+soot.xyz*1.28f);
            float stain=1.f-smoothstep(.49f,2.38f,length(zone)+.77f*soot.w+.48f*fleck.z);
            float shade=stain*(1.f-smoothstep(14.f,21.f,d2))*e.rgbGain.w;
            if(id==43)shade*=1.f-.87f*vented;
            bg*=1.f-saturate(shade)*float3(.86f,.91f,.93f);
            float reflection=square10(saturate(1.f-sqrt(d2)/(inner?2.67f:2.43f)))*e.rgbGain.w*flicker;
            if(id==43)reflection*=1.f-vented;
            // The unbroken lower race shields the socket from the
            // first wash of fire. Ease back into the ordinary wake.
            if(id==14)reflection*=.38f+.62f*smoothstep(2.21f,5.94f,age);
            if(vent||picket){
                // Surface-locked spall, irregular oxide edge and a cooling lip.
                float3 face=v*float3(.78f,1.f,1.f);
                float bevel=length(face)+.45f*soot.x+.53f*fleck.y;
                float rim=exp(-square10((bevel-.77f)*4.84f));
                float temp=max(0.f,.51f+.5f*fleck.w+.32f*soot.w)*exp(-age*(picket?.74f:.55f));
                bg*=1.f-.93f*shade*(1.f-smoothstep(.22f,.84f,bevel));
                bg+=float3(3.9f,.51f,.037f)*rim*temp*shade*flicker;
                reflection*=temp;
            }
            if(id==43||id==14||id==340||id==341){
                // The cavity stays bright, the thin outer lip cools quickly.
                reflection*=.326f+.688f*exp(-2.41f*d2);
                // Oxide flakes along the internal ring catch light from below.
                float openFace=length(v)+.23f*soot.w+.22f*fleck.y;
                float gleam=exp(-square10((openFace-.79f)*5.84f));
                float glow=smoothstep(.22f,.69f,fleck.x+.38f*soot.w+.16f);
                float cooling=exp(-.51f*max(0.f,age-1.6f));
                bg+=float3(2.6f,.87f,.21f)*gleam*glow*shade*flicker*cooling;
                bg+=float3(1.f,.343f,.094f)*reflection*(.21f+min(.48f,3.64f*lum10(bg)));
            }else bg+=float3(1.f,.190f,.025f)*reflection*(.24f+min(.52f,3.8f*lum10(bg)));
        }
    }
    float2 pad=float2(1.69f*r1);
    float2 hit;
    if(!bwTail10::slab(p,w,float3(min(1.16f*arc,0.f)-pad,-.81f*r0),float3(max(1.16f*arc,0.f)+pad,span),limit,hit))return bg;
    float px=r0*u.camera.r_focal.w/max(1.f,(hit.x+hit.y)*.5f);
    if(px<.24f)return bg;
    float detail=smoothstep(2.f,23.f,px);
    float closeup=smoothstep(32.f,112.f,px);
    uint maxSteps=uint(mix(15.f,u.plan.y>2?49.f:37.f,detail)+37.f*closeup);
    float budget=(.54f*r0+.097f*r1)*(1.f-.57f*closeup);
    uint steps=clamp(uint((hit.y-hit.x)*(1.47f+1.48f*detail)/budget+1.f),7u,maxSteps);
    float ds=(hit.y-hit.x)/float(steps);
    float jitter=.08f+.84f*rnd10(xy.y*u.dim.x+xy.x+398921u*uint(u.randoms.z)+uint(id)*2153u);
    float dist=hit.x+jitter*ds;
    float3 q=p+w*dist;
    float tr=1.f;
    float3 color=0;
    for(uint k=0;k<steps;k++,dist+=ds,q+=w*ds){
        float z=eye.z+ray.z*dist;
        if(z<0.f)continue;
        float s=saturate(q.z/span);
        float2 local=q.xy-arc*(4.f*s*(1.f-s)*(1.78f-1.56f*s));
        float r=mix(r0,r1,s*(1.39f-.39f*s));
        if(dot(local,local)>2.85f*r*r)continue;
        float2 uv=local/r;
        float elapsed=duration*(s+.23f*s*(1.f-s)/(.182f+s));
        float born=age-elapsed;
        // Bound the axial gradient at the source. Tilt the eddies through
        // the flow, avoiding sheets when the lens crosses the release plane.
        float inlet=min(0.f,q.z/r0);
        float4 roll=bwBillow10::micro(atlas,float3(.3f*born+.53f*uv.x,-.45f*born+.53f*uv.y,1.42f*born-inlet)+phase.zxy);
        uv+=(.078f+.34f*s)*roll.xy;
        float rate=magazines?(id==342?12.61f:9.51f):spent?10.2f:picket?10.7f:vent?7.2f:inner?8.3f:3.58f;
        float advect=-born*rate+1.55f*inlet+.73f*roll.z+.27f*uv.x-.43f*uv.y;
        float3 parcel=float3(uv*1.73f,advect)+phase;
        float4 large=bwBillow10::micro(atlas,parcel);
        float4 mid=bwBillow10::micro(atlas,parcel.zxy*2.35f+large.xyz*1.31f);
        float4 grit=bwBillow10::micro(atlas,parcel.yzx*5.79f+mid.xyz*1.08f);
        float4 fine=bwBillow10::micro(atlas,parcel*12.69f+grit.zxy*1.36f);
        uv+=(.37f+.24f*s)*large.xy+.24f*mid.xy+.115f*grit.yz+.062f*fine.zy;
        if(magazines){
            float eddy=.41f+.11f*roll.z;
            uv.x+=eddy*(mid.z-.48f*grit.y+.27f*fine.w);
            uv.y+=eddy*(large.x+.53f*roll.y-.66f*grit.x);
        }
        float radial=dot(uv,uv);
        float rag=.26f*roll.w+.69f*large.z+.43f*mid.z+.31f*grit.x+.18f*fine.w;
        float coverage=saturate((.69f+rag-radial)*1.61f);
        if(coverage<.001f)continue;
        float taper=smoothstep(-.8f,.17f,q.z/r0)*(1.f-smoothstep(.57f,1.f,s));
        float soot=coverage*taper*(1.f-.48f*s)*(.97f+.58f*large.w+.48f*mid.w+.23f*grit.w);
        if(id==43)soot*=1.f-vented*(.973f-.918f*smoothstep(.53f,2.69f,q.z/r0));
        if(id==14)soot*=.64f+.36f*smoothstep(2.84f,5.94f,age);
        if(magazines)soot*=(id==342?.90f:1.43f)+.67f*s;
        if(picket)soot*=1.92f+1.64f*s;
        if(bay)soot*=1.f-.58f*smoothstep(.54f,1.82f,age)+1.55f*smoothstep(8.f,16.f,age);
        float alpha=1.f-exp(-max(0.f,soot)*2.21f*e.rgbGain.w*ds/r*smoothstep(0.f,7.f,z));
        float level=saturate(.51f+.38f*(right.z*uv.x+top.z*uv.y)+.21f*grit.x+.16f*s-.29f*coverage);
        float3 pigment=mix(float3(.004f,.005f,.007f),float3(.151f,.165f,.194f),level*level);
        if(spent)pigment=mix(float3(.073f,.062f,.054f),float3(.45f,.439f,.401f),level);
        float burn=elapsed/(picket||vent?.39f:inner?.41f:bay?.56f:fan?.68f:1.13f);
        float heat=smoothstep(.07f,1.22f,1.02f-.92f*burn+.71f*rag+.29f*mid.y+.24f*fine.z+.23f*grit.w-.84f*radial);
        if(id==43){
            // Short relight as fuel catches on the broken hoist.
            float lick=.906f*exp(-square10((age-1.927f)*6.13f));
            heat*=exp(-elapsed*5.48f)*(.126f+lick)*(1.f-.98f*vented*vented);
        }
        if(magazines){
            // Short hot lobes from exposed fuel. Oxygen runs out rapidly in
            // this space. Successive gusts merge in a single cooler wake.
            float lick=id==342?.83f:.51f;
            float pressure=exp(-elapsed*(id==342?2.54f:4.83f));
            float supply=.78f+.16f*sin(8.81f*born+seed)+.12f*mid.x+.25f*roll.z;
            float mixIn=smoothstep(.082f,.74f,rag+.51f-.31f*radial+.34f*fine.y);
            heat*=min(1.09f,pressure*lick*(.46f+.93f*mixIn)*supply+.078f);
            heat*=1.f-.61f*smoothstep(.75f,5.74f,age);
        }
        if(id==14){
            float after=1.f-smoothstep(1.44f,1.84f,age);
            float release=smoothstep(2.84f,5.94f,age);
            heat*=mix(exp(-2.48f*elapsed)*(.064f+.811f*after),1.f,release);
        }
        if(spent)heat=0.f;
        if(picket||vent)heat*=exp(-age*(picket?.282f:.253f));
        if(bay)heat*=(.78f+.13f*smoothstep(.71f,2.1f,age))*(1.f-.34f*smoothstep(.64f,1.38f,age));
        float3 flame=mix(float3(1.27f,.062f,.007f),float3(1.f,.394f,.054f),heat*heat);
        if(id==43||id==14||id==340||id==341){
            float ignition=smoothstep(.094f,.64f,heat);
            flame=mix(float3(.79f,.314f,.117f),float3(1.f,.426f,.091f),heat*heat)*(.28f+.72f*ignition);
        }
        flame=mix(flame,float3(1.f,.743f,.41f),smoothstep(.83f,1.f,heat));
        float light=(inner?1.25f:bay?2.86f:3.76f)*heat*heat*flicker;
        color+=tr*alpha*(pigment+flame*light);
        tr*=1.f-alpha;
        if(tr<.006f)break;
    }
    return bg*tr+color;
}
// Short directed blowback before the slower fire fills the opening.
// Project the finite streaks into each ray, preserving hull occlusion.
inline float3 wound10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,float3 bg){
    bool gun=int(e.info.x+.25f)==43;
    float age=e.b.w;
    if(age<0.f||age>=(gun?.14f:.40f))return bg;
    float r=gun?9.8f:e.a.w;
    float3 pos=e.a.xyz,n=gun?norm10(float3(.51f,-.72f,.42f)):e.b.xyz;
    float3 o=pos-eye;
    float depth=dot(o,ray);
    float3 side=o-depth*ray;
    if(depth<0.f||depth>limit+4.8f*r||dot(side,side)>36.f*r*r)return bg;
    float3 tangent=norm10(cross(n,float3(0,0,1))),up=cross(n,tangent);
    float phase=age*(gun?40.f:21.5f);
    float amount=exp(-phase)*e.rgbGain.w*(1.f-smoothstep(3.f,5.f,phase));
    if(gun)amount*=.168f;
    uint seed=uint(e.info.x)*9827u;
    if(phase<5.f){
        float along,z;
        float3 front=pos+n*r*((gun?2.14f:1.26f)+.30f*phase);
        float dx=distanceLine10(eye,ray,pos,front,along,z)/r;
        float3 q=(eye+z*ray-pos)/r;
        float grit=noise10(q*2.7f+float3(e.info.x,17.f,-phase));
        float hot=exp(-square10(dx)*(1.f+2.38f*grit))*(1.f-.7f*along);
        float spill=exp(-square10(dx)*.24f);
        float occlude=1.f-smoothstep(limit-.3f*r,limit+1.67f*r,z);
        float3 flash=mix(float3(1.f,.26f,.027f),float3(1.f,.741f,.417f),saturate(1.97f*hot));
        bg+=flash*(10.f*hot+.46f*spill)*amount*occlude;
        float dist=length(o-ray*limit)/r;
        bg+=float3(2.11f,.54f,.122f)*square10(saturate(1.f-dist/3.67f))*amount;
    }
    float d=length(o);
    float life=1.f-smoothstep(gun?.085f:.146f,gun?.14f:.40f,age);
    for(uint i=0;i<17u;i++){
        uint key=seed+i*1877u;
        float speed=rnd10(key+8817u),sideways=rnd10(key+5321u);
        float phi=rnd10(key+71u)*6.283185f;
        float dt=age+(gun?.042f:.006f)-.018f*rnd10(key+229u);
        if(dt<0.f)continue;
        float3 radial=tangent*cos(phi)+up*sin(phi);
        float3 axis=norm10(n*(1.36f-sideways)+radial*(.51f+.77f*sideways));
        float3 vel=axis*r*(7.f+speed*14.f);
        float3 head=pos+radial*r*(.1f+.49f*sideways)+vel*(dt/(1.f+1.66f*dt))-float3(0,0,5.f)*dt*dt;
        float along,z;
        float sep=distanceLine10(eye,ray,head-vel*(.029f-.013f*speed),head,along,z);
        float width=max(r*(.016f+.027f*sideways),.62f*d/u.camera.r_focal.w);
        if(sep>width*3.f||z>limit+.11f*r||z<0.f)continue;
        float glow=exp(-square10(sep/width))*life*exp(-dt*5.f)*e.rgbGain.w;
        bg+=float3(1.f,.386f,.083f)*glow*(.8f+4.1f*along);
    }
    return bg;
}
// S2 opens along its raised ring. Project into the same tilted race as
// the condensation front, then trace the split flow in metres.
inline float3 raceCloud10(constant Uniform10 &u,float3 eye,float3 ray,float limit,
                          float3 origin,float age,float gain,float3 bg,uint2 xy,texture3d<float> blast){
    float t=age-.096f;
    if(t<=0.f||gain<=.0001f)return bg;
    float3 z=norm10(float3(.099f,.064f,.993f));
    float3 y=norm10(cross(z,float3(1.f,0.f,0.f)));
    float3 x=cross(y,z);
    float3 p=bwTail10::project(eye-origin,x,y,z),w=bwTail10::project(ray,x,y,z);
    float spread=1.f-exp(-4.2f*t);
    float rise=1.f-exp(-2.41f*t);
    float extent=23.f+44.f*spread;
    float height=17.f+182.f*rise;
    float2 hit;
    if(!bwTail10::slab(p,w,float3(-extent-46.f*spread,-extent-13.f*spread,-21.f),float3(extent,extent,height),limit,hit))return bg;
    float phase=saturate(t/2.48f);
    float first=1.f-smoothstep(.154f,.342f,t);
    float jet=1.f-smoothstep(.314f,.912f,t);
    float coal=smoothstep(.34f,.876f,t);
    float sail=46.f*smoothstep(.21f,1.12f,t);
    float drift=24.f*smoothstep(.211f,1.44f,t);
    float stretch=31.4f+21.4f*smoothstep(.121f,.448f,t);
    float tail=smoothstep(.512f,.694f,t)*(1.f-smoothstep(.81f,1.36f,t));
    float scatter=rnd10(xy.x+xy.y*u.dim.x+317u);
    float jitter=fract((u.randoms.z+.172f+.656f*scatter)/float(u.plan.y));
    uint steps=clamp(uint((hit.y-hit.x)*.477f+1.f),5u,u.plan.y>2?62u:45u);
    float ds=(hit.y-hit.x)/float(steps);
    float3 q=p+w*(hit.x+jitter*ds);
    float tr=1.f;
    float3 color=0.f;
    for(uint i=0u;i<steps;i++,q+=w*ds){
        float open=smoothstep(1.7f,75.f,q.z);
        float flare=.716f+.19f*open+.134f*coal;
        float3 v=float3(q.x+sail*open,q.y+drift*open,q.z-4.f);
        float rho=dot(v,v)-v.z*v.z;
        if(rho>square10(70.f*flare))continue;
        float3 slip=v*float3(.064f,.078f,.033f)+float3(3.13f,4.76f,13.43f-4.91f*t);
        float4 roll=bwBillow10::micro(blast,slip);
        float4 tooth=bwBillow10::micro(blast,slip.zxy*2.39f+.82f*roll.xyz);
        // Curl the rim into the shear layer. The entrained gas carries
        // folds of unburnt material up through the bright central jet.
        float3 folded=v+(roll.xyz+.52f*tooth.xyz)*float3(5.1f,5.6f,12.7f)*spread;
        float3 site=float3(folded.x/(42.f*flare),folded.y/(43.f*flare),folded.z/stretch);
        float4 gas=bwBillow10::material(blast,site,phase,1u,43u);
        if(gas.x<.0004f)continue;
        float4 veil=bwBillow10::micro(blast,slip.yzx*6.79f+1.23f*tooth.xyz);
        float fuel=.546f+.363f*gas.y+.703f*roll.y+.471f*tooth.z+.406f*veil.w-1.26f*(gas.w-.50f);
        float burn=smoothstep(.569f,1.054f,fuel+first*.23f);
        float flash=first*burn*(1.f-.63f*open);
        float hot=jet*burn+tail*.448f*smoothstep(.868f,1.37f,fuel);
        float fleck=smoothstep(.38f,.97f,fuel+.14f*gas.y);
        float fade=smoothstep(-21.f,-6.f,q.z)*(1.f-smoothstep(height-19.f,height,q.z));
        fade*=1.f-smoothstep(square10(57.f*flare),square10(70.f*flare),rho);
        float density=gas.x*(.151f-.087f*coal+.041f*hot)*(.784f+.505f*fleck)*gain*fade;
        float alpha=1.f-exp(-density*ds);
        float light=gas.z*(.6f+.41f*gas.w);
        float3 soot=mix(float3(.0099f,.0098f,.0104f),float3(.128f,.135f,.154f),light*light);
        // Dim soot below ignition. Keep a warm scattering term from the
        // gas behind it rather than tinting cold smoke saturated red.
        float excitation=smoothstep(.115f,.807f,hot);
        float3 amber=mix(float3(.79f,.286f,.099f),float3(1.05f,.355f,.105f),hot*hot);
        float3 flame=mix(amber,float3(1.f,.71f,.49f),flash*hot);
        float energy=(1.67f+3.26f*gas.y+4.35f*first)*hot*hot*(.231f+.769f*excitation)+1.02f*flash*flash;
        color+=tr*alpha*(soot+flame*energy);
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}
// Crown A. Coordinates below are metres about the hoist. The recorded
// side hit and the vent on the roof are separate mouths of one event.
inline float3 crownExit10(constant Uniform10 &u,float3 p,float3 w,float limit,float age,float gain,
                          float3 bg,float jitter,texture3d<float> blast){
    if(age<=0.f||age>=.906f)return bg;
    float3 lip=float3(-29.709f,57.638f,2.847f);
    float3 a=norm10(float3(-.937f,.355f,.038f));
    float3 b=norm10(cross(float3(0.f,0.f,1.f),a)),c=cross(a,b);
    float3 o=bwTail10::project(p-lip,a,b,c),d=bwTail10::project(w,a,b,c);
    float flare=smoothstep(.101f,.308f,age);
    float run=1.f-exp(-6.48f*age);
    float lengthX=10.f+108.f*run;
    float2 hit;
    if(!bwTail10::slab(o,d,float3(-9.f,-26.f,-16.f),float3(lengthX,26.f,29.f),limit,hit))return bg;
    float brief=exp(-19.f*age);
    float phase=.013f+age*.388f;
    float heat=smoothstep(.0f,.025f,age)*(1.f-smoothstep(.334f,.871f,age));
    float haze=smoothstep(.311f,.713f,age);
    float power=(2.12f+3.49f*flare+2.48f*brief)*heat;
    float density=gain*(1.f-smoothstep(.607f,.903f,age));
    uint steps=clamp(uint((hit.y-hit.x)*.89f+1.f),5u,u.plan.y>2?47u:34u);
    float ds=(hit.y-hit.x)/float(steps);
    float3 q=o+d*(hit.x+jitter*ds);
    float tr=1.f;
    float3 color=0.f;
    for(uint i=0u;i<steps;i++,q+=d*ds){
        float tail=smoothstep(0.f,91.f,q.x);
        float3 v=q-float3(0.f,3.8f*tail,haze*tail*7.f);
        // A fork in the lateral shell, splitting the turbulent core
        // into one hot ribbon and a thinner streak above it.
        float split=(1.61f+6.6f*tail)*flare*(1.f-.34f*haze);
        float bow=v.z+.069f*v.y;
        v.z-=split*(2.f*smoothstep(-1.85f,1.85f,bow)-1.f);
        float3 uv=float3(v.x/(10.2f+34.1f*flare),v.y/(11.f+4.f*tail+4.4f*haze),v.z/(6.7f+2.48f*tail+4.7f*haze));
        float4 gas=bwBillow10::material(blast,uv,phase,0u,353u);
        if(gas.x<.0005f)continue;
        float4 strip=bwBillow10::micro(blast,float3(v.x*.063f-age*5.61f,v.y*.17f,v.z*.26f));
        float fuel=smoothstep(.22f,.833f,.46f+gas.y*.881f+.26f*strip.z-.26f*tail-.068f*haze);
        float mask=smoothstep(-9.f,1.f,v.x)*(1.f-smoothstep(.68f*lengthX,lengthX,v.x));
        mask*=1.f-.78f*smoothstep(.42f,1.f,haze)*(1.f-smoothstep(.16f,.56f,tail));
        mask*=1.f-smoothstep(14.f,23.f,abs(v.y));
        // The air above the fork is carried with the plume, but it no
        // longer glows like hot gas. Break up the cool outer folds.
        float lit=smoothstep(.031f,.571f,fuel);
        float edge=saturate(.31f+.64f*strip.w+.53f*strip.x+.41f*strip.y+.18f*gas.z);
        mask*=lit+(1.f-lit)*(.077f+.49f*edge*edge);
        float alpha=1.f-exp(-.29f*gas.x*density*mask*ds);
        float3 flame=mix(float3(1.11f,.087f,.022f),float3(1.f,.521f,.204f),fuel*fuel*heat);
        float3 soot=float3(.031f,.033f,.037f)*(.43f+gas.z);
        float3 scatter=float3(.053f,.026f,.014f)*edge*(1.f-lit);
        color+=tr*alpha*(soot+power*(flame*(.091f*lit+.91f*fuel*fuel)+scatter));
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}
inline float3 crownCloud10(constant Uniform10 &u,float3 p,float3 w,float limit,float age,float gain,
                           float3 bg,float jitter,texture3d<float> blast){
    float t=age-.073f;
    if(t<=0.f)return bg;
    float grow=1.f-exp(-4.64f*t);
    float height=33.f+216.f*(1.f-exp(-2.39f*t));
    // Fit to the rising incandescent centre in the original Crown A
    // volume. Its source clock is 2.622 frames after contact.
    float d=max(0.f,age*24.f-2.62233f);
    float hotZ=43.5032f+1.53382f*d+13.8918f*(1.f-exp(-.19f*d))+25.2868f*(1.f-exp(-.12f*d));
    float warm=smoothstep(.018f,.100f,t)*(1.f-smoothstep(.616f,1.287f,t));
    float along=6.417f+.961f*d;
    float across=16.1f+.093f*d;
    float width=29.f+82.f*grow;
    float2 hit;
    if(!bwTail10::slab(p,w,float3(-width-53.f*grow,-width,-8.f),float3(width,width+24.f,height),limit,hit))return bg;
    float phase=saturate(.049f*(1.f-exp(-11.f*t))+.337f*t);
    float first=1.f-smoothstep(.144f,.426f,t);
    float jet=1.f-smoothstep(.384f,1.257f,t);
    float tail=smoothstep(.5f,.88f,t)*(1.f-smoothstep(1.085f,1.51f,t));
    float spent=smoothstep(.394f,1.23f,t);
    float rise=34.f+21.5f*smoothstep(.11f,.52f,t);
    float reach=smoothstep(.02f,.36f,t);
    float coal=smoothstep(.693f,1.076f,t)*(1.f-smoothstep(1.462f,1.839f,t));
    float low=1.f-smoothstep(.83f,1.292f,t);
    float radius=13.13f+11.64f*reach;
    float entrain=smoothstep(.123f,.531f,t);
    float drift=smoothstep(.59f,1.66f,t);
    float opacity=gain*(1.f-.57f*smoothstep(1.341f,2.041f,t))*(1.f-smoothstep(1.925f,2.52f,t));
    uint steps=clamp(uint((hit.y-hit.x)*.367f+1.f),5u,u.plan.y>2?68u:48u);
    float ds=(hit.y-hit.x)/float(steps);
    float3 q=p+w*(hit.x+jitter*ds);
    float tr=1.f;
    float3 color=0.f;
    for(uint i=0u;i<steps;i++,q+=w*ds){
        float open=smoothstep(15.f,119.f,q.z);
        float flare=.69f+.199f*open+.44f*spent;
        float off=.32f+.68f*smoothstep(12.f,hotZ,q.z);
        float3 v=q+float3(along*off,-across*off,-17.f);
        float rho=v.x*v.x+v.y*v.y;
        if(rho>square10(80.f*flare))continue;
        float3 slip=v*float3(.058f,.047f,.0235f)+float3(7.31f,8.07f,14.61f-3.98f*t);
        float4 roll=bwBillow10::micro(blast,slip);
        float4 tooth=bwBillow10::micro(blast,slip.zxy*2.39f+.82f*roll.xyz);
        float3 folded=v+(roll.xyz+.52f*tooth.xyz)*float3(14.7f,12.76f,16.9f)*(.26f+.74f*grow);
        float3 site=float3(folded.x/(51.f*flare),folded.y/(46.f*flare),folded.z/rise);
        float4 gas=bwBillow10::material(blast,site,phase,1u,143u);
        // Keep feeding the rising channel while the side streams curl
        // back over it. The high tips fragment along cold entrained air.
        float tip=(q.z-hotZ+18.26f*roll.y+12.7f*tooth.z)/(22.f+35.5f*reach);
        float4 veil=bwBillow10::micro(blast,slip.yzx*6.79f+1.23f*tooth.xyz);
        float peel=veil.x-.84f*tooth.z+.58f*roll.x;
        float3 plume=float3(folded.x/radius,folded.y/(radius*.754f),tip);
        plume+=float3(tooth.y,-veil.w,peel)*.224f;
        float column=warm*(1.f-smoothstep(.094f,1.59f,dot(plume,plume)+.327f*peel));
        // Opaque ropes of fuel roll over and intermittently part around
        // the updraft. As the jet decays only these dark folds remain.
        float3 curl=folded*float3(.017f,.016f,.011f);
        curl.z-=.36f+.48f*entrain+.46f*drift;
        float fume=smoothstep(.15f,.87f,.18f+.91f*roll.z+.78f*tooth.x+.39f*veil.w);
        float fringe=smoothstep(.07f,.39f,dot(curl,curl));
        float rollup=entrain*(1.f-smoothstep(.20f,1.41f,dot(curl,curl)))*fume*(.26f+.74f*fringe);
        // Shelter a short-lived flame under the airborne plates. Its
        // upper end is swept away before the fuel at the socket dies.
        float3 swept=q+(folded-v)+float3(4.f*low-5.f,4.7f,-31.f-24.f*low);
        swept+=float3(3.43f*veil.z,4.47f*tooth.w,7.44f*peel);
        swept=swept*float3(.058f,.067f,.028f);
        float wick=coal*(1.f-smoothstep(.11f,1.36f,dot(swept,swept)));
        if(gas.x+column+rollup+wick<.0004f)continue;
        float fuel=.626f+.36f*gas.y+.65f*roll.y+.51f*tooth.z+.38f*veil.w-1.11f*(gas.w-.5f);
        float burn=smoothstep(.519f,1.09f,fuel+first*.167f);
        float hot=jet*burn+tail*.421f*smoothstep(.795f,1.36f,fuel);
        float torch=smoothstep(.028f,.82f,column*(1.f+.612f*veil.x+.684f*tooth.w));
        float fire=smoothstep(.054f,.92f,wick*(.976f+.64f*roll.y+.47f*veil.w));
        hot=max(hot*smoothstep(.003f,.139f,gas.x),torch);
        hot=max(hot,.716f*fire);
        float cool=1.f-.81f*rollup;
        hot*=cool;
        float flash=first*max(torch,hot*(1.f-.56f*open))*cool;
        float fade=smoothstep(-8.f,9.f,q.z)*(1.f-smoothstep(height-26.f,height,q.z+11.8f*roll.w));
        fade*=1.f-smoothstep(square10(67.f*flare),square10(80.f*flare),rho);
        float density=(gas.x*(.119f-.032f*spent+.041f*hot)*(.88f+.56f*burn)+.131f*column+.161f*wick+(.038f+.066f*spent)*rollup)*opacity*fade;
        float alpha=1.f-exp(-density*ds);
        float light=gas.z*(.6f+.41f*gas.w)*(1.f-.58f*rollup);
        float3 soot=mix(float3(.0099f,.0109f,.0123f),float3(.138f,.146f,.158f),light*light);
        float excitation=smoothstep(.104f,.762f,hot);
        float3 ember=mix(float3(.83f,.263f,.116f),float3(1.06f,.317f,.109f),hot*hot);
        float3 flame=mix(ember,float3(1.f,.587f,.319f),flash*hot);
        float energy=(1.014f+1.46f*gas.y+2.09f*first)*hot*hot*(.253f+.747f*excitation)+.532f*flash*flash+(.87f*torch*torch+.39f*fire*fire)*cool*cool;
        color+=tr*alpha*(soot+flame*energy);
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}
inline float3 crown10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,
                      float3 bg,uint2 xy,texture3d<float> blast){
    // Gain ramps over the exposure straddling contact. Account for the
    // unlit fraction before the first crossing of the filmed prop.
    float age=e.b.w;
    float gain=e.rgbGain.w;
    if(age<.035514f)age-=.006153f*(1.f-gain);
    if(age<=0.f)return bg;
    // First-order AV attitude over the shot. Recover the socket from
    // the host's blend between exact entry point and turret pivot.
    float3 x=norm10(float3(-.99873f,.045745f-.000145f*age,-.021319f));
    float3 y=norm10(cross(float3(-.021777f-.00006f*age,-.009516f-.001427f*age,.99971f),x));
    float3 z=cross(x,y);
    float3 offset=-29.709f*x+57.638f*y+2.847f*z;
    float3 socket=e.a.xyz-offset*(1.f-smoothstep(.047f,.217f,e.b.w/e.info.w));
    float3 p=bwTail10::project(eye-socket,x,y,z),w=bwTail10::project(ray,x,y,z);
    float scatter=rnd10(xy.x+xy.y*u.dim.x+317u);
    float jitter=fract((u.randoms.z+.172f+.656f*scatter)/float(u.plan.y));
    bool sideFirst=dot(ray,offset)>=0.f;
    if(sideFirst)bg=crownExit10(u,p,w,limit,age,gain,bg,jitter,blast);
    bg=crownCloud10(u,p,w,limit,age,gain,bg,jitter,blast);
    if(!sideFirst)bg=crownExit10(u,p,w,limit,age,gain,bg,jitter,blast);
    return bg;
}
// Fuel from the lower torn feed flashes once, behind a roll of soot. The
// cloud keeps the world velocity at release, even as the hull turns away.
inline float3 keelAsh10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,
                        float3 bg,uint2 xy,texture3d<float> blast){
    float age=e.b.w;
    float3 z=e.b.xyz,x=norm10(cross(float3(0.f,1.f,0.f),z)),y=cross(z,x);
    float3 p=bwTail10::project((eye-e.a.xyz)/e.a.w,x,y,z),w=bwTail10::project(ray,x,y,z);
    p.x*=.91f;w.x*=.91f;
    float2 hit;
    if(!bwTail10::slab(p,w,billowMin(1u),billowMax(1u),limit/e.a.w,hit))return bg;
    float px=u.camera.r_focal.w/max(1.f,.5f*(hit.x+hit.y));
    float detail=smoothstep(18.f,169.f,px);
    uint maxSteps=uint(15.f+37.f*detail);
    uint steps=clamp(uint((hit.y-hit.x)*(6.14f+11.63f*detail)+1.f),5u,maxSteps);
    float ds=(hit.y-hit.x)/float(steps);
    float shade=rnd10(xy.x+xy.y*u.dim.x+398741u*uint(e.info.x));
    float jitter=fract((u.randoms.z+.131f+.738f*shade)/float(u.plan.y));
    float tr=1.f;
    float3 color=0.f;
    float3 q=p+w*(hit.x+jitter*ds);
    float live=1.f-smoothstep(.438f,1.554f,age);
    for(uint i=0u;i<steps;i++,q+=w*ds){
        float4 fluid=billowSample(blast,q,e.info.w,1u,377u);
        if(fluid.x<.0004f)continue;
        float density=fluid.x*e.rgbGain.w;
        float alpha=1.f-exp(-density*ds*5.48f);
        float heat=0.f;
        if(live>.0001f&&fluid.y>.002f){
            // A strip of still-burning fuel curls under the darker roll.
            float3 drift=float3(1.47f*q.x+2.18f*age,3.8f*q.y,6.2f*q.z-3.75f*age);
            float4 fault=bwBillow10::micro(blast,drift);
            float belt=q.z+.16f*fault.z-.11f*q.x;
            float breakup=saturate(.58f+.81f*fault.y+.69f*fault.w+.69f*(fluid.w-.5f));
            heat=saturate(fluid.y*1.38f)*live*(1.f-smoothstep(.04f,.51f,belt))*(.33f+.83f*breakup);
        }
        float gloss=fluid.z*(.85f+.25f*fluid.w);
        float3 soot=mix(float3(.0202f,.0235f,.027f),float3(.152f,.171f,.184f),gloss*gloss);
        float3 flame=mix(float3(1.f,.030f,.007f),float3(1.f,.197f,.036f),heat*heat);
        color+=tr*alpha*(soot+flame*(2.62f*heat*heat));
        tr*=1.f-alpha;
        if(tr<.004f)break;
    }
    return bg*tr+color;
}
// Short hot stream anchored at an opening on one moving hull. A second,
// slower segment carries soot from the older gas parcels into the wind.
inline float3 keel10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,
                     float3 bg,uint2 xy,texture3d<float> blast){
    if(e.info.x==377.f)return keelAsh10(u,eye,ray,limit,e,bg,xy,blast);
    bool aft=e.info.x==370.f;
    float age=e.b.w;
    float3 lip=e.a.xyz,tip=e.rgbGain.xyz,tail=e.b.xyz;
    float r=e.a.w,stretch=min(age,aft?2.48f:2.17f);
    float wash=saturate((e.info.w-r-stretch*(aft?13.72f:13.21f))/4.8f);
    float3 old=tail-tip;
    float sootGain=smoothstep(.19f,.89f,age)*smoothstep(-52.f,0.f,lip.z);
    float gain=e.rgbGain.w;
    if(max(gain,sootGain)<.0002f)return bg;
    // Cull the whole wake before testing its two bent volumes.
    float3 rel=eye-lip;
    float along=-dot(rel,ray);
    float extent=length(tail)+length(tip)+2.f*e.info.w;
    if(along+extent<0.f||along-extent>limit)return bg;
    float3 offset=rel+ray*along;
    if(dot(offset,offset)>extent*extent)return bg;
    float seed=aft?3.57f:.86f;
    float young=1.f-smoothstep(.49f,1.58f,age);
    float3 phase=aft?float3(5.03f,8.48f,11.31f):float3(19.01f,7.36f,26.4f);
    float shade=rnd10(xy.x+xy.y*u.dim.x+398741u*uint(e.info.x));
    float jitter=fract((u.randoms.z+.131f+.738f*shade)/float(u.plan.y));
    // Overlapping lobes exchange depth continuously in the lateral view.
    float3 ember=0.f;
    float clear=1.f;
    for(uint pass=0u;pass<2u;pass++){
        bool plume=pass==1u;
        if(plume&&stretch<=.551f)continue;
        float3 spine=plume?old:tip;
        float span=length(spine);
        if(span<=.013f)continue;
        float3 axis=spine/span;
        float3 side=norm10(cross(float3(0.f,0.f,1.f),axis));
        float3 sky=cross(axis,side);
        float3 origin=plume?lip+tip:lip;
        float3 p=bwTail10::project(eye-origin,side,sky,axis),w=bwTail10::project(ray,side,sky,axis);
        float r0=plume?(2.42f+.86f*young)*r:r;
        float width=plume?e.info.w:r*2.67f;
        float3 bend=plume?.273f*(tip-old*(.55f/(stretch-.55f))):float3(0.f,0.f,-.87f);
        float a=dot(bend,side),b=dot(bend,sky);
        float pad=1.77f*width;
        float3 low=float3(min(a,0.f)-pad,min(b,0.f)-pad,-.94f*r0);
        float3 high=float3(max(a,0.f)+pad,max(b,0.f)+pad,span+(plume?.64f:1.04f)*width);
        float2 hit;
        if(!bwTail10::slab(p,w,low,high,limit,hit))continue;
        float px=r*u.camera.r_focal.w/max(1.f,.5f*(hit.x+hit.y));
        if(px<.13f)continue;
        float detail=smoothstep(1.4f,29.f,px);
        float fidelity=1.f+detail*.874f;
        uint maxSteps=uint((plume?19.f:21.f)+(plume?32.f:44.f)*detail);
        uint steps=clamp(uint((hit.y-hit.x)*fidelity*(plume?2.16f:4.71f)/r+1.f),5u,maxSteps);
        float ds=(hit.y-hit.x)/float(steps);
        float distance=hit.x+jitter*ds,tr=1.f;
        float3 q=p+w*distance,color=0.f;
        for(uint i=0u;i<steps;i++,distance+=ds,q+=w*ds){
            float alt=eye.z+ray.z*distance;
            if(alt<0.f)continue;
            float s=saturate(q.z/span);
            float curve=4.f*s*(1.f-s);
            float x=q.x-a*curve,y=q.y-b*curve;
            float radius=plume?mix(r0,width,s*(1.551f-.551f*s)):r*(1.157f+1.18f*s);
            if(x*x+y*y>square10(1.768f*radius))continue;
            float elapsed=plume?.55f+(stretch-.55f)*s*(1.442f-.442f*s):q.z/max(17.f,span/.55f);
            float born=age-elapsed;
            float3 parcel=float3(1.71f*x/radius,1.71f*y/radius,-5.56f*born)+phase;
            float4 roll=bwBillow10::micro(blast,parcel);
            float4 tooth=bwBillow10::micro(blast,parcel.zxy*2.66f+.844f*roll.xyz);
            float4 veil=bwBillow10::micro(blast,parcel.yzx*6.37f+1.23f*tooth.xyz);
            float4 fleck=bwBillow10::micro(blast,parcel*13.49f+.818f*veil.xyz);
            float3 warp=.527f*roll.xyz+.324f*tooth.xyz+.178f*veil.xyz+.093f*fleck.xyz;
            float twist=seed+7.13f*born;
            float twistWeight=plume?.525f:.261f;
            warp.x+=s*twistWeight*(sin(twist)+.75f*cos(1.68f*twist));
            warp.y+=s*twistWeight*cos(.72f*twist+.45f*tooth.z);
            float u0=x/radius+warp.x,v0=y/radius+warp.y;
            float radial=u0*u0+v0*v0;
            float edge=.48f*roll.w+.31f*tooth.z+.224f*veil.x+.17f*fleck.w;
            float rag=.21f*roll.x+.42f*tooth.w+.36f*veil.y+.22f*fleck.x;
            float pressure=smoothstep(-.91f,.04f,q.z/r0);
            float coverage=saturate((.721f+edge-radial)*1.61f);
            float fuel=0.f,coal=0.f,gloss=0.f;
            if(plume){
                float out=1.f-smoothstep(.573f,1.f,q.z/span+.103f*warp.z);
                float carry=smoothstep(.535f,.88f,stretch);
                coal=coverage*pressure*out*carry*sootGain*(1.55f-.69f*s);
                coal*=max(0.f,1.19f+.91f*rag+.47f*roll.z);
                if(wash>.001f){
                    // Two displaced lobes peel off the crossing jet. The
                    // outside of each roll remains darker than its centre.
                    float3 course=norm10(float3(-.88f,-.2f,.43f));
                    float3 lateral=norm10(cross(course,axis));
                    float3 lift=cross(lateral,course);
                    float3 d=side*x+sky*y+axis*(q.z-e.info.y*span);
                    float normal=dot(d,lateral)+4.13f*rag;
                    float delta=dot(d,lift)+3.46f*warp.z;
                    float wake=square10(normal/24.43f)+square10(delta/20.72f);
                    float aperture=1.f-smoothstep(.27f,1.43f,wake);
                    float edgeShell=1.f-smoothstep(.0f,1.1f,abs(wake-1.42f));
                    coal*=1.f+wash*(.22f*edgeShell-.986f*aperture);
                }
                gloss=saturate(.54f+.34f*v0+.21f*tooth.y-.281f*coverage+.21f*s);
            }else{
                float along=(q.z+.39f*r*warp.z)/max(r,span);
                float out=1.f-smoothstep(.821f,1.26f+.71f*r/max(r,span),along);
                float growth=smoothstep(.02f,.521f,age);
                float lift=smoothstep(.09f,.95f,s);
                float melt=smoothstep(.01f,.53f,.427f+.65f*edge-.75f*radial+.35f*rag);
                // Short tongues ride individual packets of hot gas. The advected
                // phase gives the rim and the core different lifetimes.
                float pulse=.68f+.22f*sin(8.412f*born+seed)+.12f*cos(13.71f*born-3.1f*seed);
                float ripple=sin(21.33f*born+seed+warp.z*1.41f+1.23f*roll.x);
                float breakup=.61f*tooth.w+.47f*veil.y+.62f*roll.y+.43f*ripple+.32f*fleck.z;
                float live=smoothstep(-.354f,.395f,breakup);
                // Denser knots briefly interrupt the stream. Stagger the
                // advancing pressure pulses across the two sides of the vent.
                float wave=23.79f*born+seed+warp.z*1.42f+.66f*tooth.x;
                float limb=sin(wave+1.43f*u0-.88f*v0)+.41f*sin(1.71f*wave+2.42f*v0);
                float nozzle=smoothstep(-.41f,.59f,limb);
                float response=(.25f+.83f*live)*(.491f+.69f*nozzle);
                response*=(1.f-.47f*young)*(1.f-.211f*smoothstep(1.87f,2.77f,age));
                float flame=melt*pressure*out*gain*(.638f+.53f*pulse);
                float torch=(1.f-smoothstep(.72f,1.32f,along+.19f*rag+.14f*warp.z))*(.791f+.26f*edge);
                float fire=flame*torch*response;
                float smoke=coverage*pressure*out*max(.001f,gain)*(.57f+.67f*lift);
                coal=((.742f+.77f*young+.43f*(1.f-nozzle))*smoke+1.56f*fire)*growth;
                fuel=saturate((.841f+.41f*pulse+.26f*rag)*fire);
                gloss=saturate(.49f+.38f*v0+.28f*tooth.x-.23f*coverage);
            }
            if(coal<.0004f)continue;
            float absorb=(plume?2.26f:2.86f)*coal*smoothstep(.0f,2.4f,alt);
            float alpha=1.f-exp(-absorb*ds/radius);
            float3 smoke=mix(float3(.0038f,.0047f,.0057f),float3(.136f,.146f,.158f),gloss*gloss);
            float3 flame=mix(float3(1.18f,.076f,.019f),float3(1.f,.427f,.123f),fuel*fuel);
            flame=mix(flame,float3(1.f,.722f,.419f),smoothstep(.852f,1.f,fuel));
            color+=tr*alpha*(smoke+flame*(6.11f*fuel*fuel));
            tr*=1.f-alpha;
            if(tr<.004f)break;
        }
        if(plume){
            float mixed=smoothstep(-width,width,dot(tail,ray));
            float3 over=color+tr*ember;
            float3 under=ember+clear*color;
            ember=mix(over,under,mixed);
            clear*=tr;
        }else{
            ember=color;
            clear=tr;
        }
    }
    return bg*clear+ember;
}
inline float3 expulsion10(constant Uniform10 &u,float3 eye,float3 ray,float limit,Event10 e,float3 bg,uint2 xy,texture3d<float> blast){
    uint kind=uint(e.info.z+.25f);
    if(kind==16u)return bg;
    // The fold passes along the trusses, breaking fuel lines as it goes.
    if(kind==14u||kind==15u){
        float age=e.b.w;
        if(age<0.f)return bg;
        float offset=rnd10(uint(e.info.x*1737.f));
        float angle=offset*6.283185f;
        float3 across=float3(cos(angle),sin(angle),0.f);
        float heat=min(.88f,sqrt(e.rgbGain.w*.0021f))*smoothstep(.0f,.039f,age);
        if(heat<.013f)return bg;
        if(kind==15u){
            float h=e.a.w;
            float3 axis=e.b.xyz;
            e.a.w=h*(.34f+.13f*offset);
            e.b.xyz=h*(axis*(1.59f+.37f*offset)+float3(.06f,.48f+.26f*offset,0.f));
            e.rgbGain.xyz=h*(across*.163f+float3(-.14f,.155f,0.f));
            e.rgbGain.w=heat*1.21f;
            e.info.w=h*(.68f+.17f*offset);
            e.info.y=.86f;
            e.info.z=12.f;
            return column10(u,eye,ray,limit,e,bg,xy,blast);
        }
        float life=1.38f+.24f*offset;
        if(age>life)return bg;
        e.a.w*=.682f+.313f*offset;
        e.b.xyz=across;
        e.info.z=5.f;
        e.info.w=life;
        e.rgbGain.w=heat*1.22f*(1.f-smoothstep(.71f*life,life,age));
        kind=5u;
    }
    if(kind==12u)return column10(u,eye,ray,limit,e,bg,xy,blast);
    if(kind==11u&&(e.info.x==370.f||e.info.x==371.f||e.info.x==377.f))return keel10(u,eye,ray,limit,e,bg,xy,blast);
    if(kind==10u||kind==11u)return lingering10(u,eye,ray,limit,e,bg,xy,blast);
    if(kind==13u)return wound10(u,eye,ray,limit,e,bg);
    if(kind==9u)return contact10(u,eye,ray,limit,e,bg);
    int id=int(e.info.x+.25f);
    // Exposure samples before initial contact must not light the hull.
    if((id==43||(id>=23&&id<=33))&&e.b.w<=0.f&&e.rgbGain.w<.5f)return bg;
    if(kind==0u&&id==6&&e.b.w<.24f){
        if(u.stamp.y<559.624f)return bg;
        e.rgbGain.w*=.44f+.56f*smoothstep(0.f,.24f,e.b.w);
    }
    if(kind==0u&&id>=23&&id<=33){
        bool vent=id==25||id==32;
        e.a.w*=vent?1.48f:.92f+.35f*rnd10(uint(id)*8069u);
        e.b.xyz=norm10(float3(.24f+.61f*rnd10(uint(id)*8923u),id==24||id==28||id==32?-.86f:-.22f,-.69f-.48f*rnd10(uint(id)*823u)));
        bg=volumeFire10(u,eye,ray,limit,e,bg);
        return wound10(u,eye,ray,limit,e,bg);
    }
    float raceAge=e.b.w;
    float3 race=e.a.xyz;
    if(kind==3u&&id==43){
        race+=float3(-37.36f,20.40f,-12.37f)*(1.f-smoothstep(.018f,.16f,raceAge/e.info.w));
        if(e.b.w<.14f)bg=wound10(u,eye,ray,limit,e,bg);
        // Detonation in the turret follows the short, dry entry flash.
        // Match the vent at the race, with a different moving origin for
        // the first few samples while the gas runs down the hoist.
        float lift=smoothstep(.092f,.19f,e.b.w);
        if(lift<=.0f)return bg;
        e.rgbGain.w*=lift;
        e.a.xyz+=float3(-29.8f,16.9f,-8.7f)*(1.f-smoothstep(.127f,.40f,e.b.w));
        e.b.w-=.071f*(1.f-smoothstep(.18f,.76f,e.b.w));
    }
    if(kind==8u||kind<2u)return volumeFire10(u,eye,ray,limit,e,bg);
    uint mode=(kind==3u||kind==5u||kind==6u)?1u:0u;
    float3 d=e.b.xyz;
    if(kind==4u)d=norm10(float3(-.942f,.056f,-.276f));
    float3 right=norm10(cross(float3(0,0,1),d));
    if(dot(right,right)<.01f)right=float3(0,1,0);
    float3 forward=mode?norm10(cross(right,float3(0,0,1))):norm10(d);
    float3 up=norm10(cross(forward,right));
    // The upper vent and lower stator eject opposite one another.
    bool underside=kind==5u&&int(e.info.x)==22;
    if(underside)up=-up;
    float r=e.a.w*(kind==2u?1.13f:kind==3u?.713f:kind==4u?.807f:kind==5u?.883f:.91f);
    float age=e.b.w;
    float phase=saturate(age/max(.012f,e.info.w)),exposure=e.rgbGain.w;
    float3 offset=(eye-e.a.xyz)/r;
    float start=(kind==2u?.020f:underside?.013f:0.f);
    phase+=start*exp(-phase*9.f);
    if(kind==4u){
        offset.z-=.96f*smoothstep(.123f,.475f,phase);
        exposure*=.86f-.75f*smoothstep(.113f,.356f,phase);
        phase-=.026f*smoothstep(0.f,.1f,phase)*(1.f-smoothstep(.15f,.28f,phase));
    }
    if(underside)offset-=float3(.047f,-.21f,-.235f);
    float3 p=float3(dot(offset,forward),dot(offset,right),dot(offset,up));
    float3 w=float3(dot(ray,forward),dot(ray,right),dot(ray,up));
    if(kind==4u){p.x*=1.47f;w.x*=1.47f;}
    float3 inv=1.f/copysign(max(abs(w),1.e-7f),w);
    float3 aa=(billowMin(mode)-p)*inv,bb=(billowMax(mode)-p)*inv;
    float3 lo=min(aa,bb),hi=max(aa,bb);
    float beg=max(0.f,max(lo.x,max(lo.y,lo.z)));
    float end=min(limit/r,min(hi.x,min(hi.y,hi.z)));
    if(limit<1.e5f){
        float dist=length(offset+ray*(limit/r));
        if(kind==3u){
            float core=exp(-square10(dist/.124f))*(1.f-smoothstep(.012f,.064f,phase));
            bg+=float3(3.1f,.128f,.004f)*core*exposure;

        }
        float coupling=square10(saturate(1.f-dist/(kind==2u?1.32f:1.75f)));
        float light=(kind==3u?.59f*smoothstep(-.008f,.047f,phase):1.04f)*exp(-phase*7.7f)+(kind==3u?0.f:.83f)*exp(-phase*19.f)+.067f*(1.f-smoothstep(.22f,.8f,phase));
        bg+=float3(1,.225,.038)*coupling*light*exposure*(.178f+clamp(lum10(bg)*3.2f,0.f,.89f));
    }
    if(kind==3u&&id==14)return crown10(u,eye,ray,limit,e,bg,xy,blast);
    if(kind==3u&&id==43)return raceCloud10(u,eye,ray,limit,race,raceAge,e.rgbGain.w,bg,xy,blast);
    if(kind==3u)exposure*=smoothstep(-.008f,.047f,phase);
    if(end<=beg)return bg;
    uint steps=u.plan.y>2?54u:39u;
    float trans=1.f;
    float3 light=0;
    float lifetime=1.f-smoothstep(.81f,1.f,phase);
    float scatter=rnd10(xy.x+xy.y*u.dim.x+317u);
    float jitter=fract((u.randoms.z+.172f+.656f*scatter)/float(u.plan.y));
    bool hull=kind==2u&&id==13;
    bool recoil=hull&&phase<.349f;
    // Match the sampling pitch of the residual smoke as the flame dies.
    float settle=hull?smoothstep(.221f,.509f,phase):0.f;
    float pitch=u.plan.y>2?16.f-6.f*settle:11.f-settle;
    steps-=uint((u.plan.y>2?18.f:12.f)*settle);
    bool entryFirst=w.x*.68f+w.y*.73f>0.f;
    float purge=hull?smoothstep(.067f,.238f,phase)*(1.f-smoothstep(.264f,.526f,phase)):0.f;
    float dark=1.f-smoothstep(.32f,.55f,phase);
    float mature=smoothstep(.31f,.55f,phase);
    float flash=hull?1.f-.398f*smoothstep(.079f,.24f,phase):1.f;
    for(uint pass=0u;pass<(recoil?2u:1u);++pass){
        if(trans<.005f)break;
        bool entry=recoil&&(entryFirst==(pass==0u));
        float a=beg,b=end;
        float3 o=p,vdir=w;
        float optical=1.f;
        uint seed=uint(e.info.x);
        if(hull){
            // A short secondary release at the entry scar. Most of the
            // burning gas vents downrange through the opposite side.
            float3 size;
            if(entry){
                float shoulder=smoothstep(.016f,.093f,phase);
                size=float3(.133f,.273f,.208f)+float3(.091f,.127f,.097f)*shoulder;
                float3 d=p-float3(-.211f,-.099f,.002f);
                o=float3(-.83f*d.x-.558f*d.y,.558f*d.x-.83f*d.y,d.z);
                vdir=float3(-.83f*w.x-.558f*w.y,.558f*w.x-.83f*w.y,w.z);
                float rise=smoothstep(.04f,.31f,phase);
                o.z-=.122f*rise;
                optical=1.61f*(1.f-smoothstep(.122f,.349f,phase));
                seed+=51u;
            }else{
                size=bwBillow10::columnSize(phase);
                o=bwBillow10::thrust(p-bwBillow10::columnPivot(phase));
                vdir=bwBillow10::thrust(w);
                optical=1.f+1.03f*(1.f-smoothstep(.059f,.363f,phase));
            }
            float2 clip;
            o/=size;vdir/=size;
            // Bound the expanding fuel envelope in emitter space. These
            // extents include the material warp and an interpolation margin.
            float grow=1.f-exp(-16.f*phase);
            float width=.74f+.67f*grow+.59f*phase;
            float3 nearGas=float3(-.871f-.24f*grow,-width,-.646f-.739f*grow);
            float3 farGas=float3(.786f+2.55f*grow+.59f*phase,width,.64f+.891f*grow+.51f*phase);
            if(!bwTail10::slab(o,vdir,nearGas,farGas,limit/r,clip))continue;
            a=clip.x;b=clip.y;
            if(entry)optical*=sqrt(length(vdir));
        }
        // The breach and its condensation front share a world-space
        // origin and travel metric. Only the hot gas behind it is visible.
        bool bay=kind==4u&&id==20;
        float3 frontEye=float3(0.f),frontRay=float3(0.f);
        float radius=0.f,thickness=0.f;
        if(bay){
            float3 lip=float3(-4.f,.89f,3.f);
            float3 stretch=float3(1.f,.863f,.822f);
            frontEye=(eye-e.a.xyz-lip)*stretch;
            frontRay=ray*stretch;
            float wave=.55f+88.12f*age;
            radius=wave-min(1.6f,.197f*wave);
            thickness=min(2.4f,.31f*wave);
            float middle=-dot(frontEye,frontRay)/dot(frontRay,frontRay);
            float3 closest=frontEye+middle*frontRay;
            float extent=radius*radius-dot(closest,closest);
            if(extent<=0.f)continue;
            float halfSpan=sqrt(extent/dot(frontRay,frontRay));
            a=max(a,(middle-halfSpan)/r);
            b=min(b,(middle+halfSpan)/r);
            if(b<=a)continue;
            // The plume fans out after escaping the short wall opening.
            float3 anchor=float3(1.47f*dot(lip,forward),dot(lip,right),dot(lip,up))/r;
            float launch=1.f-smoothstep(0.103f,0.341f,age);
            float spread=1.f-0.424f*launch;
            float radial=1.f-0.136f*launch;
            o=o-0.240f*launch*anchor;
            float3 inverse=float3(1.f/spread,1.f/radial,1.f/radial);
            o=o*inverse;vdir=vdir*inverse;
            optical=1.f+0.440f*launch;
        }
        // Keep close-up detail on the front and avoid integrating empty
        // gas behind opaque armor. March in the emitter's local units.
        float span=(b-a)*length(vdir);
        uint count=clamp(uint(span*pitch+1.f),5u,steps);
        float ds=(b-a)/count;
        float3 q=o+vdir*(a+ds*jitter);
        float density=exposure*optical*lifetime*ds;
        float power=(kind==4u?17.35f:entry?18.9f:9.78f)*flash;
        for(uint i=0;i<count;i++,q+=vdir*ds){
            float4 v=bwBillow10::material(blast,q,phase,mode,seed);
            if(v.x<.00075f)continue;
            if(bay){
                float contact=length(frontEye+frontRay*(r*(a+ds*(float(i)+jitter))));
                float fringe=1.310f*thickness*(.5f-v.w);
                v.x*=1.f-smoothstep(radius-thickness,radius,contact+max(0.f,fringe));
            }
            float heat=v.y,t2=heat*heat;
            // The jet lifts and thins after clearing the torn skin.
            float gap=entry?0.f:purge*(1.f-smoothstep(.55f,2.52f,q.x+.45f*v.w));
            float shadow=(1.f-smoothstep(.15f,.84f,heat))*dark;
            float absorb=1.f-exp(-v.x*density*(7.38f+4.87f*shadow)*(1.f-.55f*gap));
            float diffuse=v.z*(.67f+.33f*v.w);
            float3 soot=mix(float3(.003f,.0036f,.0048f),float3(.118f,.132f,.155f),diffuse*mix(diffuse,1.f,mature));
            float3 flame=mix(float3(1.47f,.047f,.004f),float3(1.f,.339f,.048f),t2);
            flame*=float3(1.f+.36f*gap,1.f-.71f*gap,1.f-.84f*gap);
            flame=mix(flame,float3(1.f,.722f,.352f),smoothstep(.828f,.998f,heat)*square10(1.f-.95f*gap));
            float energy=power*t2*t2*(.21f+.79f*heat)*(1.f-.32f*gap);
            light+=trans*absorb*(soot+flame*energy);
            trans*=1.f-absorb;
            if(trans<.005f)break;
        }
    }
    return bg*trans+light;
}
// A wing clips chip 1429 just behind the severed bow. Tiny, ballistic
// flecks cross the camera for only a few exposures, behind opaque metal.
inline float3 skid10(float frame,float3 eye,float3 ray,float limit,float3 bg,float focal){
    if(frame<792.79f||frame>800.f)return bg;
    float age=frame-792.79f;
    float3 src=float3(2267.06f,-543.65f,2078.32f);
    float3 p=src-eye;
    float z=dot(p,ray);
    if(z<0.f||z>limit+1.f+age*7.f)return bg;
    float sep=length(p-ray*z);
    if(sep>1.8f+age*7.5f)return bg;
    if(z<limit+.043f)bg+=float3(9.f,4.76f,1.67f)*(exp(-age*4.85f)*exp(-sep*sep*11.4f));
    for(uint i=0;i<19u;i++){
        float a=rnd10(i*781u+1524u),b=rnd10(i*271u+6601u),w=rnd10(i*383u+7355u);
        float3 v=float3(-1.6f-4.34f*a,.632f+2.01f*b,2.52f*w-.42f);
        float dt=age/(1.f+age*.166f);
        float3 tip=src+v*dt;
        tip.z-=.00851f*age*age;
        float3 base=tip-v*(min(.135f+.052f*b,age)/(1.f+.26f*age));
        float u,d;
        float rr=distanceLine10(eye,ray,base,tip,u,d);
        if(d>limit+.018f||d<0.f)continue;
        float width=max(.0136f+.015f*w,.54f*d/focal);
        float glow=exp(-rr*rr/(width*width))*exp(-age*(.57f+w*.68f));
        bg+=float3(10.3f,2.45f+b*3.1f,.43f+.41f*b)*(glow*(.21f+.79f*u));
    }
    return bg;
}
// The black mount opens along the projectile-side roof seams. Start the
// airborne sheets there, advecting the released air with the moving carrier.
// Coordinates on a sheet refer to real transverse metres and axial lag.
inline float3 darkGunAV14(constant Uniform10 &u,float3 eye,float3 ray,float limit,
                          Event10 e,float3 bg,texture3d<float> blast,
                          thread float2 *offsetPx,thread float *frontDistance){
    float age=e.b.w;
    if(age<=.102f||age>=.792f||e.rgbGain.w<=.0001f||e.a.w<=.0001f)return bg;
    float a=age-.102f;
    float pulse=smoothstep(.102f,.272f,age)*(1.f-smoothstep(.372f,.792f,age))*e.rgbGain.w;
    // eventList eases e.a from the entry towards the hoist. Recover
    // AV (444,0,65.94) and centre the source on the opening between rails 104 and 108.
    float3 socket=e.a.xyz+float3(-27.f,59.f,-2.89f)*(1.f-smoothstep(.047f,.217f,age/max(.01f,e.info.w)));
    float3 ahead=norm10(float3(.99873f,-.04568f,.02131f));
    float3 across=norm10(cross(float3(-.02179f,-.00998f,.99971f),ahead));
    float3 up=cross(ahead,across);

    float3 roof=socket+2.f*ahead-13.f*across+48.06f*up;
    float3 lip=socket+29.71f*ahead-57.64f*across+2.85f*up;
    float3 roofDir=norm10(up+.203f*ahead-.177f*across);
    float3 lipDir=norm10(.938f*ahead-.355f*across+.093f*up);
    float rise=199.f*a+14.f*(1.f-exp(-9.f*a));
    float sweep=19.f+156.f*a+28.f*(1.f-exp(-10.f*a));
    bool sideFirst=dot(ray,(lip+lipDir*sweep)-(roof+roofDir*rise))<0.f;
    float tr=1.f;
    float3 scatter=float3(0.f),bend=float3(0.f);
    for(int branch=0;branch<2;++branch){
        bool side=(branch==0)==sideFirst;
        if(side&&age>=.614f)continue;
        float3 origin=side?lip:roof;
        float3 axis=side?lipDir:roofDir;
        float3 xdir=norm10(cross(side?up:across,axis)),ydir=cross(axis,xdir);
        float lift=side?sweep:rise;
        float xrad=side?17.f+.62f*lift:54.f+1.11f*lift;
        float yrad=side?13.f+.29f*lift:40.f+.87f*lift;
        float thick=side?1.73f+.031f*lift:3.15f+.036f*lift;
        float lag=side?6.f+.24f*lift:12.f+.51f*lift;
        float3 o=eye-origin;
        float3 p=float3(dot(o,xdir),dot(o,ydir),dot(o,axis)-lift);
        float3 w=float3(dot(ray,xdir),dot(ray,ydir),dot(ray,axis));
        // Clip to the actual solid depth. March the same intact chord while
        // the carrier or a piece of ejecta crosses a camera ray.
        float3 box=float3(xrad,yrad,.5f*lag+6.48f*thick);
        float3 center=p+float3(0.f,0.f,.5f*lag+1.26f*thick);
        float3 inv=float3(copysign(1.f/max(1.e-7f,abs(w.x)),w.x),
                          copysign(1.f/max(1.e-7f,abs(w.y)),w.y),
                          copysign(1.f/max(1.e-7f,abs(w.z)),w.z));
        float3 t0=(-box-center)*inv,t1=(box-center)*inv;
        float beg=max(min(t0.x,t1.x),max(min(t0.y,t1.y),min(t0.z,t1.z)));
        float end=min(max(t0.x,t1.x),min(max(t0.y,t1.y),max(t0.z,t1.z)));
        if(end<=max(0.f,beg)||beg>=limit)continue;
        float path=0.f,mass=0.f;
        int count=side?52:80;
        float dt=(end-beg)/float(count);
        for(int i=0;i<count;++i){
            float left=max(0.f,beg+float(i)*dt);
            float right=min(limit,beg+float(i+1)*dt);
            if(left>=limit)break;
            if(left>=right)continue;
            float ds=right-left,t=.5f*(left+right);
            float3 q=p+t*w;
            float x=q.x/xrad,y=q.y/yrad;
            float r2=x*x+y*y;
            if(r2>=1.f)continue;
            float h=dot(q.x*xdir+q.y*ydir+(q.z+lift)*axis,up);
            if(h<=-14.f)continue;
            // Corrugation contributes at most 1.49 thicknesses in
            // either direction, plus 1.37 retardation or 1.08 advance.
            float flat=(q.z+lag*(.91f*x*x+.84f*y*y+.18f*x*y))/thick;
            if(flat>7.19f||flat< -9.51f)continue;
            // An open, raked sheet. Debris leaves two faster lobes above
            // the split. The transverse derivative bends the background too.
            float a0=7.1f*x-2.6f*y+.79f*a;
            float a1=3.8f*x+9.3f*y-1.6f*a;
            float a2=13.7f*x+8.2f*y+2.7f*a;
            float d=flat+.77f*sin(a0)+.46f*sin(a1)+.26f*sin(a2);
            // Raised roof panels divert the leading edge. Two soft
            // delays account for the fast seam and the slower wake of 104.
            float slowX=x-.22f*y+.126f,slowY=y-.169f;
            float fastX=x-.37f,fastY=y+.263f;
            float slow=0.f,fast=0.f;
            if(!side){
                slow=1.37f*exp(-12.f*slowX*slowX-4.1f*slowY*slowY);
                fast=1.08f*exp(-7.f*fastX*fastX-5.3f*fastY*fastY);
                d+=slow-fast;
            }
            if(d>4.61f||d< -6.64f)continue;
            float3 uv=float3(5.78f*x+.92f*a,5.f*y-.86f*a,.083f*q.z+2.58f*a)
                     +(side?float3(3.37f,20.84f,9.81f):float3(9.47f,15.42f,27.28f));
            float4 bulk=bwBillow10::micro(blast,uv);
            float4 curl=bwBillow10::micro(blast,uv*2.85f+.79f*bulk.xyz+float3(a,.76f*a,2.1f*a));
            float wing=1.f-smoothstep(.42f,.992f,r2+.21f*bulk.w);
            wing*=1.f-smoothstep(.76f,1.f,r2);
            wing*=smoothstep(-2.f,8.f,h+12.f);
            if(side)wing*=1.f-smoothstep(.319f,.614f,age);
            if(wing<=0.f)continue;
            float s=d+1.03f*bulk.y+.57f*curl.x;
            if(!side)s+=.57f*bulk.y+.34f*curl.w;
            float wet=smoothstep(-.22f,.58f,.86f*bulk.x+.77f*curl.y+.29f*bulk.z);
            float c0=.77f*cos(a0),c1=.46f*cos(a1),c2=.26f*cos(a2);
            float gx=(lag*(1.82f*x+.18f*y)+thick*(7.1f*c0+3.8f*c1+13.7f*c2))/xrad;
            float gy=(lag*(1.68f*y+.18f*x)+thick*(-2.6f*c0+9.3f*c1+8.2f*c2))/yrad;
            gx+=thick*(-24.f*slowX*slow+14.f*fastX*fast)/xrad;
            gy+=thick*((5.28f*slowX-8.2f*slowY)*slow+10.6f*fastY*fast)/yrad;
            float3 grad=axis+gx*xdir+gy*ydir;
            // Integrate the compact crest through the local tangent slab.
            // Close to a grazing ray the limit is its value at the centre.
            float halfSpan=.5f*abs(dot(grad,ray))*ds/thick;
            float crest=square10(saturate(1.f-square10(s/.91f)));
            if(halfSpan>.024f){
                float hi=min(1.f,max(-1.f,(s+halfSpan)/.91f));
                float lo=min(1.f,max(-1.f,(s-halfSpan)/.91f));
                float upper=hi*(1.f-hi*hi*(.66666667f-.2f*hi*hi));
                float lower=lo*(1.f-lo*lo*(.66666667f-.2f*lo*lo));
                crest=max(0.f,(upper-lower)*.455f/halfSpan);
            }
            float tail=smoothstep(-4.2f,-1.69f,s)*(1.f-smoothstep(-1.69f,-.18f,s));
            if(crest<=0.f&&tail<=0.f&&(d>1.03f+halfSpan||d< -2.59f-halfSpan))continue;
            float4 grain=bwBillow10::micro(blast,uv*7.68f+1.3f*curl.xyz+float3(2.6f*a,1.31f*a,3.8f*a));
            float spray=smoothstep(-.054f,.55f,.87f*grain.y+.83f*curl.w+.64f*bulk.z);
            // Keep the dry channel above the hoist and break up the outer
            // rarefaction as the low sheets spill over the side plating.
            float vent=.066f+.934f*smoothstep(.028f,.42f,r2+.123f*bulk.w);
            float fog=crest*(.052f+1.38f*wet)*(.82f+.71f*grain.x);
            float dust=tail*spray*(.077f+.84f*wet);
            // Broken seams impart different flight times. Streaks of
            // entrained grit stretch along the pressure gradient.
            float3 skid=float3(28.f*x+2.68f*bulk.x-1.42f*a,
                                36.f*y+2.56f*bulk.y+.83f*a,1.08f*d-2.67f*a);
            float4 grains=bwBillow10::micro(blast,skid+.614f*curl.xyz);
            float opening=smoothstep(-.296f,.43f,.64f*bulk.w+.57f*curl.x+.38f*grains.z);
            float grit=smoothstep(.146f,.613f,.68f*grains.y+.81f*grain.w+.47f*curl.x);
            float vapor=smoothstep(-.156f,.533f,bulk.z+.61f*curl.y+.13f*grains.w);
            float halo=(.074f+1.59f*opening)*fog*(1.f-.54f*slow);
            float drift=tail*grit*(.071f+.84f*wet);
            float amount=wing*vent*(halo+.42f*dust+1.04f*drift)*(.37f+1.23f*vapor);
            if(side){
                float slip=1.f-smoothstep(-6.f,18.f,h);
                float fleck=.47f+.94f*vapor;
                amount=wing*(.16f+.84f*vent)*fleck*(.39f*fog+(.24f+.73f*slip)*dust+.66f*drift);
            }
            float cloud=1.f-exp(-.191f*pulse*amount*ds/thick);
            float3 normal=norm10(grad);
            float sky=.567f+.27f*dot(normal,u.sun.d_power.xyz)+.34f*crest;
            float bounce=(.31f+.71f*dust+.75f*drift)*(1.f-smoothstep(.18f,.61f,age));
            float3 source=float3(.734f,.834f,.942f)*sky+float3(1.63f,.631f,.216f)*bounce;
            if(side)source=source*.66f+float3(.37f,.09f,.012f)*(.23f+dust);
            scatter+=tr*cloud*source;
            tr*=1.f-cloud;
            if(offsetPx||frontDistance){
                float delta=(d-.08f)/.92f,wake=(d+1.09f)/1.47f;
                float dp=-6.f*delta*square10(saturate(1.f-delta*delta))/.92f
                         +2.16f*wake*square10(saturate(1.f-wake*wake))/1.47f;
                if(halfSpan>.024f){
                    // Charge followed by rarefaction. Average dP over the
                    // same path as extinction to avoid strobing on the rim.
                    float ch=saturate(1.f-square10(delta+halfSpan/.92f));
                    float cl=saturate(1.f-square10(delta-halfSpan/.92f));
                    float rh=saturate(1.f-square10(wake+halfSpan/1.47f));
                    float rl=saturate(1.f-square10(wake-halfSpan/1.47f));
                    dp=(ch*ch*ch-cl*cl*cl-.36f*(rh*rh*rh-rl*rl*rl))*(.5f/halfSpan);
                }
                float lever=saturate(1.f-t/max(.0001f,limit));
                float gradWeight=dp*wing*(.58f+.73f*wet)*(ds/thick)*lever;
                bend+=grad*gradWeight;
                float weight=cloud+.029f*abs(gradWeight)*pulse;
                path+=t*weight;
                mass+=weight;
            }
        }
        if(frontDistance&&mass>1.e-6f)*frontDistance=min(*frontDistance,path/mass);
    }
    if(offsetPx){
        float3 gaze=u.camera.d_y.xyz;
        float z=max(.01f,dot(ray,gaze));
        float3 image=(bend-ray*(dot(bend,gaze)/z))*(u.camera.r_focal.w*.00197f*pulse/z);
        float dx=dot(image,u.camera.r_focal.xyz),dy=-dot(image,u.camera.u_x.xyz);
        float bound=max(.001f,float(u.dim.x)*(3.62f/1920.f));
        float tame=bound/sqrt(bound*bound+dx*dx+dy*dy);
        offsetPx->x+=tame*dx;
        offsetPx->y+=tame*dy;
    }
    return bg*tr+scatter;
}
// Short-lived condensation on the rarefaction behind a release. All lengths
// are in metres. Only the camera ray and its first solid hit enter
// from the image. Optional outputs use the active shutter sample and camera.
// offsetPx is a gather displacement in current render pixels, +Y down.
// frontDistance is in metres along the unit ray. Pass 0 and limit initially.
inline float3 front10(constant Uniform10 &u,float3 eye,float3 ray,float limit,
                      Event10 e,float3 bg,texture3d<float> blast,bool measured,
                      thread float2 *offsetPx=nullptr,thread float *frontDistance=nullptr){
    int id=int(e.info.x+.25f),kind=int(e.info.z+.25f);
    if(kind==3&&id==14)return darkGunAV14(u,eye,ray,limit,e,bg,blast,offsetPx,frontDistance);
    bool corvette=(kind==2&&id==13),bay=(kind==4&&id==20),gun=(kind==3&&id==43);
    if(!(corvette||bay||gun))return bg;
    if(!gun&&e.a.w<=.0001f)return bg;
    float age=e.b.w;
    float start=bay?.076f:gun?.096f:.013f;
    float stop=bay?.367f:gun?.401f:.315f;
    if(age<=start||age>=stop||e.rgbGain.w<=.0001f)return bg;

    // The local contact follows the hull. The S2 flash travels down the
    // hoist in the event stream. The vent originates at the race instead.
    float3 origin=e.a.xyz;
    float3 up=gun?float3(.099f,.064f,.993f):float3(.007f,-.020f,1.f);
    float3 axis=bay?norm10(float3(-.942f,.056f,-.276f)):gun?up:norm10(e.b.xyz);
    float elapsed=age-start;
    float release=1.f-exp(-elapsed*18.f);
    float ramp=smoothstep(start,start+(bay?.071f:gun?.065f:.069f),age);
    ramp*=1.f-smoothstep(bay?.247f:gun?.252f:.171f,stop,age);
    if(bay&&measured)return bg;
    float radius;
    float3 stretch=float3(1.f);
    if(bay){
        // Fit to the slow-motion cell onsets on the 22 moving sections
        // of the Kite, including the vertical offset to the access walk.
        origin+=float3(-4.f,.89f,3.f);
        stretch=float3(1.f,.863f,.822f);
        radius=.55f+88.12f*age;
    }else if(gun){
        origin+=float3(-37.36f,20.40f,-12.37f)*(1.f-smoothstep(.018f,.16f,age/e.info.w));
        origin+=up*2.52f;
        radius=37.6f+339.f*elapsed+9.f*release;
    }else{
        // The visible condensate trailing the pressure pulse slows
        // as ambient air is entrained through the ruptured flank.
        radius=107.3f*sqrt(age);
        // Longitudinal frames and the deep keel retard the sideways
        // release while gas drives through both broadside vents.
        stretch=float3(1.f,1.157f,1.249f);
        origin+=axis*(.138f*radius);
    }
    // Transform the view ray into the anisotropic travel metric without
    // normalising it. Its parameter still measures true optical path length.
    float warp=corvette?-.136f:gun?.196f:0.f;
    float3 o=eye-origin;
    float3 p=(o+axis*(warp*dot(o,axis)))*stretch;
    float3 w=(ray+axis*(warp*dot(ray,axis)))*stretch;
    float inv=1.f/max(1.e-6f,dot(w,w));
    float mid=-dot(w,p)*inv;
    float3 q0=p+w*mid;
    float d2=dot(q0,q0);
    float thick=bay?.349f+.029f*radius:gun?1.19f+.038f*radius:.884f+.032f*radius;
    // Enclose the maximum angular displacement, pressure kernel and
    // porous trailing mist. Keep the existing S2 support and quadrature.
    float outer=radius+(gun?1.4f:2.99f)*thick;
    float h2=outer*outer-d2;
    if(h2<=0.f)return bg;
    float span=sqrt(h2*inv);
    if(mid+span<=0.f||mid-span>=limit)return bg;
    float inner=max(0.f,radius-(gun?3.24f:6.31f)*thick);
    float gap=sqrt(max(0.f,(inner*inner-d2)*inv));
    float3 seed=corvette?float3(5.58f,16.9f,8.3f):
                bay?float3(12.44f,6.1f,11.06f):float3(9.23f,15.46f,23.1f);
    // Gas axes in the local vent frame used by expulsion10. The main
    // column is sheared in travel. The entry jet vents against that flow.
    float3 lateral=norm10(cross(float3(0.f,0.f,1.f),axis));
    float3 stream=corvette?norm10(((1.f+warp)*axis+.238f*lateral)*stretch):norm10(axis*stretch);
    float3 backflow=norm10((-.83f*(1.f+warp)*axis-.558f*lateral)*stretch);
    float3 across=norm10(cross(float3(0.f,0.f,1.f),stream));
    float3 vertical=norm10(cross(stream,across));
    // Fit a second-order travel correction to first flex on all 22
    // sections. The front slows at the launch rig, then spills past it.
    float delay=smoothstep(.137f,.194f,age)*(1.f-smoothstep(.204f,.289f,age));
    float axial=-2.516f+1.932f*delay+.301f*smoothstep(.19f,.294f,age);
    float skew=-2.021f-1.75f*delay;
    // Sample the material on a streamline upstream of each wet parcel.
    // These are the time and space transforms used by expulsion10.
    float3 gasUp=norm10(cross(axis,lateral));
    float gasAge=saturate(age/max(.012f,e.info.w));
    float3 feed=float3(0.f);
    float3 scale=float3(1.f);
    if(bay){
        float gasRise=.96f*smoothstep(.123f,.475f,gasAge);
        gasAge-=.026f*smoothstep(0.f,.1f,gasAge)*(1.f-smoothstep(.15f,.28f,gasAge));
        float opening=1.f-smoothstep(.103f,.341f,age);
        float lateralScale=1.f/(1.f-.136f*opening);
        scale=float3(1.47f/(1.f-.424f*opening),lateralScale,lateralScale);
        feed=float3(-4.f,.89f,3.f)*((1.f-.240f*opening)/(.807f*e.a.w));
        feed.z-=gasRise;
    }else if(corvette){
        gasAge+=.020f*exp(-gasAge*9.f);
        feed=axis*((.138f*radius)/(1.13f*e.a.w));
    }
    float3 scatter=float3(0.f);
    float tr=1.f;
    float3 bend=float3(0.f);
    float path=0.f,mass=0.f;
    float3 k0=float3(6.32f,-2.61f,3.52f),k1=float3(8.83f,10.05f,-7.7f);
    float3 k2=float3(5.43f,-16.13f,-22.76f);
    float direct=square10(saturate(dot(ray,u.sun.d_power.xyz)));
    float3 sky=bay?float3(.871f,.958f,1.1f):float3(.73f,.839f,.963f);
    float3 warm=float3(1.35f,.655f,.249f)*(1.f-.61f*age/stop);
    float ext=ramp*e.rgbGain.w*(bay?.321f:gun?.344f:.289f);
    // Two disjoint intervals if the ray crosses the dry centre. Clip BOTH
    // against the deck, hull or fighter and allow the lens inside the wave.
    for(int branch=0;branch<2;++branch){
        float a=branch==0?-span:gap;
        float b=branch==0?-gap:span;
        if(mid+b<=0.f||mid+a>=limit)continue;
        // Anchor quadrature to the full chord in metres. Only the two
        // clipped cells move if an object crosses the line of sight.
        float partPath=0.f,partMass=0.f;
        int n=gun?32:48;
        float step=(b-a)/float(n);
        for(int i=0;i<n;++i){
            float left=max(-mid,a+float(i)*step);
            float right=min(limit-mid,a+float(i+1)*step);
            if(right<=left)continue;
            float ds=right-left,t=.5f*(left+right);
            float3 q=q0+w*t;
            float r=sqrt(max(1.e-7f,dot(q,q)));
            float3 normal=q/r;
            float3 local=o+ray*(mid+t);
            float along=dot(normal,axis);
            float drive=dot(normal,stream);
            float crossflow=dot(normal,across);
            float air=1.f,skin=1.f,sweep=0.f,apron=0.f,deck=0.f;
            float3 drift=float3(0.f);
            float wet;
            if(bay){
                // The measured lip is 13.74 m above the deck. A service
                // walk cuts across it down 1.6 m, with ribs 6.7 m overhead.
                float h=dot(local,up)+13.74f;
                deck=q.z-.822f*h;
                float floor=1.f-smoothstep(.88f,5.6f,h);
                float ceiling=smoothstep(18.9f,20.55f,h);
                float railHeight=12.14f+.116f*(local.x+.8f);
                float walk=exp(-square10((h-railHeight)/1.24f))*smoothstep(-17.f,-2.1f,local.x);
                float core=smoothstep(.518f,.872f,drive);
                float fan=smoothstep(.067f,.626f,drive);
                wet=smoothstep(.142f,.629f,drive)*smoothstep(.018f,.66f,h);
                wet*=1.f-.991f*ceiling;
                wet*=1.f-.931f*walk;
                // The fixtures 2.45 m from the wall shadow the low mist.
                float rib=exp(-.082f*square10(local.x+2.45f));
                wet*=1.f-.408f*floor*rib;
                wet*=.742f+.928f*floor;
                // Thin mist from the truss mixes slowly with the hot centre.
                // Outside the plume a few moist clumps run along the deck.
                float falling=smoothstep(.47f,.87f,-normal.z);
                air=saturate(core+(.27f+.325f*falling)*floor*fan);
                apron=(1.f-smoothstep(.21f,2.38f,h))*fan;
                // Both hot wakes lie just above the deck. Carry the jet
                // origin with the accelerating launch run while it fails.
                float distance=local.y-(16.21f-46.f*age);
                float nozzle=min(abs(local.x+15.7f),abs(local.x+19.2f));
                float wake=exp(-.27f*(square10(nozzle)+square10(h-3.57f)));
                wet*=1.f-.89f*wake*smoothstep(-1.1f,2.22f,distance);
                // The two warm exhaust trails mix into a broad dry wake
                // behind the launch line, while the sheet races on at deck level.
                float dry=smoothstep(.35f,.86f,normal.y);
                skin=(.009f+.883f*air+.097f*floor)*(1.f-.78f*dry);
                float upflow=dot(vertical,normal);
                float shear=skew*crossflow+.082f*upflow;
                sweep=1.295f+1.591f*crossflow+(axial*drive+shear)*drive;
                drift=(2.f*axial*drive+shear)*stream+(1.591f+skew*drive)*across+.082f*drive*vertical;
            }else if(gun){
                float h=dot(local,up);
                float vent=dot(normal,float3(-.811f,-.585f,.078f));
                wet=smoothstep(-1.6f,2.1f,h)*(1.f-smoothstep(.31f,.81f,along));
                float sling=dot(normal,float3(.623f,.43f,.653f));
                wet*=.019f+1.17f*smoothstep(.143f,.792f,vent)+.56f*smoothstep(.7f,.94f,sling);
            }else{
                // The inlet and the forward plume leave separate strips
                // of wet air. The downward wake shelters the hot keel.
                float inlet=dot(normal,backflow);
                float outflow=smoothstep(.438f,.95f,drive);
                float recoil=smoothstep(.614f,.959f,inlet);
                float strip=dot(normal,float3(.054f,.701f,-.71f));
                float under=smoothstep(.658f,.96f,strip);
                float shoulder=dot(normal,float3(-.635f,.402f,.66f));
                float high=smoothstep(.744f,.977f,shoulder);
                float spill=dot(normal,float3(.705f,-.538f,-.463f));
                float port=smoothstep(.8f,.979f,spill);
                wet=.803f*outflow+.419f*recoil+1.381f*under+1.091f*high+.619f*port;
                // The keel and broadside plates shelter the air around the
                // opening. Each opaque first hit still clips the chord above.
                float3 hull=local+axis*(.138f*radius);
                float beam=dot(hull,float3(-.927f,-.375f,0.f));
                float solid=max(abs(beam)-14.35f,abs(hull.z+.74f)-9.63f);
                wet*=.115f+.885f*smoothstep(-5.4f,1.3f,solid);
                // The forward jet scours out the hottest part of the cavity.
                float centre=smoothstep(.645f,.936f,drive);
                wet*=1.f-.884f*centre;
                // The two lift nozzles heat the wake under the keel.
                float bell=min(square10(hull.x+11.25f)+square10(hull.y-27.57f),
                               square10(hull.x-17.73f)+square10(hull.y+43.94f));
                float plume=(1.f-smoothstep(2.f,9.f,sqrt(bell)))*smoothstep(8.f,16.f,-hull.z);
                wet*=1.f-.968f*plume;
                air=saturate(outflow+recoil+.47f*high+.521f*under+.409f*port);
                skin=.037f+.85f*air;
                // Moisture entrained at the vent edges evaporates quickly.
                float current=1.f-smoothstep(.079f,.229f,age);
                wet*=.347f+1.197f*current;
                sweep=.886f-1.09f*drive*drive+1.229f*crossflow-.483f*normal.z+1.839f*drive*normal.z;
                drift=(-2.18f*drive+1.839f*normal.z)*stream+1.229f*across+float3(0.f,0.f,-.483f+1.839f*drive);
            }
            if(wet<.001f)continue;
            // Corrugation belongs to the pressure field, independent of
            // the finer advected droplets. Its angular gradient is analytic.
            float a0=dot(normal,k0)+seed.x+age*4.86f;
            float a1=dot(normal,k1)+seed.y-age*3.12f;
            float a2=dot(normal,k2)+seed.z+age*6.39f;
            float fold=.236f*sin(a0)+.105f*sin(a1)+.047f*sin(a2);
            if(!gun)fold=fold*1.47f+sweep;
            float s=(r-radius)/thick+fold;
            if(!gun&&apron<=0.f){
                // All micro samples lie in [-1,1]. Bound the displacement
                // of the veil and crest before any trilinear texture taps.
                // This entire interval also encloses the refractive lobes.
                float spread=.517f+1.197f*(1.f-.61f*air);
                if(s< -3.23f-spread||s>.185f+spread)continue;
            }
            // Advect a coarse moisture field with the wave and shear finer
            // filaments through it. The same 3-D cells appear in every lens.
            float3 uv=normal*3.92f+local*(bay?.063f:.011f)+seed;
            float4 bulk=bwBillow10::micro(blast,uv);
            float3 sheet=uv*2.85f+bulk.xyz*.87f-axis*(age*2.17f);
            float4 curl=bwBillow10::micro(blast,sheet);
            float3 parcel=sheet*2.99f+curl.xyz*1.23f+normal*(.318f*(r-radius)/thick);
            float4 fleck=bwBillow10::micro(blast,parcel);
            float d=s+.301f*bulk.y+.144f*curl.x+.071f*fleck.z;
            if(!gun)d+=(.64f*bulk.y+.39f*curl.x+.166f*fleck.z)*(1.f-.61f*air);
            if(!gun&&apron<=0.f&&(d<=-3.23f||d>=.185f)&&(s<=-1.834f||s>=.846f))continue;
            float crest=smoothstep(-.478f,-.062f,d)*(1.f-smoothstep(-.034f,.185f,d));
            float veil=smoothstep(-2.20f,-.837f,d)*(1.f-smoothstep(-.837f,.011f,d));
            float mist=.691f*bulk.w+.646f*curl.z+.567f*fleck.y;
            float pocket=smoothstep(-.356f,.379f,bulk.x+.56f*curl.y+.29f*fleck.x);
            float wetness=smoothstep(bay?-.421f:-.284f,.55f,mist);
            float film=wet*((bay?.088f:.073f)+wetness)*(.225f+1.49f*pocket);
            float amount=film*(1.34f*crest+.13f*veil);
            if(!gun){
                float jet=smoothstep(-.071f,.322f,bulk.z+.553f*curl.y+.21f*fleck.y);
                // Detached condensate lags the head of the pressure
                // wave, breaks up in the hot core and rolls in the wake.
                float transfer=1.f;
                if(d>-3.23f&&d<.185f){
                    // Probe upstream, 63.4% of the way from the lip or
                    // 61.6% from the shifted corvette source to this parcel.
                    float3 probe=local*((bay?.634f/.807f:.616f/1.13f)/e.a.w)+feed;
                    float3 pos=float3(dot(probe,axis),dot(probe,lateral),dot(probe,gasUp));
                    float4 density;
                    // Transform the return jet back into its smaller
                    // fuel volume, including its independent rise and seed.
                    if(corvette&&drive<-.284f){
                        float shoulder=smoothstep(.016f,.093f,gasAge);
                        float3 size=float3(.133f,.273f,.208f)+float3(.091f,.127f,.097f)*shoulder;
                        float3 delta=pos-float3(-.211f,-.099f,.002f);
                        pos=float3((-.83f*delta.x-.558f*delta.y)/size.x,
                                   (.558f*delta.x-.83f*delta.y)/size.y,
                                   (delta.z-.122f*smoothstep(.04f,.31f,gasAge))/size.z);
                        density=bwBillow10::material(blast,pos,gasAge,0u,64u);
                    }else{
                        density=bwBillow10::look(blast,pos*scale,gasAge,0u,bay?20u:13u);
                    }
                    float plume=smoothstep(.022f,.47f,density.x);
                    if(corvette)plume*=smoothstep(.0f,.26f,abs(drive+.284f));
                    float heat=smoothstep(.21f,.796f,density.y);
                    transfer=1.f+plume*(.57f-1.18f*heat);
                }
                float mistTrail=smoothstep(-3.23f,-1.85f,d)*(1.f-smoothstep(-1.85f,-.38f,d));
                float roll=.14f+.53f*air+.93f*jet;
                float starved=1.f-air;
                float plume=(.071f+.969f*jet)*starved+air;
                amount=film*(1.236f*skin*crest*plume+.178f*roll*veil+.283f*jet*mistTrail);
                amount*=transfer*(.166f+.67f*air+.614f*jet);
                if(apron>0.f){
                    // Project to the inclined deck before evaluating the
                    // distance travelled by the thin rolling strip of spray.
                    float rail=sqrt(q.x*q.x+q.y*q.y+deck*deck);
                    float run=(rail-radius)/thick-.18f+.91f*bulk.w+.68f*curl.x;
                    float slip=smoothstep(-3.64f,-1.7f,run)*(1.f-smoothstep(-1.7f,.06f,run));
                    amount+=1.15f*wet*apron*slip*(.13f+jet)*(.32f+pocket);
                }
                float edge=(r-radius)/thick;
                amount*=smoothstep(-6.31f,-5.65f,edge)*(1.f-smoothstep(2.43f,2.99f,edge));
            }
            float cloud=1.f-exp(-ext*amount*ds/thick);
            float diffuse=.76f+.24f*dot(normal,u.sun.d_power.xyz)+.16f*direct;
            float rim=square10(1.f-abs(dot(normal,ray)));
            float bounce=.19f+.79f*square10(saturate(dot(-ray,normal)));
            float3 source=sky*(diffuse+.681f*crest*(.46f+.87f*rim))+warm*bounce;
            scatter+=tr*cloud*source;
            tr*=1.f-cloud;
            if(offsetPx||frontDistance){
                float dist=mid+t;
                float gradient=0.f;
                if(offsetPx){
                    // Compression followed by rarefaction. Both lobes have
                    // compact support and C2 boundaries. The pressure profile
                    // drives refraction even between patches of condensate.
                    float delta=(s-.153f)/.693f;
                    float wake=(s+.743f)/1.091f;
                    float dp=-6.f*delta*square10(saturate(1.f-delta*delta))/.693f
                             +2.16f*wake*square10(saturate(1.f-wake*wake))/1.091f;
                    float3 angular=k0*(.236f*cos(a0))+k1*(.105f*cos(a1))+k2*(.047f*cos(a2));
                    if(!gun)angular=angular*1.47f+drift;
                    float3 grad=normal+(angular-normal*dot(normal,angular))*(thick/r);
                    grad=grad*stretch;
                    grad+=axis*(warp*dot(axis,grad));
                    // Finite background parallax. A sample on the wall
                    // changes the optical depth but cannot move the wall.
                    float lever=saturate(1.f-dist/max(.0001f,limit));
                    gradient=dp*wet*(ds/thick)*lever;
                    bend+=grad*gradient;
                }
                float weight=cloud+.029f*abs(gradient)*ramp;
                partPath+=dist*weight;
                partMass+=weight;
            }
        }
        // Keep the near lobe separate from the opposite side of the cavity.
        // Fade to the far lobe when the near one disappears at a silhouette.
        if(frontDistance){
            float use=1.f-smoothstep(.0001f,.004f,mass);
            path+=partPath*use;
            mass+=partMass*use;
        }
    }
    if(frontDistance&&mass>1.e-6f)*frontDistance=min(*frontDistance,path/mass);
    if(offsetPx){
        // Perspective Jacobian for the actual lens. The longitudinal
        // component cancels even for rays near the edge of a wide shot.
        float3 gaze=u.camera.d_y.xyz;
        float z=max(.01f,dot(ray,gaze));
        float strength=(bay?.00176f:gun?.00151f:.00145f)*ramp*e.rgbGain.w;
        float3 image=(bend-ray*(dot(bend,gaze)/z))*(u.camera.r_focal.w*strength/z);
        float dx=dot(image,u.camera.r_focal.xyz),dy=-dot(image,u.camera.u_x.xyz);
        float bound=max(.001f,float(u.dim.x)*(3.5f/1920.f));
        float tame=bound/sqrt(bound*bound+dx*dx+dy*dy);
        offsetPx->x+=tame*dx;
        offsetPx->y+=tame*dy;
    }
    return bg*tr+scatter;
}

inline float3 battle10(constant Uniform10 &u,const device Event10 *events,float3 eye,float3 ray,float end,float3 c,uint2 xy,texture3d<float> blast,texture3d<float> deckPulse,thread float2 &bend,thread float &front,const device Pose10 *carrier=nullptr){
    if(eye.z<-.1f)return c;
    if(end<1.e5f && eye.z+ray.z*end>4.f && u.stamp.y>899.f){
        float3 surface=eye+ray*end;
        float depth=0.f;
        for(uint i=0;i<u.counts.y;++i)
            depth+=stackLight10::density(surface,u.sun.d_power.xyz,events[16+i]);
        c=stackLight10::filterLight(c,depth);
    }
    for(uint j=0;j<u.counts.y;j++){
        Event10 e=events[16+j];
        if(carrier&&int(e.info.x+.25f)==43&&int(e.info.z+.25f)==12)
            c=stack20(u,carrier[0],eye,ray,end,e,c,xy,blast);
        c=expulsion10(u,eye,ray,end,e,c,xy,blast);
    }
    for(uint j=0;j<u.counts.y;j++){
        Event10 e=events[16+j];
        bool field=deckPulse.get_width()==320u&&int(e.info.x+.25f)==20&&int(e.info.z+.25f)==4;
        c=front10(u,eye,ray,end,e,c,blast,field,&bend,&front);
        if(field&&e.a.w>0.f&&e.rgbGain.w>0.f){
            auto air=bayImpulse10::fog(deckPulse,blast,c,eye,ray,end,u.camera.r_focal.xyz,u.camera.u_x.xyz,u.camera.d_y.xyz,
                u.camera.r_focal.w,float(u.dim.x),u.sun.d_power.xyz,e.a.xyz+float3(-4.f,.89f,3.f),e.b.w,e.rgbGain.w,u.randoms.z+.5f);
            bend+=float2(air.x,air.y);front=min(front,air.depth);c=air.tint;
        }
    }
    for(uint j=0;j<u.counts.z;j++)c=cannon10(eye,ray,end,events[48+j],c);
    for(uint j=0;j<u.counts.x;j++)c=flight10(u,eye,ray,end,events[j],c);
    return skid10(u.stamp.y,eye,ray,end,c,u.camera.r_focal.w);
}
