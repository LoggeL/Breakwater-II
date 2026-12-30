#pragma once
#include "MetalObjects10.hpp"
#import <Metal/Metal.h>
#include <cstdint>
#include <stdexcept>
#include <string>

// Objective-C++ / ARC. Encode update() before using field(). Commit the
// command buffers in order on one queue. No CPU/GPU synchronization or
// intermediate readbacks are needed while drawing.
class Plume10 {
    static constexpr int width=64, height=64, depth=160, packedDepth=196;
    static constexpr int warmSteps=192, perFrame=5, frequency=120, forwardWindow=30;
    id<MTLTexture> velocity_[2]{};
    id<MTLTexture> gas_[2]{};
    id<MTLComputePipelineState> reset_;
    id<MTLComputePipelineState> advance_;
    int lastFrame_=0;
    int current_=0;

    static id<MTLComputePipelineState> pipeline(id<MTLDevice> d,id<MTLLibrary> lib,NSString *name) {
        id<MTLFunction> func=[lib newFunctionWithName:name];
        if(!func) throw std::runtime_error(std::string("Plume10 missing Metal kernel ")+[name UTF8String]);
        NSError *error=nil;
        id<MTLComputePipelineState> p=[d newComputePipelineStateWithFunction:func error:&error];
        if(!p) throw std::runtime_error(std::string("Plume10 pipeline: ")+[[error localizedDescription] UTF8String]);
        return p;
    }
    static id<MTLTexture> volume(id<MTLDevice> d,NSUInteger slices,NSString *label) {
        MTLTextureDescriptor *desc=[[MTLTextureDescriptor alloc] init];
        desc.textureType=MTLTextureType3D;
        desc.pixelFormat=d.supports32BitFloatFiltering?MTLPixelFormatRGBA32Float:MTLPixelFormatRGBA16Float;
        desc.width=width;desc.height=height;desc.depth=slices;
        desc.storageMode=MTLStorageModePrivate;
        desc.usage=MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite;
        id<MTLTexture> t=[d newTextureWithDescriptor:desc];
        if(!t)throw std::runtime_error("Plume10 cannot allocate 3D textures");
        t.label=label;
        return t;
    }
public:
    Plume10(id<MTLDevice> device,id<MTLLibrary> library,MetalObjects10* programs=nullptr) {
        if(!device || !library)throw std::invalid_argument("Plume10 requires a device and library");
        reset_=programs?programs->kernel(@"plume10Reset"):pipeline(device,library,@"plume10Reset");
        advance_=programs?programs->kernel(@"plume10Advance"):pipeline(device,library,@"plume10Advance");
        for(int i=0;i<2;++i){
            velocity_[i]=volume(device,depth,@"Plume velocity and roll");
            gas_[i]=volume(device,packedDepth,@"Plume gas and phase");
        }
    }
    Plume10(const Plume10&)=delete;
    Plume10& operator=(const Plume10&)=delete;
    id<MTLTexture> field() const {return gas_[current_];}
    void update(id<MTLCommandBuffer> cb,int frame) {
        if(!cb || frame<1)throw std::invalid_argument("Plume10 expects a command buffer and a 1-based frame");
        if(frame==lastFrame_) return;
        id<MTLComputeCommandEncoder> e=[cb computeCommandEncoder];
        if(!e)throw std::runtime_error("Plume10 cannot begin compute encoder");
        e.label=@"Exhaust transport";
        const MTLSize group=MTLSizeMake(8,8,4);
        const MTLSize grid=MTLSizeMake(width,height,depth);
        const int64_t end=int64_t(frame-1)*perFrame;
        int64_t tick=int64_t(lastFrame_-1)*perFrame;
        const bool rewind=!lastFrame_ || frame<lastFrame_ || frame-lastFrame_>forwardWindow;
        if(rewind){
            current_=0;
            [e setComputePipelineState:reset_];
            [e setTexture:velocity_[0] atIndex:0];
            [e setTexture:gas_[0] atIndex:1];
            [e setTexture:gas_[1] atIndex:2];
            [e dispatchThreads:MTLSizeMake(width,height,packedDepth) threadsPerThreadgroup:group];
            [e memoryBarrierWithScope:MTLBarrierScopeTextures];
            // Reproduce the exact launch of short clips. For long jumps use
            // only the previous 1.6 s of inlet history, on the film clock.
            tick=(frame<=forwardWindow?0:end)-warmSteps;
        }
        [e setComputePipelineState:advance_];
        while(tick<end){
            const int next=1-current_;
            const float seconds=float(double(++tick)/frequency);
            [e setTexture:velocity_[current_] atIndex:0];
            [e setTexture:gas_[current_] atIndex:1];
            [e setTexture:velocity_[next] atIndex:2];
            [e setTexture:gas_[next] atIndex:3];
            [e setBytes:&seconds length:sizeof(seconds) atIndex:0];
            [e dispatchThreads:grid threadsPerThreadgroup:group];
            current_=next;
            if(tick<end)[e memoryBarrierWithScope:MTLBarrierScopeTextures];
        }
        [e endEncoding];
        lastFrame_=frame;
    }
};
