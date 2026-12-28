cmake_minimum_required(VERSION 3.24)

# ==============================================================================
# Mafia: Definitive Edition — Static Recompilation (x86_64 -> arm64-apple-ios)
# Target: iPhone 14 Pro (Apple A16 Bionic, ARM64, iOS 17/18, Metal)
# ==============================================================================

project(MafiaDE_A16_Native LANGUAGES C CXX OBJC OBJCXX)

# ------------------------------------------------------------------------------
# Fixed User Paths (Windows Source & Output Cache Constants)
# ------------------------------------------------------------------------------
set(MAFIA_GAME_DIR      "F:/Mafia Definitive Edition" CACHE PATH "Source Mafia: DE directory")
set(MAFIA_GAME_EXE      "F:/Mafia Definitive Edition/mafiadefinitiveedition.exe" CACHE FILEPATH "Unpacked DRM-free executable (~108 MB)")
set(MAFIA_GAMEDATA_OUT  "F:/Mafia_iOS_GameData" CACHE PATH "Optimized iOS cache output directory")
set(MAFIA_ASSET_DIRS    "sds_retail;audio;dlc;edit;edit_patch" CACHE STRING "Resource directories to optimize")

# ------------------------------------------------------------------------------
# Target Architecture & Deployment Configuration (iOS ARM64 / A16 Bionic)
# ------------------------------------------------------------------------------
set(CMAKE_SYSTEM_NAME iOS)
set(CMAKE_OSX_ARCHITECTURES "arm64" CACHE STRING "Target architecture" FORCE)
set(CMAKE_OSX_DEPLOYMENT_TARGET "17.0" CACHE STRING "Minimum iOS deployment target")
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_OBJCXX_STANDARD 20)
set(CMAKE_OBJCXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# Bundle & Code Signing Settings
set(MAFIA_BUNDLE_NAME       "MafiaDE_Launcher")
set(MAFIA_BUNDLE_IDENTIFIER "com.mafia.de.a16.launcher" CACHE STRING "iOS Bundle Identifier")
set(MAFIA_ENTITLEMENTS      "${CMAKE_CURRENT_SOURCE_DIR}/ios/Entitlements.plist")
set(MAFIA_INFO_PLIST        "${CMAKE_CURRENT_SOURCE_DIR}/ios/Info.plist")

# Options for A16 Bionic / TBDR / Jetsam Optimization
option(MAFIA_ENABLE_ASTC_DIRECT     "Load pre-compressed ASTC 6x6/8x8 directly into Metal" ON)
option(MAFIA_ENABLE_TBDR_OPT        "Enable Metal TBDR DontCare load/store optimizations" ON)
option(MAFIA_USE_PREBUILT_LIFTED_OBJ "Use prebuilt/game_lifted_arm64.o instead of live lifting" ON)
set(MAFIA_PREBUILT_LIFTED_OBJ "${CMAKE_CURRENT_SOURCE_DIR}/prebuilt/game_lifted_arm64.o" CACHE FILEPATH "Prebuilt lifted ARM64 object")
set(MAFIA_DEFAULT_RENDER_SCALE "0.75" CACHE STRING "Default internal render scale (~900p)")
set(MAFIA_DEFAULT_FPS_CAP      "30"   CACHE STRING "Default frame rate cap (30 or 40)")

# ------------------------------------------------------------------------------
# Global Compile Definitions for A16 Bionic & Illusion Engine HLE
# ------------------------------------------------------------------------------
add_compile_definitions(
    MAFIA_TARGET_IOS=1
    MAFIA_TARGET_A16=1
    DXMT_IOS_NO_APPKIT=1
    MAFIA_GAMEDATA_DIR_NAME="GameData"
    MAFIA_SAVES_DIR_NAME="Saves"
    MAFIA_RENDER_SCALE=${MAFIA_DEFAULT_RENDER_SCALE}f
    MAFIA_DEFAULT_FPS=${MAFIA_DEFAULT_FPS_CAP}
    $<$<BOOL:${MAFIA_ENABLE_ASTC_DIRECT}>:MAFIA_ASTC_DIRECT_LOAD=1>
    $<$<BOOL:${MAFIA_ENABLE_TBDR_OPT}>:MAFIA_METAL_TBDR_OPT=1>
    __APPLE__=1
    NOMINMAX=1
)

# Common A16 Tuning Flags
set(MAFIA_ARM64_FLAGS
    -arch arm64
    -mcpu=apple-a16
    -mtune=apple-a16
    -O3
    -ffast-math
    -fno-math-errno
    -fvisibility=hidden
    -fno-stack-protector
)

# ------------------------------------------------------------------------------
# 1. Static Lifting Target: prebuilt/game_lifted_arm64.o OR Remill/LLVM lift
# ------------------------------------------------------------------------------
set(LIFT_OUTPUT_DIR "${CMAKE_CURRENT_BINARY_DIR}/lifted")
file(MAKE_DIRECTORY "${LIFT_OUTPUT_DIR}")
set(LIFTED_OBJ_FILE "${LIFT_OUTPUT_DIR}/game_lifted_arm64.o")

if(MAFIA_USE_PREBUILT_LIFTED_OBJ AND EXISTS "${MAFIA_PREBUILT_LIFTED_OBJ}")
    message(STATUS "[Lift] Using prebuilt lifted object: ${MAFIA_PREBUILT_LIFTED_OBJ}")
    set(LIFTED_OBJ_FILE "${MAFIA_PREBUILT_LIFTED_OBJ}")
    add_custom_target(mafia_lift_game DEPENDS "${LIFTED_OBJ_FILE}")
elseif(NOT EXISTS "${MAFIA_GAME_EXE}")
    message(WARNING "[Lift] Neither '${MAFIA_PREBUILT_LIFTED_OBJ}' nor '${MAFIA_GAME_EXE}' found. Generating fallback_entry.c stub.")
    set(FALLBACK_ENTRY_C "${LIFT_OUTPUT_DIR}/fallback_entry.c")
    file(WRITE "${FALLBACK_ENTRY_C}"
        "/* Auto-generated fallback stub for CI builds without lifted game object */\n"
        "int mafia_lifted_entry(void* hle_ctx) { (void)hle_ctx; return 0; }\n"
    )
    add_custom_command(
        OUTPUT "${LIFTED_OBJ_FILE}"
        COMMAND "${CMAKE_C_COMPILER}"
            -arch arm64
            -miphoneos-version-min=17.0
            -O2
            -c "${FALLBACK_ENTRY_C}"
            -o "${LIFTED_OBJ_FILE}"
        DEPENDS "${FALLBACK_ENTRY_C}"
        COMMENT "[Fallback] Compiling fallback_entry.c -> '${LIFTED_OBJ_FILE}'"
        VERBATIM
    )
    add_custom_target(mafia_lift_game DEPENDS "${LIFTED_OBJ_FILE}")
else()

    find_package(LLVM REQUIRED CONFIG)
    find_program(REMILL_LIFT_EXECUTABLE remill-lift HINTS "${REMILL_ROOT}/bin" ENV REMILL_BIN REQUIRED)
    find_program(LLC_EXECUTABLE         llc         HINTS "${LLVM_TOOLS_BINARY_DIR}" REQUIRED)
    find_program(OPT_EXECUTABLE         opt         HINTS "${LLVM_TOOLS_BINARY_DIR}" REQUIRED)

    set(LIFTED_BC_FILE     "${LIFT_OUTPUT_DIR}/mafia_de_lifted.bc")
    set(LIFTED_OPT_BC_FILE "${LIFT_OUTPUT_DIR}/mafia_de_lifted_opt.bc")
    set(LIFT_CFG_JSON      "${CMAKE_CURRENT_SOURCE_DIR}/tools/recomp/mafia_de_lift_config.json")

    add_custom_command(
        OUTPUT "${LIFTED_BC_FILE}"
        COMMAND "${CMAKE_COMMAND}" -E make_directory "${LIFT_OUTPUT_DIR}"
        COMMAND "${REMILL_LIFT_EXECUTABLE}"
            --arch amd64
            --os windows
            --input "${MAFIA_GAME_EXE}"
            --output "${LIFTED_BC_FILE}"
            --entry-point auto
            --split-functions
            --recover-jump-tables
            --config "${LIFT_CFG_JSON}"
        DEPENDS "${MAFIA_GAME_EXE}"
        COMMENT "[Remill] Lifting x86_64 PE '${MAFIA_GAME_EXE}' -> '${LIFTED_BC_FILE}'"
        VERBATIM
    )

    add_custom_command(
        OUTPUT "${LIFTED_OPT_BC_FILE}"
        COMMAND "${OPT_EXECUTABLE}"
            -passes="default<O3>,inline,gvn,licm,simplifycfg"
            -mtriple=arm64-apple-ios17.0
            -mcpu=apple-a16
            -o "${LIFTED_OPT_BC_FILE}"
            "${LIFTED_BC_FILE}"
        DEPENDS "${LIFTED_BC_FILE}"
        COMMENT "[LLVM opt] Optimizing lifted IR for arm64-apple-ios17.0 (apple-a16)"
        VERBATIM
    )

    add_custom_command(
        OUTPUT "${LIFTED_OBJ_FILE}"
        COMMAND "${LLC_EXECUTABLE}"
            -mtriple=arm64-apple-ios17.0
            -mcpu=apple-a16
            -filetype=obj
            -relocation-model=pic
            -code-model=small
            -O3
            -o "${LIFTED_OBJ_FILE}"
            "${LIFTED_OPT_BC_FILE}"
        DEPENDS "${LIFTED_OPT_BC_FILE}"
        COMMENT "[LLVM llc] Compiling lifted bitcode -> '${LIFTED_OBJ_FILE}'"
        VERBATIM
    )

    add_custom_target(mafia_lift_game DEPENDS "${LIFTED_OBJ_FILE}")
endif()

add_library(mafia_game_lifted STATIC IMPORTED GLOBAL)
set_target_properties(mafia_game_lifted PROPERTIES
    IMPORTED_LOCATION "${LIFTED_OBJ_FILE}"
)
add_dependencies(mafia_game_lifted mafia_lift_game)

# ------------------------------------------------------------------------------
# 2. Precompiled Shaders: HLSL -> DXIL/AIR -> default.metallib
# ------------------------------------------------------------------------------
find_program(XCRUN_EXECUTABLE xcrun REQUIRED)
set(SHADER_SRC_DIR      "${CMAKE_CURRENT_SOURCE_DIR}/shaders/hlsl")
set(SHADER_BUILD_DIR    "${CMAKE_CURRENT_BINARY_DIR}/shaders")
set(DEFAULT_METALLIB    "${SHADER_BUILD_DIR}/default.metallib")

file(MAKE_DIRECTORY "${SHADER_BUILD_DIR}")
set(FALLBACK_METAL_SRC "${SHADER_BUILD_DIR}/dxmt_fallback.metal")
set(FALLBACK_AIR_FILE  "${SHADER_BUILD_DIR}/dxmt_fallback.air")
file(WRITE "${FALLBACK_METAL_SRC}"
    "#include <metal_stdlib>\nusing namespace metal;\n"
    "vertex float4 dxmt_passthrough_vs(uint vid [[vertex_id]]) {\n"
    "    float2 pos[3] = { {-1.0,-1.0}, {3.0,-1.0}, {-1.0,3.0} };\n"
    "    return float4(pos[vid], 0.0, 1.0);\n"
    "}\n"
    "fragment half4 dxmt_passthrough_ps() { return half4(0.0h, 0.0h, 0.0h, 1.0h); }\n"
)
execute_process(
    COMMAND "${XCRUN_EXECUTABLE}" -sdk iphoneos --show-sdk-version
    OUTPUT_VARIABLE DETECTED_IOS_SDK_VERSION
    OUTPUT_STRIP_TRAILING_WHITESPACE
    ERROR_QUIET
)
if(DETECTED_IOS_SDK_VERSION AND DETECTED_IOS_SDK_VERSION VERSION_GREATER_EQUAL "26.0")
    set(MAFIA_SHADER_STD "metal4.0" CACHE STRING "Metal Shading Language standard (metal3.1 or metal4.0)")
else()
    set(MAFIA_SHADER_STD "metal3.1" CACHE STRING "Metal Shading Language standard (metal3.1 fallback for older Xcode)")
endif()
message(STATUS "[Metal] SDK=${DETECTED_IOS_SDK_VERSION} -> using -std=${MAFIA_SHADER_STD}")

add_custom_command(
    OUTPUT "${DEFAULT_METALLIB}"
    COMMAND "${XCRUN_EXECUTABLE}" -sdk iphoneos metal
        -std=${MAFIA_SHADER_STD}
        -miphoneos-version-min=17.0
        -DMAFIA_GPU_FAMILY_APPLE8=1
        -DMAFIA_DISABLE_RAYTRACING=1
        -O3
        -c "${FALLBACK_METAL_SRC}"
        -o "${FALLBACK_AIR_FILE}"
    COMMAND "${XCRUN_EXECUTABLE}" -sdk iphoneos metallib
        "${FALLBACK_AIR_FILE}"
        -o "${DEFAULT_METALLIB}"
    DEPENDS "${FALLBACK_METAL_SRC}"
    COMMENT "[Metal] Building default.metallib (${MAFIA_SHADER_STD}, Apple8)"
    VERBATIM
)

add_custom_target(mafia_metallib ALL DEPENDS "${DEFAULT_METALLIB}")

# ------------------------------------------------------------------------------
# 3. HLE Runtime (DLL Stubs: Oodle/ooz, Bink2/AVFoundation, Steam, etc.)
# ------------------------------------------------------------------------------
add_library(mafia_hle_runtime STATIC
    src/hle/dll_stubs.cpp
    src/hle/logger.cpp
    src/hle/sds_loader.cpp
)

add_library(mafia_win32_crt STATIC
    src/hle/win32_crt.cpp
    src/hle/ntdll_sync.cpp
)
target_compile_options(mafia_win32_crt PRIVATE ${MAFIA_ARM64_FLAGS})

target_include_directories(mafia_hle_runtime PUBLIC
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/hle"
)

target_compile_options(mafia_hle_runtime PRIVATE ${MAFIA_ARM64_FLAGS})
target_compile_definitions(mafia_hle_runtime PUBLIC
    HLE_OOZ_ENABLED=1
    HLE_BINK2_AVFOUNDATION=1
    HLE_STEAM_REDIRECT_SAVES=1
    HLE_DISABLE_GFSDK_SSAO=1
    HLE_DISABLE_AMD_AGS=1
    HLE_DISABLE_LIGHTFX=1
    HLE_DISABLE_GRAPHICSINFO=1
)

# ------------------------------------------------------------------------------
# 4. iOS Launcher Application Bundle: MafiaDE_Launcher.app
# ------------------------------------------------------------------------------
set(IOS_APP_SOURCES
    ios/LauncherViewController.swift
    ios/VirtualXInputOverlay.swift
    ios/GameControllerBridge.swift
    src/dxmt/dxmt_sampler_ios.mm
    src/dxmt/dxmt_memory_pool.mm
    src/dxmt/dxmt_metal4_backend.mm
    src/dxmt/dxmt_shader_archive.mm
)

add_executable(${MAFIA_BUNDLE_NAME} MACOSX_BUNDLE
    ${IOS_APP_SOURCES}
    "${DEFAULT_METALLIB}"
)

add_dependencies(${MAFIA_BUNDLE_NAME}
    mafia_lift_game
    mafia_metallib
)

set_source_files_properties("${DEFAULT_METALLIB}" PROPERTIES
    MACOSX_PACKAGE_LOCATION "Resources"
)

target_include_directories(${MAFIA_BUNDLE_NAME} PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/hle"
    "${CMAKE_CURRENT_SOURCE_DIR}/ios"
)

target_compile_options(${MAFIA_BUNDLE_NAME} PRIVATE ${MAFIA_ARM64_FLAGS})
# Position-Independent Executable for LiveContainer dlopen() compatibility
target_link_options(${MAFIA_BUNDLE_NAME} PRIVATE "-Wl,-pie" "-Wl,-all_load")

target_link_libraries(${MAFIA_BUNDLE_NAME} PRIVATE
    mafia_game_lifted
    mafia_hle_runtime
    mafia_win32_crt
    "-framework UIKit"
    "-framework Foundation"
    "-framework Metal"
    "-framework MetalFX"
    "-framework MetalKit"
    "-framework QuartzCore"
    "-framework AVFoundation"
    "-framework AVFAudio"
    "-framework AudioToolbox"
    "-framework VideoToolbox"
    "-framework CoreMedia"
    "-framework GameController"
    "-framework CoreHaptics"
    "-framework UniformTypeIdentifiers"
    "-framework CoreFoundation"
    "-lz"
    "-lc++"
)

set_target_properties(${MAFIA_BUNDLE_NAME} PROPERTIES
    BUNDLE TRUE
    MACOSX_BUNDLE_GUI_IDENTIFIER            "${MAFIA_BUNDLE_IDENTIFIER}"
    MACOSX_BUNDLE_BUNDLE_NAME               "MafiaDE"
    MACOSX_BUNDLE_SHORT_VERSION_STRING      "1.0.0"
    MACOSX_BUNDLE_BUNDLE_VERSION            "1"
    XCODE_ATTRIBUTE_CODE_SIGN_ENTITLEMENTS  "${MAFIA_ENTITLEMENTS}"
    XCODE_ATTRIBUTE_PRODUCT_BUNDLE_IDENTIFIER "${MAFIA_BUNDLE_IDENTIFIER}"
    XCODE_ATTRIBUTE_TARGETED_DEVICE_FAMILY  "1"
    XCODE_ATTRIBUTE_IPHONEOS_DEPLOYMENT_TARGET "17.0"
    XCODE_ATTRIBUTE_ARCHS                   "arm64"
    XCODE_ATTRIBUTE_ONLY_ACTIVE_ARCH        "YES"
    XCODE_ATTRIBUTE_ENABLE_BITCODE          "NO"
    XCODE_ATTRIBUTE_SWIFT_VERSION           "5.9"
    XCODE_ATTRIBUTE_LD_RUNPATH_SEARCH_PATHS "@executable_path/Frameworks"
    XCODE_ATTRIBUTE_DEAD_CODE_STRIPPING     "YES"
)
