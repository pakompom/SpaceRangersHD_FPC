// The render thread owns the device, frame recording and disposal. A texture
// can be retired from another thread through the Pascal retirement queue.
#pragma once
#include <stdint.h>

#if defined(_WIN32) && defined(SR_GPU_IMPORT)
#define SR_API __declspec(dllimport)
#elif defined(_WIN32)
#define SR_API __declspec(dllexport)
#else
#define SR_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

struct SDL_Window;
struct MatrixRenderTarget;
typedef struct sr_texture sr_texture;

struct SDL_Rect;
struct SDL_Vertex;
enum sr_format { SR_RGB565, SR_XRGB8888, SR_ARGB8888, SR_STREAM_ARGB8888 };

// Negative results indicate failure with details in SDL_GetError().
SR_API int sr_gpu_window_flags(void);
SR_API const char *sr_gpu_backend(void);
SR_API int sr_gpu_open(struct SDL_Window *window, int vsync);
SR_API void sr_gpu_close(void);
SR_API int sr_gpu_vsync(int enabled);
SR_API int sr_gpu_reset(void);
SR_API int sr_gpu_limit(void);
SR_API int sr_gpu_samples(int requested);
SR_API int sr_gpu_blank(void);

SR_API int sr_gpu_resize(int w, int h, int preserve);
SR_API void sr_gpu_clear(uint32_t color);
SR_API int sr_gpu_upload(sr_texture **handle, int format, int w, int h, const void *data,
                         int pitch);
SR_API void sr_gpu_destroy(sr_texture *handle);
// A quad (four vertices in perimeter order) or an unindexed triangle list.
// The host applies the same transforms and pixel snapping for both renderers.
SR_API int sr_gpu_triangles(const struct SDL_Vertex *vertices, int count,
                            const struct SDL_Rect *clip, sr_texture *texture, int linear);
SR_API int sr_gpu_present(const struct SDL_Rect *output, const uint8_t *gamma, int scene);
SR_API int sr_gpu_capture(void *argb, int w, int h, int scene);

// Borrowed until sr_gpu_release_scene, device loss, or a size change. The
// caller owns passes in this target, never the device or the window.
SR_API struct MatrixRenderTarget *sr_gpu_scene_target(int w, int h, int samples);
SR_API void sr_gpu_release_scene(void);

#ifdef __cplusplus
}
#endif
