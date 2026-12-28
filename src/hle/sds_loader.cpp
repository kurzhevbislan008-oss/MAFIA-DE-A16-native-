// =============================================================================
// Illusion Engine .sds Archive Parser & Oodle/ooz Loader (src/hle/sds_loader.cpp)
// Reads .sds archives from iOS GameData and decompresses chunks via ooz.
// =============================================================================

#include <cstdint>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>

extern "C" {
    int64_t Kraken_Decompress(const uint8_t* src, size_t src_len,
                              uint8_t* dst, size_t dst_len);
    void    MafiaLog_Write(const char* tag, const char* message);
}

namespace hle {

struct SDSHeader {
    char     magic[4];            // "SDS\0"
    uint32_t version;
    uint32_t platform;
    uint32_t header_checksum;
    uint32_t resource_type_offset;
    uint32_t block_table_offset;
};

struct SDSChunkInfo {
    uint32_t compressed_size;
    uint32_t raw_size;
    uint64_t file_offset;
};

class SDSArchive {
public:
    bool Open(const std::string& path) {
        std::ifstream ifs(path, std::ios::binary);
        if (!ifs.is_open()) {
            MafiaLog_Write("SDS", ("Failed to open archive: " + path).c_str());
            return false;
        }

        SDSHeader hdr{};
        ifs.read(reinterpret_cast<char*>(&hdr), sizeof(hdr));
        if (!ifs || std::memcmp(hdr.magic, "SDS\0", 4) != 0) {
            MafiaLog_Write("SDS", ("Invalid SDS magic: " + path).c_str());
            return false;
        }

        path_ = path;
        version_ = hdr.version;
        block_table_offset_ = hdr.block_table_offset;
        MafiaLog_Write("SDS", ("Opened SDS archive: " + path).c_str());
        return true;
    }

    bool DecompressChunk(uint64_t file_offset,
                         uint32_t comp_size,
                         uint32_t raw_size,
                         std::vector<uint8_t>& out_buffer) const
    {
        std::ifstream ifs(path_, std::ios::binary);
        if (!ifs.is_open()) return false;

        ifs.seekg(static_cast<std::streamoff>(file_offset), std::ios::beg);
        std::vector<uint8_t> comp(comp_size);
        ifs.read(reinterpret_cast<char*>(comp.data()), comp_size);
        if (!ifs) return false;

        if (comp_size == raw_size) {
            out_buffer = std::move(comp);
            return true;
        }

        out_buffer.resize(raw_size);
        int64_t decoded = Kraken_Decompress(comp.data(), comp_size,
                                            out_buffer.data(), raw_size);
        if (decoded != static_cast<int64_t>(raw_size)) {
            MafiaLog_Write("SDS", "Kraken_Decompress returned mismatched size");
            return false;
        }
        return true;
    }

    uint32_t version() const { return version_; }
    uint32_t block_table_offset() const { return block_table_offset_; }

private:
    std::string path_;
    uint32_t    version_ = 0;
    uint32_t    block_table_offset_ = 0;
};

} // namespace hle
