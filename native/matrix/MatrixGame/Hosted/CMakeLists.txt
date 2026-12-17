# One archive for native and Emscripten hosts. The embedding application
# provides the Sokol implementation, the window, and the final link step.
get_filename_component(root "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
set(game "${root}/MatrixGame")
set(lib "${root}/MatrixLib")

# The host and battle engine exchange Sokol handles through RenderTarget.h.
# Both the real device and the test backend must use the same definitions.
add_library(MatrixRenderAPI INTERFACE)
target_include_directories(MatrixRenderAPI INTERFACE
    "${lib}/Platform/include" "${root}/../../vendor/sokol")

file(GLOB sources CONFIGURE_DEPENDS
    "${game}/Hosted/*.cpp"
    "${game}/Audio/*.cpp"
    "${game}/Input/*.cpp"
    "${game}/Resources/*.cpp"
    "${game}/src/*.cpp"
    "${game}/src/Effects/*.cpp"
    "${game}/src/Interface/*.cpp"
    "${game}/src/Logic/*.cpp"
    "${lib}/3G/*.cpp"
    "${lib}/Base/*.cpp"
    "${lib}/Bitmap/*.cpp"
    "${lib}/Render/*.cpp")
list(REMOVE_ITEM sources
    "${game}/src/MatrixGameDll.cpp"
    "${lib}/3G/DeviceState.cpp"
    "${lib}/Base/Registry.cpp")
add_library(MatrixHosted STATIC ${sources}
    "${lib}/Platform/src/File.cpp"
    "${lib}/Platform/src/Paths.cpp"
    "${lib}/Platform/src/Text.cpp")
set_target_properties(MatrixHosted PROPERTIES
    POSITION_INDEPENDENT_CODE ON
    CXX_EXTENSIONS OFF
    CXX_VISIBILITY_PRESET hidden
    VISIBILITY_INLINES_HIDDEN YES)
target_compile_features(MatrixHosted PRIVATE cxx_std_20)
target_compile_definitions(MatrixHosted PUBLIC MATRIX_HOSTED PRIVATE ASSERT_OFF NOMINMAX WIN32_LEAN_AND_MEAN)
if(CMAKE_CXX_COMPILER_ID MATCHES "Clang|GNU")
    # Legacy code type-puns vertex data and expects zero-filled scratch arrays.
    target_compile_options(MatrixHosted PRIVATE -fno-strict-aliasing -ffp-contract=off)
    if(NOT CMAKE_CXX_COMPILER_ID STREQUAL "GNU" OR CMAKE_CXX_COMPILER_VERSION VERSION_GREATER_EQUAL 12)
        target_compile_options(MatrixHosted PRIVATE -ftrivial-auto-var-init=zero)
    endif()
endif()
target_link_libraries(MatrixHosted PUBLIC MatrixRenderAPI)
target_include_directories(MatrixHosted PUBLIC "${game}/Hosted" PRIVATE
    "${game}" "${game}/src" "${game}/src/Interface" "${game}/src/Text"
    "${game}/Runtime" "${game}/Resources" "${game}/Input" "${game}/Audio"
    "${lib}/Base" "${lib}/Bitmap" "${lib}/3G" "${lib}/Render")
if(EMSCRIPTEN)
    target_compile_options(MatrixHosted PRIVATE -sUSE_LIBJPEG=1 -sUSE_LIBPNG=1 -sUSE_ZLIB=1)
else()
    if(NOT TARGET JPEG::JPEG)
        find_package(JPEG REQUIRED)
    endif()
    if(NOT TARGET PNG::PNG)
        find_package(PNG REQUIRED)
    endif()
    target_link_libraries(MatrixHosted PRIVATE JPEG::JPEG PNG::PNG ZLIB::ZLIB)
endif()
if(WIN32)
    target_link_libraries(MatrixHosted PRIVATE shell32 ole32 uuid gdi32 user32)
endif()

# SDL is optional for frame-driven hosts and tests. The SDL2 adapter borrows
# the embedding application's event pump and never creates a second window.
if(TARGET SDL2::SDL2)
    target_sources(MatrixHosted PRIVATE SDL2/Input.cpp SDL2/Runtime.cpp "${lib}/Window/src/Keys.cpp")
    target_include_directories(MatrixHosted PRIVATE "${lib}/Window/src")
    target_compile_definitions(MatrixHosted PRIVATE MATRIX_SDL2)
    target_link_libraries(MatrixHosted PRIVATE SDL2::SDL2)
endif()
