#pragma once
#include "sr_gpu.h"
#include <stdbool.h>
#include <sokol_gfx.h>

#ifdef __cplusplus
extern "C" {
#endif

bool sr_device_open(struct SDL_Window *window, sg_environment *env);
void sr_device_close(void);
bool sr_device_restore(sg_environment *env);
void sr_device_shutdown_graphics(void);
void sr_device_begin(void);
#if defined(__ANDROID__)
void sr_device_sync(void);
#endif
// A minimized or temporarily unavailable window can skip a frame (0).
// Report acquisition failures separately (-1) so the host can recover.
int sr_device_acquire(sg_swapchain *swapchain);
int sr_device_end(bool present);
bool sr_device_read(sg_image image, void *rgba, int width, int height);

#ifdef __cplusplus
}
#endif
