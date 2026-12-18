#include "okgf.h"
#include "okgf_internal.h"
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

/* Original: 0x1005EF10. Signature sniffing only. HD dispatches PSDs by channel
 * count at offset 12. Both one- and two-channel planet maps use indexed color
 * mode at offset 24, but the latter carry a second byte per texel. */
static OkgfImageKind identify(const void *source, int32_t source_size) {
    const uint8_t *s = source;
    if (source_size < 34)
        return OKGF_IMAGE_UNKNOWN;
    if (s[0] == 'B' && s[1] == 'M' && okgf_load32(s + 14) == 40)
        return okgf_load32(s + 28) < 24 ? OKGF_IMAGE_INDEXED_BMP : OKGF_IMAGE_BMP;
    if (okgf_load32(s) == UINT32_C(0xE0FFD8FF) && okgf_load32(s + 4) == UINT32_C(0x464A1000) &&
        s[8] == 'I' && s[9] == 'F')
        return OKGF_IMAGE_JPEG;
    if (okgf_load32(s) == UINT32_C(0x474E5089))
        return OKGF_IMAGE_PNG;
    if (okgf_load32(s) == UINT32_C(0x53504238)) {
        switch ((unsigned)s[12] * 256 + s[13]) {
        case 1:
            return OKGF_IMAGE_GRAYSCALE_PSD;
        case 2:
            return OKGF_IMAGE_INDEXED_PSD;
        case 3:
            return OKGF_IMAGE_RGB_PSD;
        case 4:
            return OKGF_IMAGE_CMYK_PSD;
        }
    }
    return OKGF_IMAGE_UNKNOWN;
}

static void output32(int32_t *output, int32_t value) {
    memcpy(output, &value, 4);
}
static OkgfReadContext *allocate_context(const void *source, int32_t size) {
    OkgfReadContext *context = calloc(1, sizeof(*context));
    if (context)
        context->image_kind = identify(source, size);
    return context;
}
static OkgfReadContext *finish_begin(OkgfReadContext *context, int32_t *width, int32_t *height) {
    if (!context->codec_context) {
        free(context);
        return NULL;
    }
    memcpy(&context->width, width, 4);
    memcpy(&context->height, height, 4);
    return context;
}
OkgfReadContext *OKGF_CALL OKGF_ReadStart_Buf(const void *source, int32_t source_size,
                                              int32_t *width, int32_t *height) {
    OkgfReadContext *context = allocate_context(source, source_size);
    if (!context)
        return NULL;
    switch (context->image_kind) {
    case OKGF_IMAGE_BMP:
        context->codec_context = OKGR_ReadStart_BMP_Buf(source, source_size, width, height);
        break;
    case OKGF_IMAGE_INDEXED_BMP:
        context->codec_context =
            OKGR_ReadStart_BMPPAL_Buf(source, source_size, width, height, &context->palette_count);
        break;
    case OKGF_IMAGE_JPEG:
        context->codec_context = OKGR_ReadStart_JPEG_Buf(source, source_size, width, height);
        break;
    case OKGF_IMAGE_PNG:
        context->codec_context = OKGR_ReadStart_PNG_Buf(source, source_size, width, height);
        break;
    case OKGF_IMAGE_RGB_PSD:
    case OKGF_IMAGE_CMYK_PSD:
        context->codec_context = OKGR_ReadStart_PSD_Buf(source, source_size, width, height);
        break;
    case OKGF_IMAGE_INDEXED_PSD:
    case OKGF_IMAGE_GRAYSCALE_PSD:
        context->codec_context =
            OKGR_ReadStart_PSDPAL_Buf(source, source_size, width, height, &context->palette_count);
        break;
    default:
        break;
    }
    return finish_begin(context, width, height);
}
OkgfReadContext *OKGF_CALL OKGF_ReadStartPal_Buf(const void *source, int32_t source_size,
                                                 int32_t *width, int32_t *height,
                                                 int32_t *palette_count, int32_t *bytes_per_pixel) {
    OkgfReadContext *context = allocate_context(source, source_size);
    if (!context)
        return NULL;
    if (context->image_kind == OKGF_IMAGE_PNG) {
        context->codec_context =
            OKGR_ReadStart_PNGPAL_Buf(source, source_size, width, height, palette_count);
        output32(bytes_per_pixel, 1);
    } else if (context->image_kind == OKGF_IMAGE_GRAYSCALE_PSD ||
               context->image_kind == OKGF_IMAGE_INDEXED_PSD) {
        output32(bytes_per_pixel, context->image_kind == OKGF_IMAGE_INDEXED_PSD ? 2 : 1);
        context->codec_context =
            OKGR_ReadStart_PSDPAL_Buf(source, source_size, width, height, palette_count);
    }
    return finish_begin(context, width, height);
}
static int32_t finish_read(OkgfReadContext *context, int32_t success) {
    /* Successful codec reads already consumed their context. Failed game-facing reads must
     * also release it: the game discards its pointer before checking the return value. */
    if (success)
        context->codec_context = NULL;
    okgf_cancel_read(context);
    return success;
}
void OKGF_CALL okgf_cancel_read(OkgfReadContext *context) {
    if (!context)
        return;
    switch (context->image_kind) {
    case OKGF_IMAGE_BMP:
    case OKGF_IMAGE_INDEXED_BMP:
        okgf_cancel_read_bmp(context->codec_context);
        break;
    case OKGF_IMAGE_JPEG:
        okgf_cancel_read_jpeg(context->codec_context);
        break;
    case OKGF_IMAGE_PNG:
        okgf_cancel_read_png(context->codec_context);
        break;
    case OKGF_IMAGE_INDEXED_PSD:
    case OKGF_IMAGE_GRAYSCALE_PSD:
    case OKGF_IMAGE_RGB_PSD:
    case OKGF_IMAGE_CMYK_PSD:
        okgf_cancel_read_psd(context->codec_context);
        break;
    default:
        break;
    }
    free(context);
}
int32_t OKGF_CALL OKGF_ReadPal(OkgfReadContext *context, void *pixels, int32_t pitch_bytes,
                               void *palette_rgba) {
    int32_t success;
    if (context->image_kind == OKGF_IMAGE_PNG)
        success = OKGF_Read_PNGPAL(context->codec_context, pixels, pitch_bytes, palette_rgba);
    else if (context->image_kind == OKGF_IMAGE_GRAYSCALE_PSD ||
             context->image_kind == OKGF_IMAGE_INDEXED_PSD)
        success = OKGF_Read_PSDPAL(context->codec_context, pixels, pitch_bytes, palette_rgba);
    else
        return finish_read(context, 0);
    return finish_read(context, success);
}

int32_t OKGF_CALL OKGF_Read(OkgfReadContext *context, void *pixels, int32_t pitch_bytes,
                            int32_t bpp) {
    int32_t width = context->width, height = context->height;
    if (width <= 0 || height <= 0 || bpp < 1 || bpp > 4 || width > pitch_bytes / bpp)
        return finish_read(context, 0);
    OkgfImageKind kind = context->image_kind;
    void *codec = context->codec_context;
    if (kind == OKGF_IMAGE_PNG && bpp >= 3)
        return finish_read(context, OKGF_Read_PNG(codec, pixels, pitch_bytes, bpp));
    if (kind == OKGF_IMAGE_JPEG && ((OkgfJpegReadContext *)codec)->channels != 3)
        return finish_read(context, 0);
    if (bpp == 3) {
        if (kind == OKGF_IMAGE_JPEG)
            return finish_read(context, OKGF_Read_JPEG(codec, pixels, pitch_bytes));
        if (kind == OKGF_IMAGE_BMP)
            return finish_read(context, OKGF_Read_BMP(codec, pixels, pitch_bytes));
        if (kind == OKGF_IMAGE_RGB_PSD)
            return finish_read(context, OKGF_Read_PSD(codec, pixels, pitch_bytes));
    }
    uint8_t palette[1024] = {0};
    /* The two-channel PSD path returns packed index and light/opacity bytes. */
    if (kind == OKGF_IMAGE_INDEXED_PSD)
        return finish_read(context,
                           bpp == 2 && OKGF_Read_PSDPAL(codec, pixels, pitch_bytes, palette));
    int indexed = kind == OKGF_IMAGE_INDEXED_BMP || kind == OKGF_IMAGE_GRAYSCALE_PSD;
    int channels = indexed ? 1 : kind == OKGF_IMAGE_CMYK_PSD ? 4 : 3;
    if ((size_t)width > SIZE_MAX / (size_t)height / (unsigned)channels ||
        width > INT32_MAX / channels || context->palette_count > 256)
        return finish_read(context, 0);
    uint8_t *decoded = malloc((size_t)width * height * channels);
    if (!decoded)
        return finish_read(context, 0);
    int32_t success = 0;
    switch (kind) {
    case OKGF_IMAGE_PNG:
        success = OKGF_Read_PNG(codec, decoded, width * 3, 3);
        break;
    case OKGF_IMAGE_BMP:
        success = OKGF_Read_BMP(codec, decoded, width * 3);
        break;
    case OKGF_IMAGE_INDEXED_BMP:
        success = OKGF_Read_BMPPAL(codec, decoded, width, palette);
        break;
    case OKGF_IMAGE_JPEG:
        success = OKGF_Read_JPEG(codec, decoded, width * 3);
        break;
    case OKGF_IMAGE_RGB_PSD:
    case OKGF_IMAGE_CMYK_PSD:
        success = OKGF_Read_PSD(codec, decoded, width * channels);
        break;
    case OKGF_IMAGE_GRAYSCALE_PSD:
        success = OKGF_Read_PSDPAL(codec, decoded, width, palette);
        break;
    default:
        break;
    }
    if (success) {
        for (int32_t y = 0; y < height; ++y) {
            uint8_t *dest = (uint8_t *)pixels + (ptrdiff_t)y * pitch_bytes;
            for (int32_t x = 0; x < width; ++x, dest += bpp) {
                const uint8_t *rgb = decoded + ((size_t)y * width + x) * channels;
                if (indexed)
                    rgb = palette + (kind == OKGF_IMAGE_INDEXED_BMP ? 3 : 4) * *rgb;
                if (bpp == 1)
                    *dest = rgb[0];
                else if (bpp == 2)
                    okgf_store16(dest, (uint16_t)((rgb[0] & 248u) << 8 | (rgb[1] & 252u) << 3 |
                                                  rgb[2] >> 3));
                else if (bpp == 3)
                    memcpy(dest, rgb, 3);
                else {
                    dest[0] = rgb[2];
                    dest[1] = rgb[1];
                    dest[2] = rgb[0];
                    dest[3] = channels == 4 ? rgb[3] : 0;
                }
            }
        }
    }
    free(decoded);
    return finish_read(context, success);
}
