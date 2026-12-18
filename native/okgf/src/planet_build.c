#include "planet.h"
#include <math.h>
#include <stddef.h>
#include <stdlib.h>
#include <string.h>

void OKGF_CALL free_planet_template(PlanetTemplate *planet) {
    if (!planet)
        return;
    for (int32_t y = 0; y < planet->diameter; ++y)
        free(planet->rows[y].samples);
    free(planet);
}

static int32_t nearest(float value) {
    int32_t whole = (int32_t)value;
    return whole + (value - whole >= 0.5f);
}

/* Preserve PC24 rounding between operations. The original cosine stays at
 * higher precision until multiplied by the projected radius. */
static void project_span(PlanetSample *samples, int32_t count, int32_t map_width) {
    float half = count * 0.5f;
    float radius = half - 0.5f;
    float scaled_pi = (float)(half * 3.1415926);
    float half_map = map_width * 0.5f;
    for (int32_t x = 0; x < map_width / 2; ++x) {
        float angle = (x / half_map) * scaled_pi / half;
        int32_t i = nearest(radius - (float)(cos(angle) * radius));
        samples[i].source_x = (uint16_t)x;
        if (i > 0 && samples[i - 1].source_x == 0)
            samples[i - 1].source_x = (uint16_t)x;
    }
}

/* Scan the two feathered edges up to the first opaque pixel or local
 * maximum. On a flat peak the left edge owns the shared samples. */
static void build_row(PlanetRow *row, const uint8_t *alpha, int32_t diameter, int32_t *left,
                      int32_t *right) {
    int32_t first = 0, last = diameter - 1;
    while (first < diameter && alpha[4 * first] < 4)
        ++first;
    while (last >= first && alpha[4 * last] < 4)
        --last;
    row->dest_x = first + 1 - diameter / 2;
    row->count = last - first + 1;
    *left = *right = 0;
    for (int32_t i = first; i <= last && alpha[4 * i] < 252; ++i) {
        ++*left;
        if (i == last || alpha[4 * i] > alpha[4 * (i + 1)])
            break;
    }
    int32_t plateau = 0;
    for (int32_t i = last; i >= first && alpha[4 * i] < 252; --i) {
        if (i == first || alpha[4 * i] > alpha[4 * (i - 1)]) {
            *right -= plateau;
            break;
        }
        ++*right;
        plateau = alpha[4 * i] == alpha[4 * (i - 1)] ? plateau + 1 : 0;
    }
}

PlanetTemplate *OKGF_CALL build_planet_template(const uint8_t *source, int32_t pitch,
                                                int32_t diameter, int32_t map_width,
                                                int32_t map_height, int32_t *byte_count) {
    *byte_count = 0;
    if (diameter <= 0 || diameter > pitch / 4 || map_height <= 0 || map_height > map_width ||
        map_width < 2 || map_width > 65536 || (map_width & (map_width - 1)) != 0 ||
        (size_t)diameter > (INT32_MAX - sizeof(PlanetTemplate)) / sizeof(PlanetRow))
        return NULL;

    size_t bytes = sizeof(PlanetTemplate) + (size_t)diameter * sizeof(PlanetRow);
    PlanetTemplate *planet = calloc(1, bytes);
    if (!planet)
        return NULL;
    planet->diameter = diameter;
    planet->map_width = map_width;
    PlanetSample **projected = calloc((size_t)diameter + 1, sizeof(*projected));
    if (!projected)
        goto failure;
    float source_y = 0, step = (float)map_height / diameter;
    for (int32_t y = 0; y < diameter; ++y, source_y += step) {
        PlanetRow *row = &planet->rows[y];
        const uint8_t *alpha = source + (ptrdiff_t)y * pitch + 3;
        int32_t left, right;
        build_row(row, alpha, diameter, &left, &right);
        int32_t count = row->count;
        if (!count || (size_t)count > (INT32_MAX - bytes) / sizeof(PlanetSample))
            goto failure;
        bytes += count * sizeof(PlanetSample);
        row->source_y = nearest(source_y);
        if (row->source_y >= map_height)
            row->source_y = map_height - 1;
        row->samples = calloc((size_t)count, sizeof(PlanetSample));
        if (!row->samples)
            goto failure;

        /* Equal-width rows share a projection but have independent edge coverage. */
        if (projected[count])
            memcpy(row->samples, projected[count], count * sizeof(PlanetSample));
        else {
            project_span(row->samples, count, map_width);
            projected[count] = row->samples;
        }
        int32_t first = row->dest_x - 1 + diameter / 2;
        for (int32_t i = 0; i < count; ++i)
            row->samples[i].alpha =
                i < left || i >= count - right ? alpha[4 * (first + i)] & 252 : 255;
    }
    free(projected);
    *byte_count = (int32_t)bytes;
    return planet;
failure:
    free(projected);
    free_planet_template(planet);
    return NULL;
}
