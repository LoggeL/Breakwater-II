#pragma once
#include "common.hpp"
namespace bay {
// Conservative triangle vs cell rasterisation. Test the triangle plane
// and all nine edge cross axes once the voxel AABBs overlap.
struct Surface {
    std::vector<B> fixed,solid,old;
    std::vector<V> motion;
    Surface():fixed(N),solid(N),old(N),motion(N){}
    void begin(bool useFixed){
        old.swap(solid);
        if(useFixed)solid=fixed;
        else std::fill(solid.begin(),solid.end(),0);
    }
    void triangle(V a,V b,V c,B kind,V vel){
        V low=vmin(a,vmin(b,c)),high=vmax(a,vmax(b,c));
        if(high.x<0||low.x>=X||high.y<0||low.y>=Y||high.z<0||low.z>=Z)return;
        int i0=max(0,int(low.x)),i1=min(X-1,int(high.x));
        int j0=max(0,int(low.y)),j1=min(Y-1,int(high.y));
        int k0=max(0,int(low.z)),k1=min(Z-1,int(high.z));
        if(i0==i1&&j0==j1&&k0==k1){int i=cell(i0,j0,k0);solid[i]=kind;motion[i]=vel;return;}
        V ca=c-a,ba=b-a;
        V normal=cross(ba,ca);
        if(dot(normal,normal)<1.e-16f)return;
        struct Slab { V axis; float near,far; } slabs[10];
        auto axes=[&](int i,V v){
            float q=dot(v,ba),r=dot(v,ca);
            float pad=.50003f*(std::abs(v.x)+std::abs(v.y)+std::abs(v.z));
            slabs[i]={v,min(0.f,min(q,r))-pad,max(0.f,max(q,r))+pad};
        };
        axes(0,normal);
        V edges[3]={ba,ca,c-b};
        for(int i=0;i<3;i++){
            V v=edges[i];
            axes(i*3+1,{0,v.z,-v.y});
            axes(i*3+2,{-v.z,0,v.x});
            axes(i*3+3,{v.y,-v.x,0});
        }
        for(int k=k0;k<=k1;k++)for(int j=j0;j<=j1;j++)for(int i=i0;i<=i1;i++){
            B& voxel=solid[cell(i,j,k)];
            if(voxel==kind)continue;
            V p=V{i+.5f,j+.5f,k+.5f}-a;
            bool hit=true;
            for(const auto& s:slabs){
                float d=dot(s.axis,p);
                if(d<s.near||d>s.far){hit=false;break;}
            }
            if(hit){voxel=kind;motion[cell(i,j,k)]=vel;}
        }
    }
    void stamp(const V* world,int nv,const U* index,int count,B kind,const V* move){
        std::vector<V> grid(nv);
        for(int i=0;i<nv;i++)grid[i]=(world[i]-lo)*(1.f/H);
        for(int j=0;j<count;j++){
            const U *p=index+3*j;
            V vel=move?clip((move[p[0]]+move[p[1]]+move[p[2]])*(1.f/3.f),66.f):V{};
            triangle(grid[p[0]],grid[p[1]],grid[p[2]],kind,vel);
        }
    }
};
}
