cmake_minimum_required(VERSION 3.16)
project(operator_consumer LANGUAGES CXX)
find_package(OperatorXR 1 CONFIG REQUIRED)
add_executable(operator-session session.cpp)
target_link_libraries(operator-session PRIVATE OperatorXR::operator_xr)

add_executable(operator-audio-cue audio_cue.cpp)
target_compile_features(operator-audio-cue PRIVATE cxx_std_17)
target_link_libraries(operator-audio-cue PRIVATE OperatorXR::operator_xr)
