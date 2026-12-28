// =============================================================================
// DXMT-iOS Shader Pipeline Binary Archive (src/dxmt/dxmt_shader_archive.mm)
// Target: iPhone 14 Pro (Apple A16 Bionic, Metal 3/4)
// Uses 3Shain/dxmt native dxbc -> AIR/Metal pipeline with NO macOS AppKit.
// Persists compiled pipelines into Documents/ShaderCache/ via MTLBinaryArchive.
// =============================================================================

#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <string>

#define DXMT_IOS_NO_APPKIT 1

extern "C" void MafiaLog_Write(const char* tag, const char* message);

namespace dxmt_ios {

static id<MTLBinaryArchive> g_binary_archive = nil;
static NSURL*               g_archive_url    = nil;

NSURL* GetShaderCacheArchiveURL() {
    NSFileManager* fm = [NSFileManager defaultManager];
    NSURL* docs = [[fm URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask] firstObject];
    NSURL* dir  = [docs URLByAppendingPathComponent:@"ShaderCache" isDirectory:YES];
    [fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return [dir URLByAppendingPathComponent:@"mafia_de_a16.metallibarchive"];
}

bool InitBinaryShaderArchive(id<MTLDevice> device) {
    if (!device) return false;
    g_archive_url = GetShaderCacheArchiveURL();

    MTLBinaryArchiveDescriptor* desc = [[MTLBinaryArchiveDescriptor alloc] init];
    if ([[NSFileManager defaultManager] fileExistsAtPath:g_archive_url.path]) {
        desc.url = g_archive_url;
    }

    NSError* err = nil;
    g_binary_archive = [device newBinaryArchiveWithDescriptor:desc error:&err];
    if (!g_binary_archive) {
        MafiaLog_Write("DXMT", err ? [[err localizedDescription] UTF8String] : "Failed to init MTLBinaryArchive");
        return false;
    }
    MafiaLog_Write("DXMT", "MTLBinaryArchive ready in Documents/ShaderCache/");
    return true;
}

bool FlushBinaryShaderArchive() {
    if (!g_binary_archive || !g_archive_url) return false;
    NSError* err = nil;
    BOOL ok = [g_binary_archive serializeToURL:g_archive_url error:&err];
    if (!ok) {
        MafiaLog_Write("DXMT", err ? [[err localizedDescription] UTF8String] : "Failed to serialize MTLBinaryArchive");
    }
    return ok == YES;
}

} // namespace dxmt_ios
