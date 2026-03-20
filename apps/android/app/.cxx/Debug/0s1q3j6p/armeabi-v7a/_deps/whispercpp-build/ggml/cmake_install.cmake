# Install script for directory: /Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml

# Set the install prefix
if(NOT DEFINED CMAKE_INSTALL_PREFIX)
  set(CMAKE_INSTALL_PREFIX "/usr/local")
endif()
string(REGEX REPLACE "/$" "" CMAKE_INSTALL_PREFIX "${CMAKE_INSTALL_PREFIX}")

# Set the install configuration name.
if(NOT DEFINED CMAKE_INSTALL_CONFIG_NAME)
  if(BUILD_TYPE)
    string(REGEX REPLACE "^[^A-Za-z0-9_]+" ""
           CMAKE_INSTALL_CONFIG_NAME "${BUILD_TYPE}")
  else()
    set(CMAKE_INSTALL_CONFIG_NAME "Debug")
  endif()
  message(STATUS "Install configuration: \"${CMAKE_INSTALL_CONFIG_NAME}\"")
endif()

# Set the component getting installed.
if(NOT CMAKE_INSTALL_COMPONENT)
  if(COMPONENT)
    message(STATUS "Install component: \"${COMPONENT}\"")
    set(CMAKE_INSTALL_COMPONENT "${COMPONENT}")
  else()
    set(CMAKE_INSTALL_COMPONENT)
  endif()
endif()

# Install shared libraries without execute permission?
if(NOT DEFINED CMAKE_INSTALL_SO_NO_EXE)
  set(CMAKE_INSTALL_SO_NO_EXE "0")
endif()

# Is this installation the result of a crosscompile?
if(NOT DEFINED CMAKE_CROSSCOMPILING)
  set(CMAKE_CROSSCOMPILING "TRUE")
endif()

# Set default install directory permissions.
if(NOT DEFINED CMAKE_OBJDUMP)
  set(CMAKE_OBJDUMP "/Users/rohit/Library/Android/sdk/ndk/27.1.12297006/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-objdump")
endif()

if(NOT CMAKE_INSTALL_LOCAL_ONLY)
  # Include the install script for the subdirectory.
  include("/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-build/ggml/src/cmake_install.cmake")
endif()

if("x${CMAKE_INSTALL_COMPONENT}x" STREQUAL "xUnspecifiedx" OR NOT CMAKE_INSTALL_COMPONENT)
  if(EXISTS "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml.so" AND
     NOT IS_SYMLINK "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml.so")
    file(RPATH_CHECK
         FILE "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml.so"
         RPATH "")
  endif()
  file(INSTALL DESTINATION "${CMAKE_INSTALL_PREFIX}/lib" TYPE SHARED_LIBRARY FILES "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/build/intermediates/cxx/Debug/0s1q3j6p/obj/armeabi-v7a/libggml.so")
  if(EXISTS "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml.so" AND
     NOT IS_SYMLINK "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml.so")
    if(CMAKE_INSTALL_DO_STRIP)
      execute_process(COMMAND "/Users/rohit/Library/Android/sdk/ndk/27.1.12297006/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-strip" "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml.so")
    endif()
  endif()
endif()

if("x${CMAKE_INSTALL_COMPONENT}x" STREQUAL "xUnspecifiedx" OR NOT CMAKE_INSTALL_COMPONENT)
endif()

if("x${CMAKE_INSTALL_COMPONENT}x" STREQUAL "xUnspecifiedx" OR NOT CMAKE_INSTALL_COMPONENT)
  file(INSTALL DESTINATION "${CMAKE_INSTALL_PREFIX}/include" TYPE FILE FILES
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-cpu.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-alloc.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-backend.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-blas.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-cann.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-cpp.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-cuda.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-opt.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-metal.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-rpc.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-sycl.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-vulkan.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-webgpu.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/ggml-zendnn.h"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-src/ggml/include/gguf.h"
    )
endif()

if("x${CMAKE_INSTALL_COMPONENT}x" STREQUAL "xUnspecifiedx" OR NOT CMAKE_INSTALL_COMPONENT)
  if(EXISTS "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml-base.so" AND
     NOT IS_SYMLINK "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml-base.so")
    file(RPATH_CHECK
         FILE "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml-base.so"
         RPATH "")
  endif()
  file(INSTALL DESTINATION "${CMAKE_INSTALL_PREFIX}/lib" TYPE SHARED_LIBRARY FILES "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/build/intermediates/cxx/Debug/0s1q3j6p/obj/armeabi-v7a/libggml-base.so")
  if(EXISTS "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml-base.so" AND
     NOT IS_SYMLINK "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml-base.so")
    if(CMAKE_INSTALL_DO_STRIP)
      execute_process(COMMAND "/Users/rohit/Library/Android/sdk/ndk/27.1.12297006/toolchains/llvm/prebuilt/darwin-x86_64/bin/llvm-strip" "$ENV{DESTDIR}${CMAKE_INSTALL_PREFIX}/lib/libggml-base.so")
    endif()
  endif()
endif()

if("x${CMAKE_INSTALL_COMPONENT}x" STREQUAL "xUnspecifiedx" OR NOT CMAKE_INSTALL_COMPONENT)
endif()

if("x${CMAKE_INSTALL_COMPONENT}x" STREQUAL "xUnspecifiedx" OR NOT CMAKE_INSTALL_COMPONENT)
  file(INSTALL DESTINATION "${CMAKE_INSTALL_PREFIX}/lib/cmake/ggml" TYPE FILE FILES
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-build/ggml/ggml-config.cmake"
    "/Users/rohit/Documents/Workspace/Coding/Listen/apps/android/app/.cxx/Debug/0s1q3j6p/armeabi-v7a/_deps/whispercpp-build/ggml/ggml-version.cmake"
    )
endif()

