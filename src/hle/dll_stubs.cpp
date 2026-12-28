// =============================================================================
// Mafia: Definitive Edition — Native iOS ARM64 HLE Runtime (src/hle/dll_stubs.cpp)
// Target: iPhone 14 Pro (Apple A16 Bionic, ARM64, iOS 17/18)
// Standard: C++20
// =============================================================================

#include <algorithm>
#include <cctype>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <dirent.h>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <os/lock.h>
#include <pthread.h>
#include <string>
#include <string_view>
#include <sys/mman.h>
#include <sys/stat.h>

#if defined(__x86_64__)
#define HLE_MS_ABI __attribute__((ms_abi))
#else
#define HLE_MS_ABI
#endif

extern "C" {
    int64_t Kraken_Decompress(const uint8_t* src, size_t src_len,
                              uint8_t* dst, size_t dst_len);
    void* MafiaAVPlayer_Open(const char* mp4_path, uint32_t* out_width, uint32_t* out_height);
    int   MafiaAVPlayer_StepFrame(void* handle, uint32_t* out_frame_index);
    void  MafiaAVPlayer_Close(void* handle);
}

namespace hle {

static std::string g_gamedata_root;
static std::string g_saves_root;
static std::mutex  g_path_mutex;

static constexpr std::string_view kWindowsGamePrefixLower  = "f:/mafia definitive edition";
static constexpr std::string_view kWindowsCachePrefixLower = "f:/mafia_ios_gamedata";

void SetGameDataRoot(const char* absolute_ios_path) {
    std::lock_guard<std::mutex> lock(g_path_mutex);
    if (absolute_ios_path && absolute_ios_path[0] != '\0') {
        g_gamedata_root = absolute_ios_path;
        while (g_gamedata_root.size() > 1 && g_gamedata_root.back() == '/') {
            g_gamedata_root.pop_back();
        }
    }
}

void SetSavesRoot(const char* absolute_ios_path) {
    std::lock_guard<std::mutex> lock(g_path_mutex);
    if (absolute_ios_path && absolute_ios_path[0] != '\0') {
        g_saves_root = absolute_ios_path;
        while (g_saves_root.size() > 1 && g_saves_root.back() == '/') {
            g_saves_root.pop_back();
        }
        std::filesystem::create_directories(g_saves_root);
    }
}

static std::string ToLowerAscii(std::string_view s) {
    std::string out(s);
    std::transform(out.begin(), out.end(), out.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    return out;
}

static std::string ResolveCaseInsensitivePath(const std::string& base, const std::string& relative) {
    std::filesystem::path current(base);
    size_t pos = 0;
    while (pos < relative.size()) {
        size_t next = relative.find('/', pos);
        std::string segment = (next == std::string::npos) ? relative.substr(pos) : relative.substr(pos, next - pos);
        pos = (next == std::string::npos) ? relative.size() : next + 1;
        if (segment.empty() || segment == ".") continue;
        if (segment == "..") { current = current.parent_path(); continue; }
        std::filesystem::path candidate = current / segment;
        struct stat st{};
        if (stat(candidate.c_str(), &st) == 0) { current = candidate; continue; }
        std::string target_lower = ToLowerAscii(segment);
        DIR* dir = opendir(current.c_str());
        bool matched = false;
        if (dir) {
            while (struct dirent* ent = readdir(dir)) {
                if (ToLowerAscii(ent->d_name) == target_lower) {
                    current /= ent->d_name;
                    matched = true;
                    break;
                }
            }
            closedir(dir);
        }
        if (!matched) current /= segment;
    }
    return current.string();
}

std::string RedirectWindowsPath(const char* win_path) {
    if (!win_path || win_path[0] == '\0') return "";
    std::string normalized(win_path);
    std::replace(normalized.begin(), normalized.end(), '\\', '/');
    if (normalized.rfind("//?/", 0) == 0) normalized.erase(0, 4);
    std::string lower = ToLowerAscii(normalized);
    std::string base_root;
    {
        std::lock_guard<std::mutex> lock(g_path_mutex);
        base_root = g_gamedata_root;
    }
    if (lower.rfind(kWindowsGamePrefixLower, 0) == 0) normalized.erase(0, kWindowsGamePrefixLower.size());
    else if (lower.rfind(kWindowsCachePrefixLower, 0) == 0) normalized.erase(0, kWindowsCachePrefixLower.size());
    while (!normalized.empty() && normalized.front() == '/') normalized.erase(normalized.begin());
    return base_root.empty() ? normalized : ResolveCaseInsensitivePath(base_root, normalized);
}

extern "C" int64_t HLE_MS_ABI hle_OodleLZ_Decompress(
    const void* comp_buf, size_t comp_len, void* raw_buf, size_t raw_len,
    int, int, int, void*, size_t, void*, void*, void*, size_t, int)
{
    if (!comp_buf || !raw_buf || comp_len == 0 || raw_len == 0) return 0;
    return Kraken_Decompress(static_cast<const uint8_t*>(comp_buf), comp_len,
                             static_cast<uint8_t*>(raw_buf), raw_len);
}

extern "C" void* HLE_MS_ABI hle_BinkOpen(const char* name, uint32_t) {
    if (!name) return nullptr;
    std::string mp4 = RedirectWindowsPath(name);
    if (mp4.size() >= 4) mp4.replace(mp4.size() - 4, 4, ".mp4");
    uint32_t w = 1920, h = 1080;
    return MafiaAVPlayer_Open(mp4.c_str(), &w, &h);
}

extern "C" int32_t HLE_MS_ABI hle_BinkDoFrame(void* bink) {
    uint32_t idx = 0;
    return bink ? MafiaAVPlayer_StepFrame(bink, &idx) : 0;
}

extern "C" void HLE_MS_ABI hle_BinkClose(void* bink) {
    if (bink) MafiaAVPlayer_Close(bink);
}

extern "C" bool HLE_MS_ABI hle_SteamAPI_Init() { return true; }
extern "C" void HLE_MS_ABI hle_SteamAPI_RunCallbacks() {}
extern "C" int32_t HLE_MS_ABI hle_GFSDK_SSAO_CreateContext_D3D11(void*, void** out, const void*, uint32_t) {
    if (out) *out = nullptr;
    return -1;
}
extern "C" void* HLE_MS_ABI hle_agsInitialize(int, const void*, void** out, void*) {
    if (out) *out = nullptr;
    return nullptr;
}
extern "C" bool HLE_MS_ABI hle_LFX_Initialize() { return false; }
extern "C" void* HLE_MS_ABI hle_GraphicsInfo_Query(const char*) { return nullptr; }

// =============================================================================
// A16 Bionic QoS Thread Scheduling (P-cores vs E-cores)
// =============================================================================
extern "C" void HLE_SetCurrentThreadQoS(bool is_interactive) {
#if defined(__APPLE__)
    qos_class_t qos = is_interactive ? QOS_CLASS_USER_INTERACTIVE : QOS_CLASS_UTILITY;
    pthread_set_qos_class_self_np(qos, 0);
#else
    (void)is_interactive;
#endif
}

extern "C" int HLE_SpawnThreadWithQoS(void* (*entry)(void*), void* arg, bool is_interactive, pthread_t* out_tid) {
    pthread_attr_t attr;
    pthread_attr_init(&attr);
#if defined(__APPLE__)
    qos_class_t qos = is_interactive ? QOS_CLASS_USER_INTERACTIVE : QOS_CLASS_UTILITY;
    pthread_attr_set_qos_class_np(&attr, qos, 0);
#else
    (void)is_interactive;
#endif
    pthread_t tid{};
    int rc = pthread_create(&tid, &attr, entry, arg);
    pthread_attr_destroy(&attr);
    if (rc == 0 && out_tid) *out_tid = tid;
    return rc;
}

// =============================================================================
// Virtual XInput State (backed by ios/VirtualXInputOverlay.swift)
// =============================================================================
struct HleXInputGamepad {
    uint16_t wButtons;
    uint8_t  bLeftTrigger;
    uint8_t  bRightTrigger;
    int16_t  sThumbLX;
    int16_t  sThumbLY;
    int16_t  sThumbRX;
    int16_t  sThumbRY;
};

struct HleXInputState {
    uint32_t         dwPacketNumber;
    HleXInputGamepad Gamepad;
};

static std::mutex     g_xinput_mutex;
static HleXInputState g_xinput_state{};

extern "C" void MafiaInput_SetVirtualState(
    uint16_t buttons, uint8_t left_trigger, uint8_t right_trigger, int16_t thumb_lx, int16_t thumb_ly)
{
    std::lock_guard<std::mutex> lock(g_xinput_mutex);
    g_xinput_state.dwPacketNumber++;
    g_xinput_state.Gamepad.wButtons      = buttons;
    g_xinput_state.Gamepad.bLeftTrigger  = left_trigger;
    g_xinput_state.Gamepad.bRightTrigger = right_trigger;
    g_xinput_state.Gamepad.sThumbLX      = thumb_lx;
    g_xinput_state.Gamepad.sThumbLY      = thumb_ly;
}

extern "C" uint32_t HLE_MS_ABI hle_XInputGetState(uint32_t user_index, HleXInputState* out_state) {
    if (user_index != 0 || !out_state) return 1167u; // ERROR_DEVICE_NOT_CONNECTED
    std::lock_guard<std::mutex> lock(g_xinput_mutex);
    *out_state = g_xinput_state;
    return 0u; // ERROR_SUCCESS
}

extern "C" void MafiaInput_SetFullState(
    uint16_t buttons, uint8_t left_trigger, uint8_t right_trigger,
    int16_t thumb_lx, int16_t thumb_ly, int16_t thumb_rx, int16_t thumb_ry)
{
    std::lock_guard<std::mutex> lock(g_xinput_mutex);
    g_xinput_state.dwPacketNumber++;
    g_xinput_state.Gamepad.wButtons      = buttons;
    g_xinput_state.Gamepad.bLeftTrigger  = left_trigger;
    g_xinput_state.Gamepad.bRightTrigger = right_trigger;
    g_xinput_state.Gamepad.sThumbLX      = thumb_lx;
    g_xinput_state.Gamepad.sThumbLY      = thumb_ly;
    g_xinput_state.Gamepad.sThumbRX      = thumb_rx;
    g_xinput_state.Gamepad.sThumbRY      = thumb_ry;
}

extern "C" void MafiaHaptics_Trigger(uint16_t left_motor, uint16_t right_motor);

struct HleXInputVibration {
    uint16_t wLeftMotorSpeed;
    uint16_t wRightMotorSpeed;
};

extern "C" uint32_t HLE_MS_ABI hle_XInputSetState(uint32_t user_index, const HleXInputVibration* vibration) {
    if (user_index != 0 || !vibration) return 1167u;
    MafiaHaptics_Trigger(vibration->wLeftMotorSpeed, vibration->wRightMotorSpeed);
    return 0u;
}

// =============================================================================
// City Safe Mode (Open-world RAM savings preset for A16 Bionic < 2.8 GB)
// =============================================================================
static bool  g_city_safe_mode      = false;
static float g_traffic_density     = 1.0f;
static float g_pedestrian_density  = 1.0f;
static bool  g_ssr_enabled         = true;

extern "C" void MafiaEngine_SetCitySafeMode(bool enabled) {
    g_city_safe_mode     = enabled;
    g_traffic_density    = enabled ? 0.4f : 1.0f;
    g_pedestrian_density = enabled ? 0.4f : 1.0f;
    g_ssr_enabled        = !enabled;
}

} // namespace hle
