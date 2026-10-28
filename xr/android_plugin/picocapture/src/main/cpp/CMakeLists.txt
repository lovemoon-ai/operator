cmake_minimum_required(VERSION 3.22.1)

project(pico_rgb_bridge LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

# JNI bridge that carries the native PICO RGB pipeline's encoded packets to
# the JVM SpatialDataSinks (live push). See pico_rgb_bridge.cpp.
add_library(pico_rgb_bridge SHARED
    pico_rgb_bridge.cpp
)

target_compile_options(pico_rgb_bridge PRIVATE
    -Wall
    -Wextra
    -Werror
)

target_link_libraries(pico_rgb_bridge PRIVATE
    log
)
