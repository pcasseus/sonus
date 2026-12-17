# Sonus 1.7 Fusion: builds the on-device beat tracker
# (android/app/src/main/cpp/beat_tracker) and the vendored ggml for the
# development computer, with the app's CPU-only flags, so the port can be
# compared with PyTorch here. See ../README.md. Nothing here ships.
cmake_minimum_required(VERSION 3.22)
project(beat_tracker_host CXX C)

set(CMAKE_CXX_STANDARD 17)
set(SONUS_CPP_DIR ${CMAKE_CURRENT_LIST_DIR}/../../../android/app/src/main/cpp)

include(${SONUS_CPP_DIR}/whisper_build_flags.cmake)
add_subdirectory(${SONUS_CPP_DIR}/third_party/whisper.cpp whisper.cpp EXCLUDE_FROM_ALL)

add_executable(beat_tracker_host beat_tracker_host.cpp ${SONUS_CPP_DIR}/beat_tracker/beat_tracker.cpp)
target_include_directories(beat_tracker_host PRIVATE ${SONUS_CPP_DIR}/beat_tracker)
target_link_libraries(beat_tracker_host PRIVATE ggml)
