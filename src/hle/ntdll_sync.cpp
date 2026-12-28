// =============================================================================
// NT/Win32 Synchronization Primitives HLE (src/hle/ntdll_sync.cpp)
// Implements SRWLock, ConditionVariableSRW, and WaitForMultipleObjects on POSIX.
// =============================================================================

#include <cerrno>
#include <cstdint>
#include <ctime>
#include <pthread.h>

#if defined(__x86_64__)
#define HLE_MS_ABI __attribute__((ms_abi))
#else
#define HLE_MS_ABI
#endif

namespace {

struct HleSRWLock {
    pthread_mutex_t mutex;
    bool            initialized;
};

struct HleConditionVariable {
    pthread_cond_t cond;
    bool           initialized;
};

void EnsureSRWInit(HleSRWLock* lock) {
    if (!lock->initialized) {
        pthread_mutex_init(&lock->mutex, nullptr);
        lock->initialized = true;
    }
}

void EnsureCondInit(HleConditionVariable* cv) {
    if (!cv->initialized) {
        pthread_cond_init(&cv->cond, nullptr);
        cv->initialized = true;
    }
}

} // namespace

extern "C" {

void HLE_MS_ABI hle_InitializeSRWLock(void* srw_lock) {
    if (!srw_lock) return;
    auto* lock = static_cast<HleSRWLock*>(srw_lock);
    pthread_mutex_init(&lock->mutex, nullptr);
    lock->initialized = true;
}

void HLE_MS_ABI hle_AcquireSRWLockExclusive(void* srw_lock) {
    if (!srw_lock) return;
    auto* lock = static_cast<HleSRWLock*>(srw_lock);
    EnsureSRWInit(lock);
    pthread_mutex_lock(&lock->mutex);
}

void HLE_MS_ABI hle_ReleaseSRWLockExclusive(void* srw_lock) {
    if (!srw_lock) return;
    auto* lock = static_cast<HleSRWLock*>(srw_lock);
    EnsureSRWInit(lock);
    pthread_mutex_unlock(&lock->mutex);
}

void HLE_MS_ABI hle_InitializeConditionVariable(void* cond_var) {
    if (!cond_var) return;
    auto* cv = static_cast<HleConditionVariable*>(cond_var);
    pthread_cond_init(&cv->cond, nullptr);
    cv->initialized = true;
}

int32_t HLE_MS_ABI hle_SleepConditionVariableSRW(
    void* cond_var, void* srw_lock, uint32_t dwMilliseconds, uint32_t /*Flags*/)
{
    if (!cond_var || !srw_lock) return 0;
    auto* cv = static_cast<HleConditionVariable*>(cond_var);
    auto* lock = static_cast<HleSRWLock*>(srw_lock);
    EnsureCondInit(cv);
    EnsureSRWInit(lock);

    if (dwMilliseconds == 0xFFFFFFFFu) {
        return pthread_cond_wait(&cv->cond, &lock->mutex) == 0 ? 1 : 0;
    }

    struct timespec ts{};
    clock_gettime(CLOCK_REALTIME, &ts);
    ts.tv_sec  += static_cast<time_t>(dwMilliseconds / 1000u);
    ts.tv_nsec += static_cast<long>((dwMilliseconds % 1000u) * 1000000L);
    if (ts.tv_nsec >= 1000000000L) {
        ts.tv_sec += 1;
        ts.tv_nsec -= 1000000000L;
    }
    int rc = pthread_cond_timedwait(&cv->cond, &lock->mutex, &ts);
    return (rc == 0) ? 1 : 0;
}

void HLE_MS_ABI hle_WakeConditionVariable(void* cond_var) {
    if (!cond_var) return;
    auto* cv = static_cast<HleConditionVariable*>(cond_var);
    EnsureCondInit(cv);
    pthread_cond_signal(&cv->cond);
}

void HLE_MS_ABI hle_WakeAllConditionVariable(void* cond_var) {
    if (!cond_var) return;
    auto* cv = static_cast<HleConditionVariable*>(cond_var);
    EnsureCondInit(cv);
    pthread_cond_broadcast(&cv->cond);
}

uint32_t HLE_MS_ABI hle_WaitForMultipleObjects(
    uint32_t nCount, const void* const* /*lpHandles*/, int32_t /*bWaitAll*/, uint32_t dwMilliseconds)
{
    if (nCount == 0) return 0xFFFFFFFFu; // WAIT_FAILED
    if (dwMilliseconds > 0 && dwMilliseconds < 0xFFFFFFFFu) {
        struct timespec ts{};
        ts.tv_sec  = static_cast<time_t>(dwMilliseconds / 1000u);
        ts.tv_nsec = static_cast<long>((dwMilliseconds % 1000u) * 1000000L);
        nanosleep(&ts, nullptr);
    }
    return 0u; // WAIT_OBJECT_0
}

} // extern "C"
