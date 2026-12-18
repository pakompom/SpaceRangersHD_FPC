#include "okgf.h"
#include <math.h>
#include <stddef.h>
#include <stdlib.h>

typedef struct {
    int index;
    float weight;
} Tap;

typedef struct {
    Tap *taps;
    int count;
} Filter;

// Retain HD's shortened pi, single-precision intermediate values and unnormalized
// Lanczos-3 weights. Both passes truncate to bytes, including alpha.
static float sinc_weight(float x) {
    float a = (float)(x * 3.141592);
    return a == 0 ? 1 : (float)(sin(a) / a);
}

static Filter *filters(int dest, int source) {
    float scale = (float)dest / source;
    float radius = scale < 1 ? 3 / scale : 3;
    float inverse = scale < 1 ? 1 / scale : 1;
    Filter *filters = calloc((size_t)dest, sizeof(*filters));
    if (!filters)
        return NULL;
    size_t total = 0;
    for (int i = 0; i < dest; ++i) {
        float center = (float)i / scale, left = center - radius;
        int64_t first = (int64_t)(left < 0 ? floorf(left) : ceilf(left));
        int64_t last = (int64_t)(center + radius);
        int64_t count = last - first + 1;
        if (count <= 0 || count > INT32_MAX || (uint64_t)count > SIZE_MAX / sizeof(Tap) - total) {
            free(filters);
            return NULL;
        }
        filters[i].count = (int)count;
        total += (size_t)count;
    }
    Tap *pool = malloc(total * sizeof(*pool));
    if (!pool) {
        free(filters);
        return NULL;
    }
    for (int i = 0; i < dest; ++i) {
        float center = (float)i / scale;
        int64_t last = (int64_t)(center + radius);
        filters[i].taps = pool;
        for (int k = 0; k < filters[i].count; ++k, ++pool) {
            int64_t j = last + 1 - filters[i].count + k;
            // HD mirrors at zero on the left and after the last pixel on the right.
            // Repeat reflection for tiny sprites whose kernel covers both edges.
            int64_t index = (j < 0 ? -j : j) % ((int64_t)2 * source - 1);
            if (index >= source)
                index = (int64_t)2 * source - 1 - index;
            pool->index = (int)index;
            float x = fabsf((center - (float)j) / inverse);
            pool->weight =
                x < 3 ? sinc_weight((float)(x * 0.3333333333333333)) * sinc_weight(x) / inverse : 0;
        }
    }
    return filters;
}

static void free_filters(Filter *f) {
    if (f)
        free(f->taps);
    free(f);
}

// Pass a constant channel count on RGB and RGBA paths so the compiler can
// unroll the inner loop while preserving tap order and per-pass rounding.
static inline void sample(uint8_t *dest, const Filter *filter, const uint8_t *source, int stride,
                          int channels) {
    float sum[4] = {0};
    for (int i = 0; i < filter->count; ++i) {
        const Tap *tap = filter->taps + i;
        const uint8_t *pixel = source + (ptrdiff_t)tap->index * stride;
        for (int c = 0; c < channels; ++c)
            sum[c] += tap->weight * pixel[c];
    }
    for (int c = 0; c < channels; ++c)
        dest[c] = sum[c] <= 0 ? 0 : sum[c] >= 255 ? 255 : (uint8_t)sum[c];
}

int32_t OKGF_CALL rescale_lanczos(void *dest, int32_t width, int32_t height, int32_t pitch,
                                  const void *source, int32_t sw, int32_t sh, int32_t sp,
                                  int32_t bpp) {
    if (width <= 0 || height <= 0 || sw <= 0 || sh <= 0 || bpp < 1 || bpp > 4 ||
        (int64_t)width * bpp > pitch || (int64_t)sw * bpp > sp)
        return 0;
    Filter *cols = filters(width, sw), *rows = filters(height, sh);
    int *tags = NULL;
    uint8_t *cache = NULL;
    int success = 0;
    if (!cols || !rows)
        goto done;
    // Every vertical kernel covers at most 'slots' consecutive source rows.
    // Modulo indexing keeps all of them resident, including mirrored edge taps.
    int slots = 0, stride = width * bpp;
    for (int y = 0; y < height; ++y)
        if (rows[y].count > slots)
            slots = rows[y].count;
    if (slots > sh)
        slots = sh;
    if ((size_t)slots > SIZE_MAX / (size_t)stride)
        goto done;
    tags = calloc((size_t)slots, sizeof(*tags));
    cache = malloc((size_t)slots * stride);
    if (!cache || !tags)
        goto done;
    for (int y = 0; y < height; ++y) {
        for (int i = 0; i < rows[y].count; ++i) {
            Tap *tap = rows[y].taps + i;
            int sy = tap->index, slot = sy % slots;
            tap->index = slot;
            if (tags[slot] == sy + 1)
                continue;
            tags[slot] = sy + 1;
            const uint8_t *src = (const uint8_t *)source + (ptrdiff_t)sy * sp;
            uint8_t *row = cache + (ptrdiff_t)slot * stride;
            if (bpp == 4) {
                for (int x = 0; x < width; ++x)
                    sample(row + x * 4, cols + x, src, 4, 4);
            } else if (bpp == 3) {
                for (int x = 0; x < width; ++x)
                    sample(row + x * 3, cols + x, src, 3, 3);
            } else {
                for (int x = 0; x < width; ++x)
                    sample(row + x * bpp, cols + x, src, bpp, bpp);
            }
        }
        uint8_t *dst = (uint8_t *)dest + (ptrdiff_t)y * pitch;
        if (bpp == 4) {
            for (int x = 0; x < width; ++x)
                sample(dst + x * 4, rows + y, cache + x * 4, stride, 4);
        } else if (bpp == 3) {
            for (int x = 0; x < width; ++x)
                sample(dst + x * 3, rows + y, cache + x * 3, stride, 3);
        } else {
            for (int x = 0; x < width; ++x)
                sample(dst + x * bpp, rows + y, cache + x * bpp, stride, bpp);
        }
    }
    success = 1;
done:
    free(cache);
    free(tags);
    free_filters(rows);
    free_filters(cols);
    return success;
}
