cmake_minimum_required(VERSION 3.22)
project(MafiaDE_Launcher LANGUAGES C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Define the main iOS launcher target
add_executable(MafiaDE_Launcher
    src/main.cpp
)

if(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    set_target_properties(MafiaDE_Launcher PROPERTIES
        MACOSX_BUNDLE TRUE
        MACOSX_BUNDLE_GUI_IDENTIFIER "com.mafiade.launcher"
        MACOSX_BUNDLE_BUNDLE_NAME "MafiaDE_Launcher"
        MACOSX_BUNDLE_SHORT_VERSION_STRING "0.1.0"
        MACOSX_BUNDLE_BUNDLE_VERSION "1"
        XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED "NO"
        XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED "NO"
        XCODE_ATTRIBUTE_IPHONEOS_DEPLOYMENT_TARGET "17.0"
    )
    target_link_libraries(MafiaDE_Launcher PRIVATE
        "-framework UIKit"
        "-framework Metal"
        "-framework Foundation"
        "-framework QuartzCore"
    )
endif()

# Strictly after MafiaDE_Launcher target definition:
include(${CMAKE_CURRENT_SOURCE_DIR}/cmake/MafiaDE_prebuilt.cmake)