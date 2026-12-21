cmake_minimum_required(VERSION 3.20)
project(rangers_native LANGUAGES C)
option(RANGERS_MATRIX "Build the shared 2D and planetary battle renderer" ON)
if(RANGERS_MATRIX)
  enable_language(CXX)
  if(APPLE)
    # SDL also compiles Objective-C sources on iOS. Enable the language in the parent before SDL
    # checks for a compiler in its own scope.
    enable_language(OBJC)
  endif()
endif()
get_filename_component(RANGERS_SOURCE_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/.." REALPATH)
add_compile_options("-ffile-prefix-map=${RANGERS_SOURCE_ROOT}=."
                    "-ffile-prefix-map=${CMAKE_BINARY_DIR}=./build")
if(ANDROID
   OR EMSCRIPTEN
   OR WIN32
   OR CMAKE_SYSTEM_NAME STREQUAL "iOS")
  include(FetchContent)
  if(ANDROID)
    enable_language(CXX)
    # SDL resize callbacks must not bind the game's EGL context on Android's UI thread.
    set(SDL_PATCH "${CMAKE_CURRENT_SOURCE_DIR}/sdl2-android.patch")
    set(SDL_SHARED
        ON
        CACHE BOOL "" FORCE)
    set(SDL_STATIC
        OFF
        CACHE BOOL "" FORCE)
  elseif(WIN32)
    set(SDL_SHARED
        ON
        CACHE BOOL "" FORCE)
    set(SDL_STATIC
        OFF
        CACHE BOOL "" FORCE)
  elseif(CMAKE_SYSTEM_NAME STREQUAL "iOS")
    set(SDL_PATCH "${CMAKE_CURRENT_SOURCE_DIR}/sdl2-ios.patch")
    set(SDL_SHARED
        OFF
        CACHE BOOL "" FORCE)
    set(SDL_STATIC
        ON
        CACHE BOOL "" FORCE)
    set(SDL_HIDAPI
        OFF
        CACHE BOOL "" FORCE)
  else()
    set(BUILD_SHARED_LIBS OFF)
    add_compile_options(-pthread -fwasm-exceptions -sWASM_LEGACY_EXCEPTIONS=0)
    # SDL's browser backend needs explicit WebGL proxying for a blocking game loop on an application
    # pthread.
    set(SDL_PATCH "${CMAKE_CURRENT_SOURCE_DIR}/sdl2-wasm.patch")
    set(SDL_SHARED
        OFF
        CACHE BOOL "" FORCE)
    set(SDL_STATIC
        ON
        CACHE BOOL "" FORCE)
    set(SDL_ATOMIC
        ON
        CACHE BOOL "" FORCE)
    set(SDL_PTHREADS
        ON
        CACHE BOOL "" FORCE)
  endif()
  # A changed platform patch needs pristine sources in existing build trees.
  if(SDL_PATCH)
    file(SHA256 "${SDL_PATCH}" SDL_PATCH_HASH)
    set(SDL_PATCH_COMMAND patch -p1 -i "${SDL_PATCH}")
  else()
    set(SDL_PATCH_HASH pristine)
    set(SDL_PATCH_COMMAND "")
  endif()
  set(SDL_SOURCE_DIR "${CMAKE_BINARY_DIR}/_deps/sdl2-${SDL_PATCH_HASH}-src")
  FetchContent_Declare(
    SDL2
    SOURCE_DIR "${SDL_SOURCE_DIR}"
    # Keep the pristine archive for release sources, before platform patches.
    DOWNLOAD_DIR "${RANGERS_SOURCE_ROOT}/.local/downloads"
    DOWNLOAD_NAME SDL2.zip
    URL https://codeload.github.com/libsdl-org/SDL/zip/refs/tags/release-2.32.10
    URL_HASH
      SHA512=001738b610b42a8f8badfd6af3402f0a1a8601034adef0b8c702dd2b1951dc1b71b733a6779d97499b6f7314d226ec0c8dcffeb753f35a5c51e995ca20bdd459
    PATCH_COMMAND ${SDL_PATCH_COMMAND})
  set(SDL_TEST
      OFF
      CACHE BOOL "" FORCE)
  set(SDL_TESTS
      OFF
      CACHE BOOL "" FORCE)
  FetchContent_MakeAvailable(SDL2)
  if(ANDROID)
    set_target_properties(SDL2 PROPERTIES LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")
    add_library(main SHARED "${CMAKE_CURRENT_SOURCE_DIR}/../platform/android/main.cpp")
    target_compile_features(main PRIVATE cxx_std_17)
    target_link_libraries(main PRIVATE SDL2::SDL2 dl log)
    target_link_options(main PRIVATE "-Wl,--no-undefined")
    set_target_properties(main PROPERTIES LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")
  elseif(WIN32)
    set_target_properties(SDL2 PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")
  else()
    set_target_properties(SDL2-static PROPERTIES ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")
  endif()
endif()
# SDL-only builds still import CPU image functions from sr_gpu. On PE and ELF a shared library gives
# C++ objects normal runtime initialization even though FPC handles executable startup.
if(WIN32
   OR ANDROID
   OR CMAKE_SYSTEM_NAME STREQUAL "Linux")
  add_library(sr_gpu SHARED)
  target_link_options(sr_gpu PRIVATE -Wl,--no-undefined -Wl,--gc-sections)
else()
  add_library(sr_gpu STATIC)
endif()
if(WIN32)
  set_target_properties(sr_gpu PROPERTIES PREFIX "")
endif()
add_subdirectory(okgf)

# Xvid shares initialization between the codec entry points. Build the portable C core without
# plugins or assembly and let the linker discard the hidden encoder functions.
if(NOT EXISTS "${XVID_SRC}/xvid.c")
  message(FATAL_ERROR "Set XVID_SRC to the Xvid src directory or use tools/build.py")
endif()
file(GLOB XVID_SOURCES "${XVID_SRC}/*.c" "${XVID_SRC}/*/*.c")
list(FILTER XVID_SOURCES EXCLUDE REGEX "/plugins/[^/]+$")

add_library(sr_video OBJECT gpu/sr_video.c ${XVID_SOURCES})
# Xvid declares its own bool, which conflicts with the C23 keyword.
set_target_properties(
  sr_video
  PROPERTIES C_STANDARD 11
             POSITION_INDEPENDENT_CODE YES
             C_VISIBILITY_PRESET hidden)
math(EXPR XVID_BITS "${CMAKE_SIZEOF_VOID_P} * 8")
target_include_directories(sr_video PRIVATE "${XVID_SRC}")
target_compile_definitions(sr_video PRIVATE ARCH_IS_GENERIC ARCH_IS_${XVID_BITS}BIT)
target_compile_options(sr_video PRIVATE -Os -fno-strict-aliasing -ffunction-sections
                                        -fdata-sections)
if(NINTENDO_SWITCH)
  target_compile_options(sr_video PRIVATE -include
                                          "${RANGERS_SOURCE_ROOT}/platform/switch/xvid_config.h")
endif()
target_link_libraries(sr_gpu PRIVATE sr_image sr_video)

if(RANGERS_MATRIX)
  if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/matrix/MatrixGame/Hosted/CMakeLists.txt")
    message(FATAL_ERROR "Initialize MatrixGame with git submodule update --init native/matrix")
  endif()
  if(NOT TARGET SDL2::SDL2)
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(SDL2 REQUIRED IMPORTED_TARGET sdl2>=2.26)
    add_library(SDL2::SDL2 ALIAS PkgConfig::SDL2)
  endif()
  add_subdirectory(matrix/MatrixGame/Hosted matrix)
  set_target_properties(MatrixHosted PROPERTIES ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")

  target_sources(sr_gpu PRIVATE gpu/sr_graphics.cpp)
  get_target_property(graphics_type sr_gpu TYPE)
  if(graphics_type STREQUAL "SHARED_LIBRARY")
    target_link_libraries(sr_gpu PRIVATE -Wl,--whole-archive MatrixHosted -Wl,--no-whole-archive)
  endif()
  target_link_libraries(
    sr_gpu
    PUBLIC MatrixRenderAPI
    PRIVATE SDL2::SDL2)
  target_compile_features(sr_gpu PRIVATE cxx_std_17)
  set_target_properties(
    sr_gpu
    PROPERTIES CXX_VISIBILITY_PRESET hidden
               C_VISIBILITY_PRESET hidden
               VISIBILITY_INLINES_HIDDEN YES)
  if(APPLE)
    target_sources(sr_gpu PRIVATE gpu/sr_gpu_metal.m)
    target_link_libraries(sr_gpu PRIVATE "-framework Foundation" "-framework Metal"
                                         "-framework QuartzCore")
  else()
    target_sources(sr_gpu PRIVATE gpu/sr_gpu.c)
  endif()
  if(WIN32)
    target_link_libraries(sr_gpu PRIVATE d3d11 dxgi d3dcompiler)
    target_link_options(sr_gpu PRIVATE -static-libstdc++)
  elseif(ANDROID)
    target_link_libraries(sr_gpu PRIVATE GLESv3 EGL log android)
  elseif(NOT EMSCRIPTEN AND NOT APPLE)
    find_package(OpenGL REQUIRED)
    target_link_libraries(sr_gpu PRIVATE OpenGL::GL)
  endif()

  if(NOT
     (ANDROID
      OR EMSCRIPTEN
      OR CMAKE_SYSTEM_NAME STREQUAL "iOS"))
    add_executable(sr_gpu_test EXCLUDE_FROM_ALL gpu/tests/screen.cpp)
    target_compile_features(sr_gpu_test PRIVATE cxx_std_17)
    target_compile_definitions(sr_gpu_test PRIVATE SR_GPU_IMPORT)
    target_link_libraries(sr_gpu_test PRIVATE sr_gpu SDL2::SDL2)
    if(WIN32)
      target_link_options(sr_gpu_test PRIVATE -static-libstdc++)
    endif()
  endif()
endif()
