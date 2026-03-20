cmake_minimum_required(VERSION 3.22.1)

project(listen_android LANGUAGES C CXX)

set(LISTEN_FETCH_WHISPER ON CACHE BOOL "" FORCE)
set(LISTEN_ENABLE_COREML OFF CACHE BOOL "" FORCE)

add_subdirectory(${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../native/asr ${CMAKE_CURRENT_BINARY_DIR}/listen_asr)

add_library(listen_jni SHARED listen_jni.cpp)

target_link_libraries(
  listen_jni
  PRIVATE
    listen_asr
    log
    android
)

