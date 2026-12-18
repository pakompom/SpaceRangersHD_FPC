add_library(sr_image OBJECT)
set_target_properties(sr_image PROPERTIES POSITION_INDEPENDENT_CODE YES C_VISIBILITY_PRESET hidden)
target_sources(
  sr_image
  PRIVATE src/pixels.c
          src/lines.c
          src/alpha_buffers.c
          src/rle.c
          src/delta.c
          src/rotation.c
          src/planet.c
          src/planet_build.c
          src/shapes.c
          src/rescale.c
          src/bmp_read.c
          src/image_write.c
          src/png_read.c
          src/jpeg_read.c
          src/psd_read.c
          src/image_read.c
          src/inflate.c)
target_include_directories(sr_image PRIVATE include src)
target_compile_features(sr_image PRIVATE c_std_11)
target_compile_options(sr_image PRIVATE -Wall -Wextra -Wpedantic -Werror -fno-fast-math
                                        -ffp-contract=off)
if(EMSCRIPTEN)
  target_compile_options(sr_image PRIVATE -sUSE_LIBJPEG=1 -sUSE_LIBPNG=1 -sUSE_ZLIB=1)
else()
  find_package(JPEG REQUIRED)
  find_package(PNG REQUIRED)
  find_package(ZLIB REQUIRED)
  target_link_libraries(sr_image PUBLIC JPEG::JPEG PNG::PNG ZLIB::ZLIB)
  if(UNIX AND NOT APPLE)
    target_link_libraries(sr_image PUBLIC m)
  endif()
endif()
