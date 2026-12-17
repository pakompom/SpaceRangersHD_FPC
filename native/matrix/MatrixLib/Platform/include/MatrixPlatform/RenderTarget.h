// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

#include <sokol_gfx.h>

// This host-owned state outlives the session, including device resets during
// loading callbacks. Every submission (including readback) advances frame.
typedef struct MatrixRenderDevice {
    uint32_t generation;
    uint64_t frame;
    void (*commit)(void);
    // Optional host screen, sampled while the scene is active. The host
    // clears or replaces this view when resizing or recreating the device.
    sg_view screen;
} MatrixRenderDevice;

// The host owns the attachments and submits the completed frame. The depth
// attachment must include stencil, with the same sample count as the color.
typedef struct MatrixRenderTarget {
    sg_pass pass;
    sg_pixel_format color;
    int samples;
    int width;
    int height;
    const MatrixRenderDevice* device;
    uint32_t generation;
} MatrixRenderTarget;
