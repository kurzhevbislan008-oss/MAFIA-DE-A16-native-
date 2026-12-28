// =============================================================================
// Win32 CRT / Memory / Heap HLE Runtime (src/hle/win32_crt.cpp)
// Provides HeapCreate, HeapAlloc, HeapFree, VirtualProtect & SEH hooks on iOS.
// =============================================================================

#include <cstddef>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <sys/mman.h>
#include <unistd.h>

#if defined(__x86_64__)
#define HLE_MS_ABI __attribute__((ms_abi))
#else
#define HLE_MS_ABI
#endif

namespace {

constexpr uint32_t HEAP_ZERO_MEMORY       = 0x00000008u;
constexpr uint32_t PAGE_NOACCESS          = 0x01u;
constexpr uint32_t PAGE_READONLY          = 0x02u;
constexpr uint32_t PAGE_READWRITE         = 0x04u;
constexpr uint32_t PAGE_EXECUTE_READ      = 0x20u;
constexpr uint32_t PAGE_EXECUTE_READWRITE = 0x40u;

struct HleHeapHandle {
    uint32_t flags;
    size_t   initial_size;
};

HleHeapHandle g_process_heap{0, 0};

} // namespace

extern "C" {

void* HLE_MS_ABI hle_GetProcessHeap() {
    return &g_process_heap;
}

void* HLE_MS_ABI hle_HeapCreate(uint32_t flOptions, size_t dwInitialSize, size_t /*dwMaximumSize*/) {
    auto* h = new HleHeapHandle{flOptions, dwInitialSize};
    return h;
}

int32_t HLE_MS_ABI hle_HeapDestroy(void* hHeap) {
    if (!hHeap || hHeap == &g_process_heap) return 0;
    delete static_cast<HleHeapHandle*>(hHeap);
    return 1;
}

void* HLE_MS_ABI hle_HeapAlloc(void* /*hHeap*/, uint32_t dwFlags, size_t dwBytes) {
    size_t alloc_size = dwBytes > 0 ? dwBytes : 16;
    void* ptr = std::malloc(alloc_size);
    if (ptr && (dwFlags & HEAP_ZERO_MEMORY)) {
        std::memset(ptr, 0, alloc_size);
    }
    return ptr;
}

int32_t HLE_MS_ABI hle_HeapFree(void* /*hHeap*/, uint32_t /*dwFlags*/, void* lpMem) {
    if (lpMem) {
        std::free(lpMem);
    }
    return 1;
}

int32_t HLE_MS_ABI hle_VirtualProtect(
    void* lpAddress, size_t dwSize, uint32_t flNewProtect, uint32_t* lpflOldProtect)
{
    if (!lpAddress || dwSize == 0) return 0;
    if (lpflOldProtect) *lpflOldProtect = PAGE_READWRITE;

    int prot = PROT_READ | PROT_WRITE;
    if (flNewProtect == PAGE_NOACCESS) {
        prot = PROT_NONE;
    } else if (flNewProtect == PAGE_READONLY) {
        prot = PROT_READ;
    } else if (flNewProtect == PAGE_EXECUTE_READ) {
        prot = PROT_READ | PROT_EXEC;
    } else if (flNewProtect == PAGE_EXECUTE_READWRITE) {
        // W^X safety on iOS without JIT entitlement
        prot = PROT_READ | PROT_WRITE;
    }

    size_t page_size = static_cast<size_t>(sysconf(_SC_PAGESIZE));
    uintptr_t start = reinterpret_cast<uintptr_t>(lpAddress) & ~(page_size - 1);
    size_t aligned_len = (reinterpret_cast<uintptr_t>(lpAddress) + dwSize) - start;
    return mprotect(reinterpret_cast<void*>(start), aligned_len, prot) == 0 ? 1 : 0;
}

// x64 SEH unwind stub bridged to libunwind on ARM64 Darwin
void HLE_MS_ABI hle_RtlUnwindEx(void*, void*, void*, void*, void*, void*) {
    // Unwind tables are handled natively by LLVM/libunwind on arm64-apple-ios
}

} // extern "C"
