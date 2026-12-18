#include "okgf.h"
#include "okgf_internal.h"
#include <stddef.h>
#include <string.h>

/* Clipping uses x86 integer wrap and shift rules. Signed division truncates toward zero;
 * inputs must avoid zero divisors and quotient overflow. */
static int32_t mul32(int32_t a, int32_t b) {
    return okgf_signed32((uint32_t)a * (uint32_t)b);
}
static int32_t sar16(int32_t x) {
    return okgf_signed32(((uint32_t)x >> 16) | (x < 0 ? UINT32_C(0xFFFF0000) : 0));
}
static unsigned outcode(int32_t x, int32_t y, const OkgfRect *r) {
    return (x < r->left ? 1u : 0u) | (y < r->top ? 2u : 0u) | (x >= r->right ? 4u : 0u) |
           (y >= r->bottom ? 8u : 0u);
}

/* Packed unsigned arithmetic allows carries between channels. Clipping can swap coordinates
 * without swapping endpoint colors. */
static uint32_t interpolate_color(uint32_t a, uint32_t b, int32_t t) {
    uint32_t f = (uint32_t)t;
    uint32_t blue = (a & 255) + ((f * ((b & 255) - (a & 255))) >> 16);
    uint32_t green = (a & 0xFF00) + (((f * (((b >> 8) & 255) - ((a >> 8) & 255))) >> 8) & 0xFFFF00);
    uint32_t red = (a & 0xFF0000) + ((f * (((b >> 16) & 255) - ((a >> 16) & 255))) & 0xFFFF0000);
    uint32_t alpha = (a & 0xFF000000) + (((f * ((b >> 24) - (a >> 24))) & 0xFF0000) << 8);
    return blue | green | red | alpha;
}

static int32_t clip_line(int32_t *px1, int32_t *py1, int32_t *px2, int32_t *py2, uint32_t *pc1,
                         uint32_t *pc2, const OkgfRect *r) {
    int32_t x, y, x2, y2;
    uint32_t c = 0, c2 = 0;
    OkgfRect bounds;
    memcpy(&x, (const void *)px1, sizeof(x));
    memcpy(&y, (const void *)py1, sizeof(y));
    memcpy(&x2, (const void *)px2, sizeof(x2));
    memcpy(&y2, (const void *)py2, sizeof(y2));
    memcpy(&bounds, (const void *)r, sizeof(bounds));
    r = &bounds;
    if (pc1) {
        memcpy(&c, (const void *)pc1, sizeof(c));
        memcpy(&c2, (const void *)pc2, sizeof(c2));
    }
    for (;;) {
        unsigned first = outcode(x, y, r), second = outcode(x2, y2, r);
        if (first & second)
            return 0;
        if (!(first | second))
            break;
        if (!first) {
            int32_t tmp = x;
            x = x2;
            x2 = tmp;
            tmp = y;
            y = y2;
            y2 = tmp;
            first = second;
        }
        int horizontal = (first & 1) || (!(first & 2) && (first & 4));
        int32_t edge = first & 1   ? r->left
                       : first & 2 ? r->top
                       : first & 4 ? okgf_sub32(r->right, 1)
                                   : okgf_sub32(r->bottom, 1);
        int32_t distance = okgf_sub32(edge, horizontal ? x : y);
        int32_t divisor = horizontal ? okgf_sub32(x2, x) : okgf_sub32(y2, y);
        int32_t other = horizontal ? okgf_sub32(y2, y) : okgf_sub32(x2, x);
        int32_t delta;
        if (pc1) {
            int32_t t = okgf_signed32((uint32_t)distance << 16) / divisor;
            delta = sar16(mul32(t, other));
            c = interpolate_color(c, c2, t);
        } else {
            delta = mul32(other, distance) / divisor;
        }
        if (horizontal) {
            x = edge;
            y = okgf_add32(y, delta);
        } else {
            y = edge;
            x = okgf_add32(x, delta);
        }
    }
    memcpy((void *)px1, &x, sizeof(x));
    memcpy((void *)py1, &y, sizeof(y));
    memcpy((void *)px2, &x2, sizeof(x2));
    memcpy((void *)py2, &y2, sizeof(y2));
    if (pc1) {
        memcpy((void *)pc1, &c, sizeof(c));
        memcpy((void *)pc2, &c2, sizeof(c2));
    }
    return 1;
}
int32_t OKGF_CALL OKGR_Line_Clip(int32_t *x1, int32_t *y1, int32_t *x2, int32_t *y2,
                                 const OkgfRect *clip) {
    return clip_line(x1, y1, x2, y2, NULL, NULL, clip);
}
int32_t OKGF_CALL OKGR_LineColor_Clip(int32_t *x1, int32_t *y1, uint32_t *c1, int32_t *x2,
                                      int32_t *y2, uint32_t *c2, const OkgfRect *clip) {
    return clip_line(x1, y1, x2, y2, c1, c2, clip);
}
