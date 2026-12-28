// =============================================================================
// DXMT-iOS Jetsam Memory Pool & LRU Cache (src/dxmt/dxmt_memory_pool.mm)
// Target: iPhone 14 Pro (Apple A16 Bionic, 6 GB RAM, ~3.6 GB Jetsam limit)
// Enforces a 1.8 GB VRAM/buffer pool cap and purges unused resources on warning.
// =============================================================================

#import <Metal/Metal.h>
#include <algorithm>
#include <cstdint>
#include <mutex>
#include <vector>

namespace dxmt_ios {

static constexpr uint64_t kMaxPoolBudgetBytes = 1800ULL * 1024ULL * 1024ULL; // 1.8 GB

struct PoolEntry {
    id<MTLResource> resource;
    uint64_t        size_bytes;
    uint64_t        last_used_frame;
    bool            in_use;
};

static std::mutex             g_pool_mutex;
static std::vector<PoolEntry> g_pool_entries;
static uint64_t               g_pool_used_bytes = 0;

void RegisterPoolResource(id<MTLResource> resource, uint64_t size_bytes, uint64_t frame_index) {
    if (!resource) return;
    std::lock_guard<std::mutex> lock(g_pool_mutex);
    g_pool_entries.push_back({resource, size_bytes, frame_index, true});
    g_pool_used_bytes += size_bytes;

    // Evict oldest unused entries if pool exceeds 1.8 GB cap
    if (g_pool_used_bytes > kMaxPoolBudgetBytes) {
        std::sort(g_pool_entries.begin(), g_pool_entries.end(),
                  [](const PoolEntry& a, const PoolEntry& b) {
                      if (a.in_use != b.in_use) return !a.in_use;
                      return a.last_used_frame < b.last_used_frame;
                  });
        auto it = g_pool_entries.begin();
        while (it != g_pool_entries.end() && g_pool_used_bytes > kMaxPoolBudgetBytes && !it->in_use) {
            g_pool_used_bytes = (g_pool_used_bytes >= it->size_bytes) ? (g_pool_used_bytes - it->size_bytes) : 0;
            it = g_pool_entries.erase(it);
        }
    }
}

} // namespace dxmt_ios

extern "C" uint64_t DXMT_PurgeUnusedResources() {
    std::lock_guard<std::mutex> lock(dxmt_ios::g_pool_mutex);
    uint64_t freed = 0;
    auto it = dxmt_ios::g_pool_entries.begin();
    while (it != dxmt_ios::g_pool_entries.end()) {
        if (!it->in_use) {
            freed += it->size_bytes;
            dxmt_ios::g_pool_used_bytes = (dxmt_ios::g_pool_used_bytes >= it->size_bytes)
                                              ? (dxmt_ios::g_pool_used_bytes - it->size_bytes)
                                              : 0;
            it = dxmt_ios::g_pool_entries.erase(it);
        } else {
            ++it;
        }
    }
    return freed;
}

extern "C" uint64_t DXMT_GetPoolUsedBytes() {
    std::lock_guard<std::mutex> lock(dxmt_ios::g_pool_mutex);
    return dxmt_ios::g_pool_used_bytes;
}
