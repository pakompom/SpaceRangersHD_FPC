#include "okgf.h"
#include "okgf_internal.h"
#include <stddef.h>

static uint16_t rgb565(const uint8_t *s) {
    return (uint16_t)((s[0] & 248u) << 8 | (s[1] & 252u) << 3 | s[2] >> 3);
}

void OKGF_CALL OKGF_ConvertRGBto565(const void *source, void *dest, int32_t pitch, int32_t w,
                                    int32_t h) {
    const uint8_t *s = source;
    uint8_t *d = dest;
    for (int32_t y = 0; y < h; ++y, d += pitch)
        for (int32_t x = 0; x < w; ++x, s += 3)
            okgf_store16(d + 2 * x, rgb565(s));
}

void OKGF_CALL OKGF_Convert565toBGRA(const void *source, int32_t sp, void *dest, int32_t dp,
                                     int32_t w, int32_t h) {
    const uint8_t *s = source;
    uint8_t *d = dest;
    for (int32_t y = 0; y < h; ++y, d += dp, s += sp)
        for (int32_t x = 0; x < w; ++x)
            okgf_store32(d + 4 * x, okgf_expand565(okgf_load16(s + 2 * x)));
}
