#pragma once
#include "transport.hpp"
namespace bay {
// A CPU instrument only. No scene colour or production shader is used.
// Integrate the suggested optical depth on the two recorded axes.
struct TestRays {
    std::vector<float> p,d;
    TestRays(const B* a,const B* b,float w):p(NC),d(NC){
        for(int i=0;i<NC;i++){
            int j=i*2;
            p[i]=(a[j]+w*(float(b[j])-a[j])-128.f)/127.f;
            d[i]=(a[j+1]+w*(float(b[j+1])-a[j+1]))/255.f;
        }
    }
    void integrate(const Surface& mesh,const float* rot,const float* camera,float age,int width,int height,
                   float* dest,bool vary)const{
        V eye{camera[0],camera[1],camera[2]};
        V gaze=unit({camera[9],camera[10],camera[11]});
        V right=unit(cross(gaze,{camera[6],camera[7],camera[8]}));
        V up=unit(cross(right,gaze));
        V dir=unit(V{-.942f,.056f,-.276f}*V{1.f,.863f,.822f});
        float ramp=smooth(.050f,.087f,age)*(1.f-smooth(.323f,.431f,age));
        float haze=smooth(.050f,.081f,age)*(1.f-smooth(.358f,.445f,age));
        auto local=[&](V x){
            V t;
            for(int j=0;j<3;j++){
                const float* r=rot+4*j;
                t[j]=r[0]*x.x+r[1]*x.y+r[2]*x.z+r[3];
            }
            return t;
        };
        parallel(0,height,[&](int a,int b){
            for(int y=a;y<b;y++)for(int x=0;x<width;x++){
                float sx=(x+.5f)*1920.f/width-960.f-camera[13];
                float sy=408.f+camera[14]-(y+.5f)*816.f/height;
                V ray=unit(gaze*camera[12]+right*sx+up*sy);
                float t0=0.f,t1=500.f;
                const V upper{3.f,34.f,7.25f};
                for(int k=0;k<3;k++){
                    float a=(outlo[k]-eye[k])/ray[k],b=(upper[k]-eye[k])/ray[k];
                    t0=max(t0,min(a,b));t1=min(t1,max(a,b));
                }
                V org=local(eye),axis=local(eye+ray)-org;
                float air=0.f,dust=0.f,solid=0.f,skin=0.f;
                // Locate surfaces at half a fine voxel. Optical probes
                // use a full fine voxel pitch up to that first surface.
                for(float t=t0+.0625f;t<t1;t+=.125f){
                    int j=Transport::at(org+axis*t);
                    if(j>=0&&mesh.solid[j]){solid=mesh.solid[j];t1=t;break;}
                }
                for(float t=t0+.125f;t<t1;t+=.25f){
                    V q=eye+ray*t;
                    V g=(q-outlo)*2.f-V{.5f,.5f,.5f};
                    g=vmin(vmax(g,{0,0,0}),{W-1.001f,D-1.001f,L-1.001f});
                    float pressure=Transport::filter(p,g);
                    float dustLoad=Transport::filter(d,g);
                    float wet=smooth(.076f,.331f,-pressure);
                    if(pressure<-.04f&&vary){
                        V normal=unit(q*V{1.f,.863f,.822f});
                        float drive=dot(normal,dir);
                        float clump=.67f*coherent(q*.41f,313u)+.33f*coherent(q*1.41f,973u);
                        float moist=smooth(.253f,.748f,clump);
                        float core=smooth(.412f,.878f,drive);
                        float threshold=.041f+.171f*(1.f-moist)+.055f*(1.f-core);
                        float dry=1.f-.67f*smooth(.35f,.86f,normal.y);
                        wet=smooth(threshold,threshold+.193f,-pressure)*(.2f+.886f*moist)*(.143f+1.191f*core)*dry;
                    }
                    air+=.25f*.047f*ramp*wet;
                    dust+=.25f*.098f*haze*dustLoad;
                    skin+=.25f*max(0.f,pressure);
                }
                auto v=dest+4*(x+y*width);
                v[0]=1.f-std::exp(-air);v[1]=1.f-std::exp(-dust);v[2]=solid;v[3]=skin;
            }
        });
    }
};
}
