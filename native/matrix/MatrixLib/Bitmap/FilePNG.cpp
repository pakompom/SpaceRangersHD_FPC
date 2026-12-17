// MatrixGame - SR2 Planetary battles engine
// Copyright (C) 2012, Elemental Games, Katauri Interactive, CHK-Games
// Licensed under GPLv2 or any later version
// Refer to the LICENSE file included

#include "FilePNG.hpp"
#include <png.h>
#include <cstdlib>
#include <cstring>
#include <limits>
#include <new>

namespace {
// Mutable state lives on the heap: libpng errors use longjmp, so no C++
// exception or destructor may cross a libpng callback or a setjmp boundary.
struct Session {
    png_structp png{};
    png_infop info{};
    png_bytep* rows{};
    void* buffer{};
    std::size_t capacity{}, offset{};
    png_uint_32 height{};
};
void errorCallback(png_structp png, png_const_charp) { png_longjmp(png, 1); }
void warningCallback(png_structp, png_const_charp) {}
void readCallback(png_structp png, png_bytep bytes, png_size_t length) {
    auto* s = static_cast<Session*>(png_get_io_ptr(png));
    if (length > s->capacity - s->offset) png_error(png, "Truncated PNG");
    std::memcpy(bytes, static_cast<const unsigned char*>(s->buffer) + s->offset, length);
    s->offset += length;
}
void writeCallback(png_structp png, png_bytep bytes, png_size_t length) {
    auto* s = static_cast<Session*>(png_get_io_ptr(png));
    if (length > std::size_t(INT32_MAX) - s->offset) png_error(png, "PNG output too large");
    // Continue counting when the output buffer is too small. The caller retries
    // with the returned size, including when a chunk ends exactly at capacity.
    if (s->buffer && s->offset <= s->capacity && length <= s->capacity - s->offset)
        std::memcpy(static_cast<unsigned char*>(s->buffer) + s->offset, bytes, length);
    s->offset += length;
}
void destroy(Session* s, bool writing = false) {
    if (!s) return;
    std::free(s->rows);
    if (s->png) {
        if (writing) png_destroy_write_struct(&s->png, &s->info);
        else png_destroy_read_struct(&s->png, &s->info, nullptr);
    }
    delete s;
}
}

namespace FilePNG {
uintptr_t ReadStart_Buf(void* buffer, uint32_t length, uint32_t* width, uint32_t* height,
                        uint32_t* paletteCount, uint32_t* format) {
    if (!buffer || !length || !width || !height || !paletteCount || !format) return 0;
    auto* s = new (std::nothrow) Session;
    if (!s) return 0;
    s->buffer = buffer; s->capacity = length;
    s->png = png_create_read_struct(PNG_LIBPNG_VER_STRING, nullptr, errorCallback, warningCallback);
    if (!s->png) { destroy(s); return 0; }
    if (setjmp(png_jmpbuf(s->png))) { destroy(s); return 0; }
    s->info = png_create_info_struct(s->png);
    if (!s->info) png_error(s->png, "Out of memory");
    png_set_read_fn(s->png, s, readCallback);
    png_read_info(s->png, s->info);
    const auto color = png_get_color_type(s->png, s->info);
    png_set_strip_16(s->png);
    if (color == PNG_COLOR_TYPE_PALETTE) png_set_palette_to_rgb(s->png);
    if (color == PNG_COLOR_TYPE_GRAY && png_get_bit_depth(s->png, s->info) < 8)
        png_set_expand_gray_1_2_4_to_8(s->png);
    const bool transparent = png_get_valid(s->png, s->info, PNG_INFO_tRNS) != 0;
    if (transparent) png_set_tRNS_to_alpha(s->png);
    if (color == PNG_COLOR_TYPE_GRAY_ALPHA || (color == PNG_COLOR_TYPE_GRAY && transparent))
        png_set_gray_to_rgb(s->png);
    png_set_interlace_handling(s->png);
    // Preserve sample values. Gamma correction belongs to a defined rendering
    // policy, not an implicit image-decoder color-space conversion.
    png_read_update_info(s->png, s->info);
    *width = png_get_image_width(s->png, s->info);
    s->height = *height = png_get_image_height(s->png, s->info);
    *paletteCount = 0;
    switch (png_get_color_type(s->png, s->info)) {
        case PNG_COLOR_TYPE_GRAY: *format = 1; break;
        case PNG_COLOR_TYPE_RGB: *format = 2; break;
        case PNG_COLOR_TYPE_RGB_ALPHA: *format = 3; break;
        default: png_error(s->png, "Unsupported PNG color type");
    }
    // CBitmap currently uses signed 32-bit dimensions, pitches and allocation sizes.
    const auto rowBytes = png_get_rowbytes(s->png, s->info);
    if (!*width || !*height || rowBytes > INT32_MAX || *height > INT32_MAX / rowBytes)
        png_error(s->png, "PNG dimensions exceed bitmap capacity");
    return reinterpret_cast<uintptr_t>(s);
}

void ReadCancel(uintptr_t id) { destroy(reinterpret_cast<Session*>(id)); }

uint32_t Read(uintptr_t id, void* buffer, uint32_t stride, uint32_t*) {
    auto* s = reinterpret_cast<Session*>(id);
    if (!s) return 0;
    if (setjmp(png_jmpbuf(s->png))) { destroy(s); return 0; }
    if (!buffer || png_get_rowbytes(s->png, s->info) > stride ||
        s->height > std::numeric_limits<std::size_t>::max() / stride)
        png_error(s->png, "Invalid PNG destination");
    s->rows = static_cast<png_bytep*>(std::calloc(s->height, sizeof(png_bytep)));
    if (!s->rows) png_error(s->png, "Out of memory");
    for (png_uint_32 y = 0; y < s->height; ++y)
        s->rows[y] = static_cast<png_bytep>(buffer) + std::size_t(y) * stride;
    png_read_image(s->png, s->rows);
    png_read_end(s->png, s->info);
    destroy(s);
    return 1;
}

int Write(void* output, int capacity, void* buffer, uint32_t stride, uint32_t width,
          uint32_t height, uint32_t bytesPerPixel, int swapRedBlue) {
    if (capacity < 0 || !buffer || !width || !height || bytesPerPixel < 1 || bytesPerPixel > 4 ||
        uint64_t(width) * bytesPerPixel > stride ||
        height > std::numeric_limits<std::size_t>::max() / stride) return 0;
    auto* s = new (std::nothrow) Session;
    if (!s) return 0;
    s->buffer = output; s->capacity = static_cast<std::size_t>(capacity);
    s->png = png_create_write_struct(PNG_LIBPNG_VER_STRING, nullptr, errorCallback, warningCallback);
    if (!s->png) { destroy(s, true); return 0; }
    if (setjmp(png_jmpbuf(s->png))) { destroy(s, true); return 0; }
    s->info = png_create_info_struct(s->png);
    if (!s->info) png_error(s->png, "Out of memory");
    png_set_write_fn(s->png, s, writeCallback, nullptr);
    constexpr int colorTypes[] = {PNG_COLOR_TYPE_GRAY, PNG_COLOR_TYPE_GRAY_ALPHA,
                                   PNG_COLOR_TYPE_RGB, PNG_COLOR_TYPE_RGB_ALPHA};
    png_set_IHDR(s->png, s->info, width, height, 8, colorTypes[bytesPerPixel - 1],
                 PNG_INTERLACE_NONE, PNG_COMPRESSION_TYPE_BASE, PNG_FILTER_TYPE_BASE);
    png_write_info(s->png, s->info);
    if (swapRedBlue) png_set_bgr(s->png);
    s->rows = static_cast<png_bytep*>(std::calloc(height, sizeof(png_bytep)));
    if (!s->rows) png_error(s->png, "Out of memory");
    for (uint32_t y = 0; y < height; ++y)
        s->rows[y] = static_cast<png_bytep>(buffer) + std::size_t(y) * stride;
    png_write_image(s->png, s->rows);
    png_write_end(s->png, s->info);
    const auto written = static_cast<int>(s->offset);
    destroy(s, true);
    return written;
}
}
