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
set(OKGF_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../vendor/okgf")
if(NOT EXISTS "${OKGF_ROOT}/CMakeLists.txt")
  message(FATAL_ERROR "Initialize dependencies with: git submodule update --init --recursive")
endif()
# Use host arithmetic for graphics on every target. FORCE also updates existing build directories
# that previously selected EXACT on x86.
set(OKGF_MATH_BACKEND
    NATIVE
    CACHE STRING "OKGF arithmetic backend" FORCE)
add_subdirectory("${OKGF_ROOT}" okgf)
set_target_properties(
  okgf
  PROPERTIES LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}"
             RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}"
             ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")
if(APPLE)
  set_target_properties(okgf PROPERTIES BUILD_WITH_INSTALL_NAME_DIR YES INSTALL_NAME_DIR "@rpath")
endif()

if(RANGERS_MATRIX)
  if(NOT EXISTS "${MATRIXGAME_ROOT}/MatrixGame/Hosted/CMakeLists.txt")
    message(FATAL_ERROR "Set MATRIXGAME_ROOT to the MatrixGame source directory")
  endif()
  add_compile_options("-ffile-prefix-map=${MATRIXGAME_ROOT}=./MatrixGame")
  if(NOT TARGET SDL2::SDL2)
    find_package(PkgConfig REQUIRED)
    pkg_check_modules(SDL2 REQUIRED IMPORTED_TARGET sdl2>=2.26)
    add_library(SDL2::SDL2 ALIAS PkgConfig::SDL2)
  endif()
  add_subdirectory("${MATRIXGAME_ROOT}/MatrixGame/Hosted" matrix)
  set_target_properties(MatrixHosted PROPERTIES ARCHIVE_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}")

  if(APPLE OR EMSCRIPTEN)
    # dyld and Emscripten initialize C++ statics in the main program.
    add_library(sr_gpu STATIC gpu/sr_graphics.cpp)
  else()
    # FPC supplies its own executable startup. Keep C++ constructors and destructors in a library
    # with a normal C runtime entry point instead.
    add_library(sr_gpu SHARED gpu/sr_graphics.cpp)
    target_link_libraries(sr_gpu PRIVATE -Wl,--whole-archive MatrixHosted -Wl,--no-whole-archive)
    target_link_options(sr_gpu PRIVATE -Wl,--no-undefined)
  endif()
  target_include_directories(sr_gpu PUBLIC "${MATRIXGAME_ROOT}/ThirdParty/sokol"
                                           "${MATRIXGAME_ROOT}/MatrixLib/Platform/include")
  target_link_libraries(sr_gpu PRIVATE SDL2::SDL2)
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
    set_target_properties(sr_gpu PROPERTIES PREFIX "")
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
