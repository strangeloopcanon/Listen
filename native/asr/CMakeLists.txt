include(FetchContent)

if (LISTEN_FETCH_WHISPER)
  set(WHISPER_BUILD_TESTS OFF CACHE BOOL "" FORCE)
  set(WHISPER_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
  set(WHISPER_BUILD_SERVER OFF CACHE BOOL "" FORCE)
  if (APPLE AND LISTEN_ENABLE_COREML)
    set(WHISPER_COREML ON CACHE BOOL "" FORCE)
    set(WHISPER_COREML_ALLOW_FALLBACK ON CACHE BOOL "" FORCE)
  endif()

  FetchContent_Declare(
    whispercpp
    GIT_REPOSITORY https://github.com/ggml-org/whisper.cpp.git
    GIT_TAG v1.8.3
    GIT_SHALLOW TRUE
  )
  FetchContent_MakeAvailable(whispercpp)
endif()

add_library(listen_asr STATIC
  src/listen_asr.cpp
)

target_include_directories(listen_asr
  PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR}/include
)

if (TARGET whisper)
  target_link_libraries(listen_asr PUBLIC whisper)
  target_compile_definitions(listen_asr PUBLIC LISTEN_WITH_WHISPER=1)
else()
  message(FATAL_ERROR "whisper target was not created. Set LISTEN_FETCH_WHISPER=ON or provide a compatible whisper target.")
endif()

if (APPLE)
  find_library(FOUNDATION_FRAMEWORK Foundation)
  if (FOUNDATION_FRAMEWORK)
    target_link_libraries(listen_asr PRIVATE ${FOUNDATION_FRAMEWORK})
  endif()
endif()

add_executable(listen-asr-cli
  src/listen_asr_cli.cpp
)

target_link_libraries(listen-asr-cli PRIVATE listen_asr)

