// =============================================================================
// Mafia: Definitive Edition — Unbuffered File Logger (src/hle/logger.cpp)
// Writes boot/HLE/Metal diagnostics directly to Documents/boot_log.txt
// with immediate fflush() for inspection in the iOS Files app / LiveContainer.
// =============================================================================

#include <cstdarg>
#include <cstdio>
#include <ctime>
#include <mutex>
#include <string>

namespace {

std::mutex  g_log_mutex;
FILE*       g_log_file = nullptr;
std::string g_log_path;

void WriteTimestamp(FILE* fp) {
    std::time_t now = std::time(nullptr);
    std::tm tm_buf{};
    localtime_r(&now, &tm_buf);
    std::fprintf(fp, "[%02d:%02d:%02d] ", tm_buf.tm_hour, tm_buf.tm_min, tm_buf.tm_sec);
}

} // namespace

extern "C" void MafiaLog_Init(const char* absolute_log_path) {
    std::lock_guard<std::mutex> lock(g_log_mutex);
    if (g_log_file) {
        std::fclose(g_log_file);
        g_log_file = nullptr;
    }
    if (!absolute_log_path || absolute_log_path[0] == '\0') {
        return;
    }
    g_log_path = absolute_log_path;
    g_log_file = std::fopen(g_log_path.c_str(), "a");
    if (g_log_file) {
        WriteTimestamp(g_log_file);
        std::fprintf(g_log_file, "[BOOT] Logger initialized: %s\n", g_log_path.c_str());
        std::fflush(g_log_file);
    }
}

extern "C" void MafiaLog_Write(const char* tag, const char* message) {
    std::lock_guard<std::mutex> lock(g_log_mutex);
    const char* t = tag ? tag : "INFO";
    const char* m = message ? message : "";
    std::fprintf(stderr, "[%s] %s\n", t, m);
    if (g_log_file) {
        WriteTimestamp(g_log_file);
        std::fprintf(g_log_file, "[%s] %s\n", t, m);
        std::fflush(g_log_file);
    }
}

extern "C" void MafiaLog_Close() {
    std::lock_guard<std::mutex> lock(g_log_mutex);
    if (g_log_file) {
        std::fflush(g_log_file);
        std::fclose(g_log_file);
        g_log_file = nullptr;
    }
}
