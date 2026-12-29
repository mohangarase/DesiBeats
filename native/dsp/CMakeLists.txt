cmake_minimum_required(VERSION 3.16)
project(desibeats_dsp LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

add_library(desibeats_dsp SHARED
  src/dsp_engine.cpp
  src/equalizer_modules.cpp
  src/bass_and_harmonics.cpp
  src/dynamics_and_limiter.cpp
  src/spatial_and_reverb.cpp
  src/audio_analyzer.cpp
)

target_include_directories(desibeats_dsp PUBLIC
  ${CMAKE_CURRENT_SOURCE_DIR}/include
)

if(MSVC)
  target_compile_options(desibeats_dsp PRIVATE /O2 /W4)
else()
  target_compile_options(desibeats_dsp PRIVATE -O3 -fno-math-errno -Wall -Wextra)
endif()

if(ANDROID)
  find_library(LOG_LIB log)
  find_library(MEDIANDK_LIB mediandk)
  find_library(OPENSLES_LIB OpenSLES)
  target_sources(desibeats_dsp PRIVATE
    src/android_audio_pipeline.cpp
  )
  target_link_libraries(desibeats_dsp PRIVATE ${LOG_LIB} ${MEDIANDK_LIB} ${OPENSLES_LIB} dl)
endif()

option(DESIBEATS_BUILD_TESTS "Build C++ DSP unit tests" OFF)
if(DESIBEATS_BUILD_TESTS)
  add_executable(dsp_unit_tests tests/dsp_unit_tests.cpp)
  target_link_libraries(dsp_unit_tests PRIVATE desibeats_dsp)
endif()
