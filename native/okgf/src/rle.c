#include "okgf.h"
#include "okgf_internal.h"
#include <stddef.h>

enum Layer { OPAQUE, PREMULTIPLIED, ALPHA, INDEXED, INDEXED_ALPHA, GLYPH_MASK, GLYPH_ALPHA };

// GI formats 2 and 3 store the background weight (0..63). RGB565 blending uses
// it directly. BGRA textures use straight color and opacity (63 - weight) << 2.
static uint32_t unpremultiply(uint16_t v, unsigned alpha) {
    unsigned r = (v >> 8) & 248, g = (v >> 3) & 252, b = (v & 31) << 3;
    if (alpha) {
        r = r * 255 / alpha;
        g = g * 255 / alpha;
        b = b * 255 / alpha;
    }
    return (uint8_t)b | (uint32_t)(uint8_t)g << 8 | (uint32_t)(uint8_t)r << 16 | alpha << 24;
}

static uint16_t scale565(uint16_t v, unsigned factor) {
    unsigned r = okgf_scale63_rounded((v >> 10) & 62, factor) >> 1;
    unsigned g = okgf_scale63_rounded((v >> 5) & 63, factor);
    unsigned b = okgf_scale63_rounded((v & 31) * 2, factor) >> 1;
    return (uint16_t)(r << 11 | g << 5 | b);
}

static void run565(uint8_t *d, const uint8_t *s, int n, enum Layer layer, const uint8_t *palette) {
    if (layer == OPAQUE) {
        memcpy(d, s, (size_t)n * 2);
    } else if (layer == PREMULTIPLIED) {
        // Original paired addition can carry into the next pixel. Only longer runs align first.
        if (n > 2 && ((uintptr_t)d & 3)) {
            okgf_store16(d, (uint16_t)(okgf_load16(d) + okgf_load16(s)));
            d += 2;
            s += 2;
            --n;
        }
        for (; n >= 2; n -= 2, d += 4, s += 4)
            okgf_store32(d, okgf_load32(d) + okgf_load32(s));
        if (n)
            okgf_store16(d, (uint16_t)(okgf_load16(d) + okgf_load16(s)));
    } else {
        for (; n; --n, ++s, d += 2) {
            if (layer == ALPHA)
                okgf_store16(d, scale565(okgf_load16(d), *s));
            else if (layer == INDEXED)
                okgf_store16(d, okgf_load16(palette + 2 * *s));
            else {
                uint32_t entry = okgf_load32(palette + 4 * *s);
                okgf_store16(d, (uint16_t)(entry + scale565(okgf_load16(d), entry >> 16)));
            }
        }
    }
}

static void run_bgra(uint8_t *d, const uint8_t *s, int n, enum Layer layer, const uint32_t *palette,
                     uint32_t color) {
    switch (layer) {
    case OPAQUE:
        for (; n; --n, d += 4, s += 2)
            okgf_store32(d, okgf_expand565(okgf_load16(s)));
        break;
    case PREMULTIPLIED:
        for (; n; --n, d += 4, s += 2)
            okgf_store32(d, unpremultiply(okgf_load16(s), d[3]));
        break;
    case ALPHA:
        for (; n; --n, d += 4)
            d[3] = (uint8_t)(252 - 4 * *s++);
        break;
    case INDEXED:
    case INDEXED_ALPHA:
        for (; n; --n, d += 4)
            okgf_store32(d, palette[*s++]);
        break;
    case GLYPH_MASK:
        for (; n; --n, d += 4)
            okgf_store32(d, color);
        break;
    case GLYPH_ALPHA:
        for (; n; --n, d += 4)
            okgf_store32(d, (color & 0xffffffu) | (uint32_t)*s++ << 24);
        break;
    }
}

// The 16-byte header counts command bytes only. Indexed planes insert a palette
// between header and commands. A zero or 0x80 ends a row. Other commands skip
// pixels (low bit range) or start a literal run (high bit set).
static int draw(void *dest, int pitch, int x, int y, const uint8_t *header, int size, int width,
                int height, enum Layer layer, const OkgfRect *clip, uint32_t color) {
    if (size < 16)
        return 0;
    unsigned w = okgf_load32(header + 4), h = okgf_load32(header + 8);
    if (w > (unsigned)width || h > (unsigned)height)
        return 0;
    if (clip && (x > clip->right || y > clip->bottom || (int64_t)x + w <= clip->left ||
                 (int64_t)y + h <= clip->top))
        return 1;
    const uint8_t *palette = header + 16;
    int output = clip && layer < GLYPH_MASK ? 2 : 4;
    int input = layer <= PREMULTIPLIED ? 2 : layer == GLYPH_MASK ? 0 : 1;
    unsigned count = header[12] ? header[12] : 256;
    int entry_size = layer == INDEXED ? 2 : layer == INDEXED_ALPHA ? 4 : 0;
    int prefix = 16 + entry_size * (int)count;
    unsigned bytes = okgf_load32(header);
    if (prefix > size || bytes > (unsigned)(size - prefix))
        return 0;
    uint32_t bgra[256];
    if (entry_size && output == 4) {
        for (unsigned i = 0; i < count; ++i) {
            if (layer == INDEXED)
                bgra[i] = okgf_expand565(okgf_load16(palette + 2 * i));
            else {
                uint32_t v = okgf_load32(palette + 4 * i);
                bgra[i] = unpremultiply((uint16_t)v, 252 - 4 * (v >> 16));
            }
        }
    }
    const uint8_t *s = header + prefix, *end = s + bytes;
    unsigned row = 0, col = 0;
    while (s < end) {
        unsigned cmd = *s++, n = cmd & 127;
        if (!n) {
            ++row;
            col = 0;
            continue;
        }
        if (row >= h || n > w - col)
            return 0;
        if (cmd & 128) {
            int len = (int)n * input;
            if (end - s < len)
                return 0;
            int64_t px = (int64_t)x + col, py = (int64_t)y + row;
            int lo = 0, hi = (int)n;
            if (clip) {
                if (py > clip->bottom)
                    break;
                if (py < clip->top || px > clip->right || px + n <= clip->left)
                    hi = 0;
                else {
                    if (px < clip->left)
                        lo = (int)(clip->left - px);
                    if (px + n > (int64_t)clip->right + 1)
                        hi = (int)(clip->right - px + 1);
                }
            }
            if (lo < hi) {
                if (entry_size && count < 256)
                    for (int i = lo; i < hi; ++i)
                        if (s[i] >= count)
                            return 0;
                uint8_t *d =
                    (uint8_t *)dest + (ptrdiff_t)py * pitch + (ptrdiff_t)(px + lo) * output;
                if (output == 2)
                    run565(d, s + lo * input, hi - lo, layer, palette);
                else
                    run_bgra(d, s + lo * input, hi - lo, layer, bgra, color);
            }
            s += len;
        }
        col += n;
    }
    return 1;
}

int32_t OKGF_CALL decode_gi_layer(void *dest, int32_t pitch, const void *source, int32_t size,
                                  int32_t width, int32_t height, int32_t layer) {
    if (width <= 0 || height <= 0 || (unsigned)layer > INDEXED_ALPHA)
        return 0;
    return draw(dest, pitch, 0, 0, source, size, width, height, (enum Layer)layer, NULL, 0);
}

int32_t OKGF_CALL draw_gi_layer_565(void *dest, int32_t pitch, int32_t x, int32_t y,
                                    const void *source, int32_t size, int32_t layer,
                                    const OkgfRect *clip) {
    if ((unsigned)layer > INDEXED_ALPHA)
        return 0;
    return draw(dest, pitch, x, y, source, size, INT32_MAX, INT32_MAX, (enum Layer)layer, clip, 0);
}

void OKGF_CALL OKGR_MaskBuf_DrawClip_DWORD(void *dest, int32_t pitch, int32_t x, int32_t y,
                                           const void *source, uint32_t color,
                                           const OkgfRect *clip) {
    draw(dest, pitch, x, y, source, INT32_MAX, INT32_MAX, INT32_MAX, GLYPH_MASK, clip, color);
}

void OKGF_CALL OKGR_TransBuf_FillAlphaClip_RGBA(void *dest, int32_t pitch, int32_t x, int32_t y,
                                                const void *source, const OkgfRect *clip,
                                                uint32_t color) {
    draw(dest, pitch, x, y, source, INT32_MAX, INT32_MAX, INT32_MAX, GLYPH_ALPHA, clip, color);
}
