// MatrixGame - SR2 Planetary battles engine
// Licensed under GPLv2 or any later version; see LICENSE.
#pragma once

#include <sokol_gfx.h>

// Optional single outstanding scene pass. Only the game thread accesses
// these fields. EndScene publishes draw/data. The host consumes the pair
// once, clearing draw before dispatch. The packet belongs to MatrixHosted
// and stays alive until invoke or release returns.
//
// invoke drains any pending or in-flight pass, then runs the supplied
// callback synchronously on the device owner (null just drains).
// release also returns the context to the game thread. Call it before
// replacing the device, reading back pixels or destroying attachments.
typedef void (*MatrixRenderTask)(void*);
typedef struct MatrixRenderQueue {
    void (*invoke)(MatrixRenderTask, void*);
    void (*release)(void);
    MatrixRenderTask draw;
    void* data;
} MatrixRenderQueue;

// This host-owned state outlives the session, including device resets during
// loading callbacks. Every submission (including readback) advances frame.
typedef struct MatrixRenderDevice {
    uint32_t generation;
    uint64_t frame;
    void (*commit)(void);
    // Optional host screen, sampled while the scene is active. The host
    // clears or replaces this view when resizing or recreating the device.
    sg_view screen;
    MatrixRenderQueue* queue;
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
