#include "planet.h"
#include <stddef.h>

static const uint8_t cosine_light64[4096] = {
#include "tables/planet_light_table.inc"
};

int32_t OKGF_CALL draw_planet_layer(uint8_t *restrict dest, int32_t width, int32_t height,
                                    int32_t pitch, const PlanetTemplate *planet,
                                    const PlanetLight *light, const uint8_t *pixels,
                                    const uint8_t *palette, const uint8_t shades[64][256],
                                    int32_t map_width, int32_t map_height, int32_t map_pitch,
                                    int32_t pixel_size, int32_t offset, int32_t cloud,
                                    int32_t classic) {
    if (!planet || !light || !palette || (pixel_size != 1 && pixel_size != 2) ||
        (cloud && pixel_size != 2) || map_width < planet->map_width ||
        map_width > map_pitch / pixel_size || width > pitch / 4)
        return 0;

    /* A satellite template can select a smaller region of a full-size map. */
    uint32_t mask = (uint32_t)planet->map_width - 1;
    /* Classic palettes quantized each shaded color to RGB565. Masking after
     * shading reproduces that truncation without a palette per light level. */
    uint8_t rb_mask = classic ? 248 : 255;
    uint8_t g_mask = classic ? 252 : 255;
    for (int32_t y = 0; y < planet->diameter; ++y) {
        const PlanetRow *row = &planet->rows[y];
        int32_t rel_y = y + 1 - planet->diameter / 2;
        int32_t dy = height / 2 + rel_y, ly = light->height / 2 + rel_y;
        if (dy < 0 || dy >= height)
            continue;
        if (ly < 0 || ly >= light->height || row->source_y >= map_height)
            return 0;
        const uint8_t *texture = pixels + (ptrdiff_t)row->source_y * map_pitch;
        int32_t x = width / 2 + row->dest_x, lx = light->width / 2 + row->dest_x;
        int32_t first = x < 0 ? -x : 0;
        int32_t end = x + row->count > width ? width - x : row->count;
        if (first >= end)
            continue;
        if (lx + first < 0 || lx + end > light->width)
            return 0;
        const uint8_t *lighting = light->rotated + (ptrdiff_t)ly * light->pitch + (lx + first);
        uint8_t *output = dest + (ptrdiff_t)dy * pitch + 4 * (x + first);
        for (int32_t i = first; i < end; ++i, output += 4) {
            const PlanetSample *sample = &row->samples[i];
            uint32_t sx = ((uint32_t)offset + sample->source_x) & mask;
            const uint8_t *texel = texture + sx * pixel_size;
            unsigned level = *lighting++ >> 2;
            unsigned alpha = sample->alpha;
            if (cloud)
                alpha = alpha == 255 ? texel[1] : 4 * (((alpha >> 2) * (texel[1] >> 2) + 31) / 63);
            else if (pixel_size == 2)
                level = cosine_light64[level * 64 + (texel[1] >> 2)];
            const uint8_t *color = palette + 4 * texel[0];
            const uint8_t *shade = shades[level];
            output[0] = shade[color[2]] & rb_mask;
            output[1] = shade[color[1]] & g_mask;
            output[2] = shade[color[0]] & rb_mask;
            output[3] = (uint8_t)alpha;
        }
    }
    return 1;
}
