// =============================================================================
// DXMT-iOS Metal 4 & MetalFX Backend (src/dxmt/dxmt_metal4_backend.mm)
// Target: iPhone 14 Pro (Apple A16 Bionic, MTLGPUFamilyApple8, iOS 17 -> 26+)
// - Uses MTL4CommandQueue / MTL4ArgumentTable when @available(iOS 26.0, *)
// - Enables MetalFX Spatial Upscaling (75%/65%/60% -> native ProMotion res)
// - Enforces Apple8 capability cap (disables HW Ray Tracing & Apple9+ features)
// =============================================================================

#import <Availability.h>
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#include <cstdint>

#if defined(__IPHONE_OS_VERSION_MAX_ALLOWED) && __IPHONE_OS_VERSION_MAX_ALLOWED >= 260000
#define MAFIA_HAS_METAL4_SDK 1
#else
#define MAFIA_HAS_METAL4_SDK 0
#endif

namespace dxmt_ios {

struct DeviceCaps {
    bool supports_apple8;
    bool supports_metal4;
    bool hardware_raytracing_enabled;
    bool apple9_features_enabled;
    bool metalfx_spatial_enabled;
};

struct Metal4BackendContext {
    id<MTLDevice>           device;
    id<MTLCommandQueue>     legacy_queue;
#if MAFIA_HAS_METAL4_SDK
    id<MTL4CommandQueue>    mtl4_queue API_AVAILABLE(ios(26.0));
    id<MTL4ArgumentTable>   mtl4_arg_table API_AVAILABLE(ios(26.0));
#endif
    id<MTLFXSpatialScaler>  spatial_scaler;
    DeviceCaps              caps;
};

static Metal4BackendContext g_backend{};

DeviceCaps QueryApple8DeviceCaps(id<MTLDevice> device) {
    DeviceCaps caps{};
    if (!device) return caps;

    caps.supports_apple8 = [device supportsFamily:MTLGPUFamilyApple8];
    // Explicitly disable HW Ray Tracing & Apple9+ features for A16 Bionic (Apple8)
    caps.hardware_raytracing_enabled = false;
    caps.apple9_features_enabled     = false;

#if MAFIA_HAS_METAL4_SDK
    if (@available(iOS 26.0, *)) {
        caps.supports_metal4 = true;
    } else {
        caps.supports_metal4 = false;
    }
#else
    caps.supports_metal4 = false;
#endif

    caps.metalfx_spatial_enabled = [MTLFXSpatialScalerDescriptor supportsDevice:device];
    return caps;
}

bool InitMetal4Backend(id<MTLDevice> device) {
    if (!device) return false;

    g_backend.device = device;
    g_backend.caps   = QueryApple8DeviceCaps(device);

#if MAFIA_HAS_METAL4_SDK
    if (@available(iOS 26.0, *)) {
        g_backend.mtl4_queue = [device newMTL4CommandQueue];
        MTL4ArgumentTableDescriptor* table_desc = [[MTL4ArgumentTableDescriptor alloc] init];
        table_desc.maxBufferBindCount  = 31;
        table_desc.maxTextureBindCount = 31;
        table_desc.maxSamplerStateBindCount = 16;
        NSError* err = nil;
        g_backend.mtl4_arg_table = [device newArgumentTableWithDescriptor:table_desc error:&err];
        if (!g_backend.mtl4_queue) {
            g_backend.legacy_queue = [device newCommandQueue];
        }
    } else {
        g_backend.legacy_queue = [device newCommandQueue];
    }
#else
    g_backend.legacy_queue = [device newCommandQueue];
#endif

    return (g_backend.legacy_queue != nil) || (g_backend.caps.supports_metal4);
}

bool ConfigureMetalFXSpatialUpscaler(
    NSUInteger input_width,
    NSUInteger input_height,
    NSUInteger output_width,
    NSUInteger output_height,
    MTLPixelFormat color_format)
{
    if (!g_backend.device || !g_backend.caps.metalfx_spatial_enabled) {
        return false;
    }

    MTLFXSpatialScalerDescriptor* desc = [[MTLFXSpatialScalerDescriptor alloc] init];
    desc.inputWidth         = input_width;
    desc.inputHeight        = input_height;
    desc.outputWidth        = output_width;
    desc.outputHeight       = output_height;
    desc.colorTextureFormat = color_format;
    desc.outputTextureFormat = color_format;
    desc.colorProcessingMode = MTLFXSpatialScalerColorProcessingModePerceptual;

    g_backend.spatial_scaler = [desc newSpatialScalerWithDevice:g_backend.device];
    return g_backend.spatial_scaler != nil;
}

} // namespace dxmt_ios
