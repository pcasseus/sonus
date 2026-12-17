# Sonus 1.7 AutoLyrics, AL3: libsonus_asr.so, the on-device recogniser
# (whisper.cpp, MIT, vendored CPU-only in third_party/whisper.cpp; see
# third_party/whisper.cpp/SONUS_VENDOR.md and
# docs/sonus-1.7/SONUS_1_7_AUTOLYRICS_LICENSING.md).
cmake_minimum_required(VERSION 3.22.1)
project(sonus_asr C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

# Debug app builds still compile the recogniser optimised: unoptimised
# whisper.cpp is tens of times slower and would trip the per-song budget.
add_compile_options(-O3)

include(${CMAKE_CURRENT_LIST_DIR}/whisper_build_flags.cmake)
add_subdirectory(third_party/whisper.cpp whisper.cpp EXCLUDE_FROM_ALL)

# Sonus 1.7 Fusion: the beat tracker (a ggml port of Beat This!, MIT; see
# docs/sonus-1.7/SONUS_1_7_BEAT_TRACKER.md) lives in the same library, so the
# APK carries one copy of ggml.
add_library(sonus_asr SHARED sonus_asr.cpp sonus_asr_jni.cpp
    beat_tracker/beat_tracker.cpp beat_tracker/beat_tracker_jni.cpp)
target_include_directories(sonus_asr PRIVATE beat_tracker)
target_link_libraries(sonus_asr PRIVATE whisper log)
# Android 15+ devices with 16 KB memory pages.
target_link_options(sonus_asr PRIVATE "-Wl,-z,max-page-size=16384")
