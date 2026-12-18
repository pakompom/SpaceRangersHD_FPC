#include "okgf.h"
#include "okgf_internal.h"
#include <stddef.h>

void OKGF_CALL OKGR_AlphaSimpleBuf_Draw_16(OKGF_RECT_ARGS) {
    const uint8_t *src =
        (const uint8_t *)source + (ptrdiff_t)source_y * source_pitch + (ptrdiff_t)source_x * 4;
    uint8_t *dst = (uint8_t *)dest + (ptrdiff_t)dest_y * dest_pitch + 2 * (ptrdiff_t)dest_x;
    for (int32_t y = 0; y < height; ++y) {
        for (int32_t x = 0; x < width; ++x) {
            const uint8_t *p = src + 4 * x;
            unsigned a = p[3] >> 2;
            if (!a)
                continue;
            uint16_t color = (uint16_t)((p[2] >> 3) << 11 | (p[1] >> 2) << 5 | (p[0] >> 3));
            if (a >= 62)
                okgf_store16(dst + 2 * x, color);
            else
                OKGR_PixelAlpha_16(dst + 2 * x, color, p[3]);
        }
        dst += dest_pitch;
        src += source_pitch;
    }
}

/* Use alpha tables generated at 53-bit startup precision. Their truncation differs between the
 * lower and upper halves of the alpha range. Only bucket 63 bypasses the tables here. */
void OKGF_CALL OKGR_PixelAlpha_16(void *pixel, uint16_t color, uint8_t alpha) {
    uint8_t *p = pixel;
    unsigned a = alpha >> 2;
    if (a == 63) {
        okgf_store16(p, color);
        return;
    }
    okgf_store16(p, okgf_blend565_truncated(color, okgf_load16(p), a));
}
