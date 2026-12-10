cmake_minimum_required(VERSION 3.22.1)
project(simer_core C)

add_library(
    simer_core
    SHARED
    simer_android_core.c
)

target_include_directories(
    simer_core
    PRIVATE
    ${CMAKE_CURRENT_SOURCE_DIR}
)

target_compile_options(
    simer_core
    PRIVATE
    -O2
    -Wall
    -Wextra
    -Wno-unused-function
    -fvisibility=hidden
)

find_library(log-lib log)

target_link_libraries(
    simer_core
    z
    ${log-lib}
)
