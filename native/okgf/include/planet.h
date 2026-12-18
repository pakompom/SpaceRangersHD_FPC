#ifndef PLANET_H
#define PLANET_H

#include "okgf.h"

/* The centered atmosphere mask and planet light share the same pixel geometry.
 * UI sprites only need the bounding rectangle, with right and bottom exclusive. */
SR_IMAGE_API int32_t OKGF_CALL rotated_image_bounds(int32_t width, int32_t height, int32_t center_x,
                                                    int32_t center_y, int32_t angle,
                                                    OkgfRect *bounds);
SR_IMAGE_API int32_t OKGF_CALL rotate_atmosphere_mask(uint8_t *dest, int32_t dest_width,
                                                      int32_t dest_height, int32_t dest_pitch,
                                                      const uint8_t *source, int32_t width,
                                                      int32_t height, int32_t pitch, int32_t angle);

typedef struct {
    int32_t width, height, pitch;
    uint8_t *source, *rotated;
} PlanetLight;

SR_IMAGE_API PlanetLight *OKGF_CALL create_planet_light(const uint8_t *pixels,
                                                        const uint8_t *palette, int32_t width,
                                                        int32_t height, int32_t pitch);
SR_IMAGE_API void OKGF_CALL free_planet_light(PlanetLight *light);
SR_IMAGE_API int32_t OKGF_CALL rotate_planet_light(PlanetLight *light, int32_t angle);

typedef struct {
    uint16_t source_x;
    uint8_t alpha;
} PlanetSample;

typedef struct {
    int32_t source_y, dest_x, count;
    PlanetSample *samples;
} PlanetRow;

typedef struct {
    int32_t diameter, map_width;
    PlanetRow rows[];
} PlanetTemplate;

SR_IMAGE_API PlanetTemplate *OKGF_CALL build_planet_template(const uint8_t *source, int32_t pitch,
                                                             int32_t diameter, int32_t map_width,
                                                             int32_t map_height,
                                                             int32_t *byte_count);
SR_IMAGE_API void OKGF_CALL free_planet_template(PlanetTemplate *planet);

/* RGBA source palette, BGRA output. A second map channel means a light response
 * on a surface or opacity on a cloud. The shared shade table is indexed by
 * brightness level and then by the full 8-bit palette component. */
SR_IMAGE_API int32_t OKGF_CALL
draw_planet_layer(uint8_t *dest, int32_t width, int32_t height, int32_t pitch,
                  const PlanetTemplate *planet, const PlanetLight *light, const uint8_t *pixels,
                  const uint8_t *palette, const uint8_t shades[64][256], int32_t map_width,
                  int32_t map_height, int32_t map_pitch, int32_t pixel_size, int32_t offset,
                  int32_t cloud, int32_t classic);

#endif
