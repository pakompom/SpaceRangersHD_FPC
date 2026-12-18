#include "okgf.h"
#include "okgf_internal.h"
#include <png.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>

int32_t OKGF_CALL OKGF_Write_BMP_File(const char *filename, const void *pixels, int32_t pitch_bytes,
                                      int32_t width, int32_t height) {
    if (width <= 0 || height <= 0 || width > pitch_bytes / 4 ||
        (uint64_t)width * 4 * height > UINT32_MAX - 54)
        return 0;
    FILE *file = fopen(filename, "wb");
    if (!file)
        return 0;
    uint8_t header[54] = {'B', 'M'};
    uint32_t data_size = (uint32_t)width * 4 * (uint32_t)height;
    okgf_store32(header + 2, data_size + 54);
    okgf_store32(header + 10, 54);
    okgf_store32(header + 14, 40);
    okgf_store32(header + 18, (uint32_t)width);
    okgf_store32(header + 22, (uint32_t)height);
    header[26] = 1;
    okgf_store16(header + 28, 32);
    okgf_store32(header + 34, data_size);
    int success = fwrite(header, 1, sizeof(header), file) == sizeof(header);
    for (int32_t y = height; y > 0 && success; --y)
        success = fwrite((const uint8_t *)pixels + (ptrdiff_t)(y - 1) * pitch_bytes, 4,
                         (size_t)width, file) == (size_t)width;
    return fclose(file) == 0 && success;
}

int32_t OKGF_CALL OKGF_Write_PNG_File(const char *filename, const void *pixels, int32_t pitch_bytes,
                                      int32_t width, int32_t height) {
    if (width <= 0 || height <= 0 || width > pitch_bytes / 4)
        return 0;
    FILE *file = fopen(filename, "wb");
    if (!file)
        return 0;
    png_structp png = png_create_write_struct(PNG_LIBPNG_VER_STRING, NULL, NULL, NULL);
    png_infop info = png ? png_create_info_struct(png) : NULL;
    if (!info) {
        if (png)
            png_destroy_write_struct(&png, NULL);
        fclose(file);
        return 0;
    }
    if (setjmp(png_jmpbuf(png))) {
        png_destroy_write_struct(&png, &info);
        fclose(file);
        return 0;
    }
    png_init_io(png, file);
    png_set_IHDR(png, info, (png_uint_32)width, (png_uint_32)height, 8, PNG_COLOR_TYPE_RGBA,
                 PNG_INTERLACE_NONE, PNG_COMPRESSION_TYPE_BASE, PNG_FILTER_TYPE_BASE);
    png_write_info(png, info);
    png_set_bgr(png);
    for (int32_t y = 0; y < height; ++y)
        png_write_row(png, (png_const_bytep)pixels + (ptrdiff_t)y * pitch_bytes);
    png_write_end(png, info);
    png_destroy_write_struct(&png, &info);
    return fclose(file) == 0;
}
