#pragma once
#include "MetalObjects10.hpp"
#import <Metal/Metal.h>
#include <stdexcept>
#include <string>

// Bake once on the render queue before the first battle image. The scratch
// grids live until that command buffer completes. After that, every age is
// independent of CPU playback order and the entire state is one 3D texture.
class Billow10 {
    static constexpr unsigned side=64, ages=95, substeps=2, relaxations=4;
    struct Clock {unsigned mode,frame;float time,dt;};
    using Pipe=id<MTLComputePipelineState>;
    using Tex=id<MTLTexture>;
    id<MTLDevice> device_;
    Pipe start_, advect_, curl_, relax_, project_, expose_;
    Tex atlas_;
    bool baked_=false;

    static Pipe pipeline(id<MTLDevice> d,id<MTLLibrary> lib,NSString *name){
        id<MTLFunction> k=[lib newFunctionWithName:name];
        if(!k)throw std::runtime_error(std::string("Billow10 missing kernel ")+name.UTF8String);
        NSError *err=nil;
        Pipe p=[d newComputePipelineStateWithFunction:k error:&err];
        if(!p)throw std::runtime_error(std::string("Billow10: ")+err.localizedDescription.UTF8String);
        return p;
    }
    Tex texture(MTLPixelFormat fmt,NSString *label,bool cache=false){
        MTLTextureDescriptor *desc=[[MTLTextureDescriptor alloc] init];
        desc.textureType=MTLTextureType3D;
        desc.pixelFormat=fmt;
        desc.width=cache?8*side:side;
        desc.height=cache?4*side:side;
        desc.depth=cache?6*side:side;
        desc.storageMode=MTLStorageModePrivate;
        desc.usage=MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite;
        Tex tex=[device_ newTextureWithDescriptor:desc];
        if(!tex)throw std::runtime_error(std::string("Billow10 cannot allocate ")+label.UTF8String);
        tex.label=label;
        return tex;
    }
public:
    Billow10(id<MTLDevice> d,id<MTLLibrary> lib,MetalObjects10* programs=nullptr):device_(d){
        if(!d||!lib)throw std::invalid_argument("Billow10 requires a Metal device and library");
        start_=programs?programs->kernel(@"billow10Start"):pipeline(d,lib,@"billow10Start");
        advect_=programs?programs->kernel(@"billow10Advect"):pipeline(d,lib,@"billow10Advect");
        curl_=programs?programs->kernel(@"billow10Curl"):pipeline(d,lib,@"billow10Curl");
        relax_=programs?programs->kernel(@"billow10Relax"):pipeline(d,lib,@"billow10Relax");
        project_=programs?programs->kernel(@"billow10Project"):pipeline(d,lib,@"billow10Project");
        expose_=programs?programs->kernel(@"billow10Expose"):pipeline(d,lib,@"billow10Expose");
        atlas_=texture(MTLPixelFormatRGBA8Unorm,@"Impact history",true);
    }
    Billow10(const Billow10&)=delete;
    Billow10& operator=(const Billow10&)=delete;
    Tex field() const {return atlas_;}
    void bake(id<MTLCommandBuffer> cb){
        if(baked_)return;
        if(!cb||!cb.retainedReferences)throw std::invalid_argument("Billow10 needs a retaining command buffer");
        Tex v0=texture(MTLPixelFormatRGBA16Float,@"Billow velocity");
        Tex s0=texture(MTLPixelFormatRGBA16Float,@"Billow tracers");
        Tex v1=texture(MTLPixelFormatRGBA16Float,@"Billow flow prediction");
        Tex s1=texture(MTLPixelFormatRGBA16Float,@"Billow gas prediction");
        Tex rot=texture(MTLPixelFormatRGBA16Float,@"Billow curl and divergence");
        Tex p0=texture(MTLPixelFormatR16Float,@"Billow pressure A");
        Tex p1=texture(MTLPixelFormatR16Float,@"Billow pressure B");
        id<MTLComputeCommandEncoder> e=[cb computeCommandEncoder];
        if(!e)throw std::runtime_error("Billow10 cannot start bake");
        e.label=@"Bake two event histories";
        const MTLSize grid=MTLSizeMake(side,side,side),block=MTLSizeMake(8,8,4);
        const MTLSize image=MTLSizeMake(side,side,1),tile=MTLSizeMake(8,8,1);
        auto dispatch=[&](Pipe k,Tex a,Tex b,Tex c,Tex d=nil,Tex f=nil,Tex g=nil){
            [e setComputePipelineState:k];
            [e setTexture:a atIndex:0];[e setTexture:b atIndex:1];[e setTexture:c atIndex:2];
            if(d)[e setTexture:d atIndex:3];
            if(f)[e setTexture:f atIndex:4];
            if(g)[e setTexture:g atIndex:5];
            if(k==expose_)[e dispatchThreads:image threadsPerThreadgroup:tile];
            else [e dispatchThreads:grid threadsPerThreadgroup:block];
            [e memoryBarrierWithScope:MTLBarrierScopeTextures];
        };
        constexpr float dt=1.f/float((ages-1)*substeps);
        for(unsigned mode=0;mode<2;mode++){
            Clock t{mode,0,0.f,dt};
            [e setBytes:&t length:sizeof(t) atIndex:0];
            dispatch(start_,v0,s0,p0,atlas_);
            for(unsigned tick=0;tick<=(ages-1)*substeps;tick++){
                t.frame=tick/substeps;
                t.time=float(tick)*dt;
                [e setBytes:&t length:sizeof(t) atIndex:0];
                dispatch(advect_,v0,s0,v1,s1);
                dispatch(curl_,v1,rot,s0);
                for(unsigned j=0;j<relaxations;++j)dispatch(relax_,j%2?p1:p0,rot,j%2?p0:p1);
                dispatch(project_,v1,s1,relaxations%2?p1:p0,rot,v0,s0);
                if(tick%substeps==0)dispatch(expose_,v0,s0,atlas_);
            }
        }
        [e endEncoding];
        baked_=true;
    }
};
