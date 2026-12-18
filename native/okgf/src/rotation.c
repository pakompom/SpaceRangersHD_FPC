#include "planet.h"
#include <math.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

typedef struct {
    int32_t x, y, sx, sy;
} Corner;

/* The game truncates negative coordinates toward zero, then rounds positive
 * fractions of at least one half up. Rounding to nearest moves the lit edge. */
static int32_t rounded(float value) {
    int32_t integer = (int32_t)value;
    return integer + (value - integer >= 0.5f);
}

static int rotate_corners(Corner corners[4], int32_t width, int32_t height, int32_t center_x,
                          int32_t center_y, int32_t angle) {
    if (width < 3 || height < 3 || (unsigned)angle > 255)
        return 0;

    /* PC24 rounds the angle, the two products and their sum independently.
     * The coefficients themselves retain the precision of sin and cos. */
    float radians = (float)(angle * (360.0 / 256) * 0.01745329222222222);
    double c = cos(radians), s = sin(radians);
    for (unsigned i = 0; i < 4; ++i) {
        Corner *p = &corners[i];
        p->sx = (i == 1 || i == 2) ? width - 1 : 0;
        p->sy = i >= 2 ? height - 1 : 0;
        double x = (double)p->sx - center_x, y = (double)p->sy - center_y;
        float rx = (float)(x * c) - (float)(y * s);
        float ry = (float)(x * s) + (float)(y * c);
        if (rx < INT32_MIN || rx >= 0x1p31f || ry < INT32_MIN || ry >= 0x1p31f)
            return 0;
        p->x = rounded(rx);
        p->y = rounded(ry);
    }
    return 1;
}

int32_t OKGF_CALL rotated_image_bounds(int32_t width, int32_t height, int32_t center_x,
                                       int32_t center_y, int32_t angle, OkgfRect *bounds) {
    Corner p[4];
    if (!rotate_corners(p, width, height, center_x, center_y, angle))
        return 0;
    OkgfRect b = {p[0].x, p[0].y, p[0].x, p[0].y};
    for (int i = 1; i < 4; ++i) {
        if (p[i].x < b.left)
            b.left = p[i].x;
        if (p[i].x > b.right)
            b.right = p[i].x;
        if (p[i].y < b.top)
            b.top = p[i].y;
        if (p[i].y > b.bottom)
            b.bottom = p[i].y;
    }
    if (b.top == b.bottom || b.left == b.right)
        return 0;
    ++b.right;
    ++b.bottom;
    *bounds = b;
    return 1;
}

/* When the two edges meet, the lower one owns the shared row unless horizontal. */
static Corner edge_at(int32_t y, Corner top, Corner mid, Corner bottom) {
    Corner a = top, b = mid;
    if (y >= mid.y && mid.y < bottom.y) {
        a = mid;
        b = bottom;
    }
    float t = (float)(y - a.y) / (b.y - a.y);
    return (Corner){a.x + (int32_t)(t * (b.x - a.x)), y, a.sx + rounded(t * (b.sx - a.sx)),
                    a.sy + rounded(t * (b.sy - a.sy))};
}

static int rotate_mask(uint8_t *dest, int32_t dest_width, int32_t dest_height, int32_t dest_pitch,
                       const uint8_t *source, int32_t width, int32_t height, int32_t pitch,
                       int32_t angle, int light) {
    Corner p[4];
    /* Source coordinates and increments use signed 16.16 fixed point. */
    if (width > 32768 || height > 32768 || dest_width <= 0 || dest_height <= 0 ||
        dest_pitch < dest_width || pitch < width ||
        !rotate_corners(p, width, height, width / 2, height / 2, angle))
        return 0;
    int quadrant = angle ? (angle - 1) / 64 : 0;
    int start = (4 - quadrant) & 3;
    Corner top = p[start], bottom = p[(start + 2) & 3];
    Corner left = p[(start + 3) & 3], right = p[(start + 1) & 3];
    if (top.y >= bottom.y || left.y < top.y || left.y > bottom.y || right.y < top.y ||
        right.y > bottom.y)
        return 0;
    memset(dest, 0, (size_t)dest_height * dest_pitch);
    for (int32_t y = top.y; y <= bottom.y; ++y) {
        int32_t dy = dest_height / 2 + y;
        if ((uint32_t)dy >= (uint32_t)dest_height)
            continue;
        Corner a = edge_at(y, top, left, bottom);
        Corner b = edge_at(y, top, right, bottom);
        int32_t count = b.x - a.x + 1;
        if (count < 1)
            return 0;
        int32_t x = dest_width / 2 + a.x;
        int32_t first = x < 0 ? -x : 0;
        int32_t end = x + count > dest_width ? dest_width - x : count;
        float step = 1.0f / count;
        int32_t dx16 = (int32_t)(step * (b.sx - a.sx) * 65536);
        int32_t dy16 = (int32_t)(step * (b.sy - a.sy) * 65536);
        uint8_t *row = dest + (ptrdiff_t)dy * dest_pitch;
        for (int32_t i = first; i < end; ++i) {
            /* Sampling uses the signed high half of the wrapped 16.16 accumulator. */
            int32_t sx = a.sx + (int32_t)(((int64_t)dx16 * (int16_t)i) >> 16);
            int32_t sy = a.sy + (int32_t)(((int64_t)dy16 * (int16_t)i) >> 16);
            if ((unsigned)sx >= (unsigned)width || (unsigned)sy >= (unsigned)height)
                continue;
            const uint8_t *s = source + (ptrdiff_t)sy * pitch + sx;
            if (!light)
                row[x + i] = s[0];
            else if (s[0] || s[1]) {
                /* The original light map writes overlapping pairs, skipping zero
                 * pairs. Both light buffers have one padding byte per row. */
                row[x + i] = s[0];
                row[x + i + 1] = s[1];
            }
        }
    }
    return 1;
}

int32_t OKGF_CALL rotate_atmosphere_mask(uint8_t *dest, int32_t dest_width, int32_t dest_height,
                                         int32_t dest_pitch, const uint8_t *source, int32_t width,
                                         int32_t height, int32_t pitch, int32_t angle) {
    return rotate_mask(dest, dest_width, dest_height, dest_pitch, source, width, height, pitch,
                       angle, 0);
}

PlanetLight *OKGF_CALL create_planet_light(const uint8_t *pixels, const uint8_t *palette,
                                           int32_t width, int32_t height, int32_t pitch) {
    if (width < 3 || width > 32768 || height < 3 || height > 32768 || pitch < width)
        return NULL;
    size_t bytes = (size_t)height * (width + 1);
    PlanetLight *light = calloc(1, sizeof(*light) + 2 * bytes);
    if (!light)
        return NULL;
    light->width = width;
    light->height = height;
    light->pitch = width + 1;
    light->source = (uint8_t *)(light + 1);
    light->rotated = light->source + bytes;
    for (int32_t y = 0; y < height; ++y)
        for (int32_t x = 0; x < width; ++x)
            light->source[(ptrdiff_t)y * light->pitch + x] =
                palette[4 * pixels[(ptrdiff_t)y * pitch + x]];
    return light;
}

void OKGF_CALL free_planet_light(PlanetLight *light) {
    free(light);
}

int32_t OKGF_CALL rotate_planet_light(PlanetLight *light, int32_t angle) {
    return rotate_mask(light->rotated, light->width, light->height, light->pitch, light->source,
                       light->width, light->height, light->pitch, angle, 1);
}
