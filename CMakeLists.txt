cmake_minimum_required(VERSION 3.24)

project(Listen LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

option(LISTEN_FETCH_WHISPER "Fetch whisper.cpp and build the native ASR wrapper" ON)
option(LISTEN_ENABLE_COREML "Enable whisper.cpp Core ML acceleration when supported" ON)

add_subdirectory(native/asr)

