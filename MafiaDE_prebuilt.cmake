# Integration fragment for MafiaDE_Launcher.
# Include this file strictly AFTER add_executable(MafiaDE_Launcher ...).

set(MAFIA_PREBUILT_C "${CMAKE_CURRENT_SOURCE_DIR}/prebuilt/game_lifted_arm64.c")
set(MAFIA_HLE_STUBS_CPP "${CMAKE_CURRENT_SOURCE_DIR}/src/hle/dll_stubs.cpp")

if(EXISTS "${MAFIA_PREBUILT_C}")
    target_sources(MafiaDE_Launcher PRIVATE "${MAFIA_PREBUILT_C}")
    message(STATUS "MafiaDE: added ${MAFIA_PREBUILT_C}")
else()
    message(WARNING "MafiaDE: missing ${MAFIA_PREBUILT_C}")
endif()

if(EXISTS "${MAFIA_HLE_STUBS_CPP}")
    target_sources(MafiaDE_Launcher PRIVATE "${MAFIA_HLE_STUBS_CPP}")
    message(STATUS "MafiaDE: added ${MAFIA_HLE_STUBS_CPP}")
else()
    message(WARNING "MafiaDE: missing ${MAFIA_HLE_STUBS_CPP}")
endif()

target_include_directories(MafiaDE_Launcher PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/src/hle"
    "${CMAKE_CURRENT_SOURCE_DIR}/prebuilt"
)
