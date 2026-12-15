# Sonus 1.7 AutoLyrics, AL3: builds the on-device recogniser layer
# (android/app/src/main/cpp/sonus_asr.cpp) and the vendored whisper.cpp for
# the development computer, with the same CPU-only flags as the app, so the
# layer can be tested here. See README.md. Nothing here ships in the app.
cmake_minimum_required(VERSION 3.22)
project(sonus_asr_host CXX C)

set(CMAKE_CXX_STANDARD 17)
set(SONUS_CPP_DIR ${CMAKE_CURRENT_LIST_DIR}/../../android/app/src/main/cpp)

include(${SONUS_CPP_DIR}/whisper_build_flags.cmake)
add_subdirectory(${SONUS_CPP_DIR}/third_party/whisper.cpp whisper.cpp EXCLUDE_FROM_ALL)

add_executable(sonus_asr_host asr_host.cpp ${SONUS_CPP_DIR}/sonus_asr.cpp)
target_include_directories(sonus_asr_host PRIVATE ${SONUS_CPP_DIR})
target_link_libraries(sonus_asr_host PRIVATE whisper)
