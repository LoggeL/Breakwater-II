#pragma once
#import <Metal/Metal.h>
#include <mutex>
#include <stdexcept>
#include <string>

// This object belongs to one exact library on one GPU. Pipeline state is
// immutable. Render targets, time, textures and particles are never shared.
class MetalObjects10 {
    std::mutex guard_;
    id<MTLLibrary> lib_;
    NSMutableDictionary<NSString *,id<MTLComputePipelineState>> *kernels_;
    NSMutableDictionary<NSString *,id<MTLRenderPipelineState>> *passes_;
    static std::runtime_error failed(NSString *name,NSError *error) {
        NSString *s=error.localizedDescription?:@"Cannot create Metal pipeline";
        return std::runtime_error(std::string(name.UTF8String)+": "+s.UTF8String);
    }
public:
    explicit MetalObjects10(id<MTLLibrary> lib):lib_(lib),kernels_([NSMutableDictionary new]),passes_([NSMutableDictionary new]) {}
    id<MTLComputePipelineState> kernel(NSString *name){
        std::lock_guard<std::mutex> lock(guard_);
        auto hit=kernels_[name];if(hit)return hit;
        id<MTLFunction> fn=[lib_ newFunctionWithName:name];
        if(!fn)throw failed(name,nil);
        NSError *err=nil;
        id<MTLComputePipelineState> made=[lib_.device newComputePipelineStateWithFunction:fn error:&err];
        if(!made)throw failed(name,err);
        kernels_[name]=made;
        return made;
    }
    // A name denotes one complete fixed descriptor, including pixel format,
    // blends and shader entry points. None of the passes encode dimensions.
    id<MTLRenderPipelineState> pass(NSString *name,MTLRenderPipelineDescriptor *rp){
        std::lock_guard<std::mutex> lock(guard_);
        auto hit=passes_[name];if(hit)return hit;
        NSError *err=nil;
        id<MTLRenderPipelineState> made=[lib_.device newRenderPipelineStateWithDescriptor:rp error:&err];
        if(!made)throw failed(name,err);
        passes_[name]=made;
        return made;
    }
};

