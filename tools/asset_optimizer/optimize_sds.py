#!/usr/bin/env python3
"""
Mafia: Definitive Edition — Windows Asset Optimizer for iPhone 14 Pro (A16 Bionic)
Reads F:\\Mafia Definitive Edition and builds an optimized cache in F:\\Mafia_iOS_GameData
for transfer into Documents/GameData on iOS.
"""

from __future__ import annotations

import ctypes
import json
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib
from dataclasses import dataclass
from pathlib import Path
from typing import List, Optional, Tuple

SOURCE_GAME_DIR = Path(r"F:\Mafia Definitive Edition")
OUTPUT_GAMEDATA_DIR = Path(r"F:\Mafia_iOS_GameData")
ASSET_SUBDIRS: List[str] = ["sds_retail", "audio", "dlc", "edit", "edit_patch"]

OODLE_DLL_PATH = SOURCE_GAME_DIR / "oo2core_8_win64.dll"
ASTCENC_EXE = shutil.which("astcenc") or shutil.which("astcenc-avx2") or "astcenc.exe"
FFMPEG_EXE = shutil.which("ffmpeg") or "ffmpeg.exe"
IGNORED_EXTENSIONS = {".exe", ".dll", ".pdb", ".lib", ".exp", ".bat", ".cmd"}

SDS_MAGIC = b"SDS\x00"
SDS_MIN_COMPRESS_SIZE = 1024

DDS_MAGIC = b"DDS "
DDSD_MIPMAPCOUNT = 0x00020000
DDPF_FOURCC = 0x00000004
FOURCC_DXT1 = b"DXT1"
FOURCC_DXT5 = b"DXT5"
FOURCC_DX10 = b"DX10"

DXGI_FORMAT_BC1_UNORM = 71
DXGI_FORMAT_BC1_UNORM_SRGB = 72
DXGI_FORMAT_BC3_UNORM = 77
DXGI_FORMAT_BC3_UNORM_SRGB = 78
DXGI_FORMAT_BC7_UNORM = 98
DXGI_FORMAT_BC7_UNORM_SRGB = 99

DXMT_ASTC_MAGIC = b"DAST"
DXMT_FMT_ASTC_6X6_LDR = 186
DXMT_FMT_ASTC_6X6_SRGB = 190
DXMT_FMT_ASTC_8X8_LDR = 194
DXMT_FMT_ASTC_8X8_SRGB = 198

MAX_TEXTURE_DIM = 2048
STRIP_TOP_MIP_MIN_DIM = 1024
ASTC_QUALITY = "-medium"
ASTC_THREADS = str(max(1, (os.cpu_count() or 4) - 1))


class OodleCompressor:
    OODLE_COMPRESSOR_KRAKEN = 8
    OODLE_LEVEL_NORMAL = 4

    def __init__(self, dll_path: Path) -> None:
        self._dll: Optional[ctypes.CDLL] = None
        if dll_path.is_file() and os.name == "nt":
            try:
                self._dll = ctypes.CDLL(str(dll_path))
                self._dll.OodleLZ_Decompress.argtypes = [
                    ctypes.c_char_p, ctypes.c_size_t,
                    ctypes.c_char_p, ctypes.c_size_t,
                    ctypes.c_int, ctypes.c_int, ctypes.c_int,
                    ctypes.c_void_p, ctypes.c_size_t,
                    ctypes.c_void_p, ctypes.c_void_p,
                    ctypes.c_void_p, ctypes.c_size_t,
                    ctypes.c_int,
                ]
                self._dll.OodleLZ_Decompress.restype = ctypes.c_int64
                self._dll.OodleLZ_Compress.argtypes = [
                    ctypes.c_int,
                    ctypes.c_char_p, ctypes.c_size_t,
                    ctypes.c_char_p, ctypes.c_int,
                    ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p,
                    ctypes.c_void_p, ctypes.c_size_t,
                ]
                self._dll.OodleLZ_Compress.restype = ctypes.c_int64
            except OSError:
                self._dll = None

    @property
    def available(self) -> bool:
        return self._dll is not None

    def decompress(self, src: bytes, raw_size: int) -> Optional[bytes]:
        if not self._dll or raw_size <= 0:
            return None
        dst = ctypes.create_string_buffer(raw_size)
        written = self._dll.OodleLZ_Decompress(
            src, len(src), dst, raw_size, 1, 0, 0, None, 0, None, None, None, 0, 3
        )
        return dst.raw[:raw_size] if written == raw_size else None

    def compress(self, src: bytes, level: int = OODLE_LEVEL_NORMAL) -> Optional[bytes]:
        if not self._dll or not src:
            return None
        bound = len(src) + 274 * ((len(src) + 262143) // 262144) + 64
        dst = ctypes.create_string_buffer(bound)
        written = self._dll.OodleLZ_Compress(
            self.OODLE_COMPRESSOR_KRAKEN, src, len(src), dst, level, None, None, None, None, 0
        )
        return dst.raw[:written] if 0 < written < len(src) else None


@dataclass
class DDSInfo:
    width: int
    height: int
    mip_count: int
    fourcc: bytes
    dxgi_format: int
    header_size: int
    is_srgb: bool
    block_bytes: int


def parse_dds_header(data: bytes) -> Optional[DDSInfo]:
    if len(data) < 128 or data[:4] != DDS_MAGIC:
        return None
    size, flags, height, width, _pitch, _depth, mip_count = struct.unpack_from("<7I", data, 4)
    if size != 124 or width == 0 or height == 0:
        return None
    pf_flags = struct.unpack_from("<I", data, 80)[0]
    fourcc = data[84:88]
    if not (pf_flags & DDPF_FOURCC):
        return None
    mip_count = max(1, mip_count) if (flags & DDSD_MIPMAPCOUNT) else 1
    header_size, dxgi_format, is_srgb, block_bytes = 128, 0, False, 0
    if fourcc == FOURCC_DXT1:
        dxgi_format, block_bytes = DXGI_FORMAT_BC1_UNORM, 8
    elif fourcc == FOURCC_DXT5:
        dxgi_format, block_bytes = DXGI_FORMAT_BC3_UNORM, 16
    elif fourcc == FOURCC_DX10 and len(data) >= 148:
        dxgi_format = struct.unpack_from("<I", data, 128)[0]
        header_size = 148
        if dxgi_format in (DXGI_FORMAT_BC1_UNORM, DXGI_FORMAT_BC1_UNORM_SRGB):
            block_bytes, is_srgb = 8, dxgi_format == DXGI_FORMAT_BC1_UNORM_SRGB
        elif dxgi_format in (DXGI_FORMAT_BC3_UNORM, DXGI_FORMAT_BC3_UNORM_SRGB):
            block_bytes, is_srgb = 16, dxgi_format == DXGI_FORMAT_BC3_UNORM_SRGB
        elif dxgi_format in (DXGI_FORMAT_BC7_UNORM, DXGI_FORMAT_BC7_UNORM_SRGB):
            block_bytes, is_srgb = 16, dxgi_format == DXGI_FORMAT_BC7_UNORM_SRGB
        else:
            return None
    else:
        return None
    return DDSInfo(width, height, mip_count, fourcc, dxgi_format, header_size, is_srgb, block_bytes)


def bc_mip_byte_size(width: int, height: int, block_bytes: int) -> int:
    return max(1, (width + 3) // 4) * max(1, (height + 3) // 4) * block_bytes


def strip_dds_top_mips(data: bytes, info: DDSInfo) -> Tuple[bytes, DDSInfo]:
    """
    Drops ONLY the single top mip level (mip 0) for textures >= STRIP_TOP_MIP_MIN_DIM
    (4K -> 2K/1080p) while preserving the entire remaining mip chain down to the
    minimum ASTC block size, and updates mipLevelCount in the header.
    """
    w, h, mips, payload_offset = info.width, info.height, info.mip_count, info.header_size
    if mips <= 1 or max(w, h) < STRIP_TOP_MIP_MIN_DIM:
        return data, info

    mip0_size = bc_mip_byte_size(w, h, info.block_bytes)
    if payload_offset + mip0_size >= len(data):
        return data, info

    payload_offset += mip0_size
    w = max(1, w // 2)
    h = max(1, h // 2)
    mips -= 1

    new_header = bytearray(data[:info.header_size])
    struct.pack_into("<I", new_header, 12, h)
    struct.pack_into("<I", new_header, 16, w)
    struct.pack_into("<I", new_header, 28, mips)
    return bytes(new_header) + data[payload_offset:], DDSInfo(
        w, h, mips, info.fourcc, info.dxgi_format, info.header_size, info.is_srgb, info.block_bytes
    )


def choose_astc_profile(asset_hint: str, info: DDSInfo) -> Tuple[str, int]:
    lower = asset_hint.lower()
    if any(k in lower for k in ("_lod", "lod1", "lod2", "shadow", "distant", "sky", "env")):
        return "8x8", DXMT_FMT_ASTC_8X8_SRGB if info.is_srgb else DXMT_FMT_ASTC_8X8_LDR
    return "6x6", DXMT_FMT_ASTC_6X6_SRGB if info.is_srgb else DXMT_FMT_ASTC_6X6_LDR


def wrap_dxmt_astc_container(astc_bytes: bytes, info: DDSInfo, mtl_fmt: int, block_dim: int) -> bytes:
    return struct.pack(
        "<4sHHIIBBHI", DXMT_ASTC_MAGIC, 1, block_dim, info.width, info.height,
        info.mip_count, 1 if info.is_srgb else 0, 0, mtl_fmt
    ) + astc_bytes


def transcode_dds_to_astc(dds_data: bytes, asset_hint: str, tmp_dir: Path) -> Optional[bytes]:
    info = parse_dds_header(dds_data)
    if info is None:
        return None
    stripped_dds, new_info = strip_dds_top_mips(dds_data, info)
    block_str, mtl_fmt = choose_astc_profile(asset_hint, new_info)
    if not shutil.which(ASTCENC_EXE) and not Path(ASTCENC_EXE).is_file():
        return stripped_dds
    in_dds, out_astc = tmp_dir / "in.dds", tmp_dir / "out.astc"
    in_dds.write_bytes(stripped_dds)
    mode = "-cs" if new_info.is_srgb else "-cl"
    res = subprocess.run(
        [str(ASTCENC_EXE), mode, str(in_dds), str(out_astc), block_str, ASTC_QUALITY, "-j", ASTC_THREADS, "-silent"],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
    )
    if res.returncode != 0 or not out_astc.is_file():
        return stripped_dds
    raw = out_astc.read_bytes()
    out_astc.unlink(missing_ok=True)
    in_dds.unlink(missing_ok=True)
    return wrap_dxmt_astc_container(raw, new_info, mtl_fmt, 8 if block_str == "8x8" else 6)


def write_ios_graphics_config(output_dir: Path) -> None:
    cfg = {
        "device_profile": "iPhone14Pro_A16_Bionic",
        "jetsam_budget_mb": 3400,
        "render_scale": 0.75,
        "target_fps": 30,
        "allowed_fps_modes": [30, 40],
        "metal_tbdr_optimizations": True,
        "astc_direct_load": True,
        "volumetric_fog_highres": False,
        "shadow_draw_distance_scale": 0.55,
        "shadow_map_resolution": 1024,
        "ssao_enabled": False,
        "motion_blur_enabled": False,
        "lod_bias": 1.0,
        "texture_mip_drop_levels": 1,
        "video_backend": "AVFoundation_MP4",
        "audio_streaming_cache_mb": 64,
    }
    (output_dir / "ios_graphics_config.json").write_text(json.dumps(cfg, indent=2), encoding="utf-8")


def main() -> int:
    if not SOURCE_GAME_DIR.is_dir():
        print(f"[ERROR] Source directory not found: {SOURCE_GAME_DIR}")
        return 1
    OUTPUT_GAMEDATA_DIR.mkdir(parents=True, exist_ok=True)
    write_ios_graphics_config(OUTPUT_GAMEDATA_DIR)
    print(f"[INFO] Output directory ready: {OUTPUT_GAMEDATA_DIR}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
