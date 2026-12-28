// =============================================================================
// DXMT-iOS Metal Sampler Translation (src/dxmt/dxmt_sampler_ios.mm)
// Target: iPhone 14 Pro (Apple A16 Bionic, Metal 3 TBDR)
// Forces trilinear mipmap filtering & 4x anisotropic filtering.
// =============================================================================

#import <Metal/Metal.h>
#include <cstdint>

namespace dxmt_ios {

static constexpr NSUInteger kA16MaxAnisotropy = 4;

MTLSamplerDescriptor* CreateOptimizedSamplerDescriptor(
    MTLSamplerMinMagFilter min_filter,
    MTLSamplerMinMagFilter mag_filter,
    MTLSamplerAddressMode  s_address,
    MTLSamplerAddressMode  t_address,
    MTLSamplerAddressMode  r_address,
    float                  lod_min_clamp,
    float                  lod_max_clamp)
{
    MTLSamplerDescriptor* desc = [[MTLSamplerDescriptor alloc] init];
    desc.minFilter    = min_filter;
    desc.magFilter    = mag_filter;
    // Force trilinear mipmap filtering across preserved ASTC mip chains
    desc.mipFilter    = MTLSamplerMipFilterLinear;
    // Balanced 4x anisotropy for sharp roads without overloading A16 GPU
    desc.maxAnisotropy = kA16MaxAnisotropy;
    desc.sAddressMode = s_address;
    desc.tAddressMode = t_address;
    desc.rAddressMode = r_address;
    desc.lodMinClamp  = lod_min_clamp;
    desc.lodMaxClamp  = lod_max_clamp;
    return desc;
}

id<MTLSamplerState> CreateOptimizedSamplerState(
    id<MTLDevice>          device,
    MTLSamplerMinMagFilter min_filter,
    MTLSamplerMinMagFilter mag_filter,
    MTLSamplerAddressMode  s_address,
    MTLSamplerAddressMode  t_address,
    MTLSamplerAddressMode  r_address,
    float                  lod_min_clamp,
    float                  lod_max_clamp)
{
    if (!device) {
        return nil;
    }
    MTLSamplerDescriptor* desc = CreateOptimizedSamplerDescriptor(
        min_filter, mag_filter, s_address, t_address, r_address,
        lod_min_clamp, lod_max_clamp);
    return [device newSamplerStateWithDescriptor:desc];
}

} // namespace dxmt_ios
