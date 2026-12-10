cmake_minimum_required(VERSION 3.14)
project(simer_core LANGUAGES C)

set(CMAKE_C_STANDARD 11)

file(GLOB EUICC_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/third_party/euicc/*.c")
file(GLOB CJSON_EXT_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/third_party/cjson-ext/*.c")
set(CJSON_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/third_party/cjson/cJSON.c")

set(SIMER_CORE_SOURCES
    src/simer_pcsc.c
    src/simer_winhttp.c
    src/simer_lpac.c
    src/simer_shield_win.c
    src/simer_crypto_cng.c
    src/simer_audio_win.c
    src/simer_win_util.c
    ${EUICC_SOURCES}
    ${CJSON_EXT_SOURCES}
    ${CJSON_SOURCES}
)

add_library(simer_core SHARED ${SIMER_CORE_SOURCES})

target_include_directories(simer_core
    PUBLIC
        "${CMAKE_CURRENT_SOURCE_DIR}/include"
    PRIVATE
        "${CMAKE_CURRENT_SOURCE_DIR}/src"
        "${CMAKE_CURRENT_SOURCE_DIR}/msvc_compat"
        "${CMAKE_CURRENT_SOURCE_DIR}/third_party"
        "${CMAKE_CURRENT_SOURCE_DIR}/third_party/cjson"
        "${CMAKE_CURRENT_SOURCE_DIR}/third_party/cjson-ext"
)

target_compile_definitions(simer_core PRIVATE
    _CRT_SECURE_NO_WARNINGS
)

if(MSVC)
    target_compile_options(simer_core PRIVATE /W2 /utf-8 "/FI${CMAKE_CURRENT_SOURCE_DIR}/msvc_compat/unistd.h")
endif()

target_link_libraries(simer_core PRIVATE
    winscard
    winhttp
    bcrypt
    winmm
    comdlg32
)

add_executable(simer_core_test test_core.c)
target_link_libraries(simer_core_test PRIVATE simer_core)
if(MSVC)
    target_compile_options(simer_core_test PRIVATE /W2 /utf-8)
    target_compile_definitions(simer_core_test PRIVATE _CRT_SECURE_NO_WARNINGS)
endif()
