#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#include <SDL.h>
#include <SDL_metal.h>

#define SOKOL_METAL
#define SOKOL_IMPL
#include "sr_device.h"

static SDL_MetalView view;
static CAMetalLayer *layer;
static NSAutoreleasePool *pool;

// FPC runs its own event loop. Drain autoreleased encoders, descriptors and
// drawables after every commit, including the initial loading frames.
void sr_device_begin(void) {
    if (!pool)
        pool = [[NSAutoreleasePool alloc] init];
}

void sr_device_shutdown_graphics(void) {
    sr_device_begin();
    sg_shutdown();
}

int sr_gpu_window_flags(void) { return SDL_WINDOW_METAL; }

const char *sr_gpu_backend(void) { return "Metal"; }

bool sr_device_open(SDL_Window *win, sg_environment *env) {
    sr_device_begin();
    view = SDL_Metal_CreateView(win);
    if (!view)
        return false;
    layer = (CAMetalLayer *)SDL_Metal_GetLayer(view);
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    layer.device = device;
    [device release];
    if (!layer.device) {
        SDL_SetError("Metal is unavailable");
        return false;
    }
    layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    layer.framebufferOnly = YES;
    env->metal.device = layer.device;
    env->defaults.color_format = SG_PIXELFORMAT_BGRA8;
    return true;
}

void sr_device_close(void) {
    if (view)
        SDL_Metal_DestroyView(view);
    view = NULL;
    layer = nil;
    [pool drain];
    pool = nil;
}

bool sr_device_restore(sg_environment *env) {
    env->metal.device = layer.device;
    return layer.device != nil;
}

int sr_gpu_vsync(int enabled) {
#if TARGET_OS_OSX
    if (@available(macOS 10.13, *))
        layer.displaySyncEnabled = enabled != 0;
#else
    (void)enabled;
#endif
    return 0;
}

int sr_device_acquire(sg_swapchain *swapchain) {
    id<CAMetalDrawable> drawable = [layer nextDrawable];
    if (!drawable)
        return 0;
    swapchain->width = (int)drawable.texture.width;
    swapchain->height = (int)drawable.texture.height;
    swapchain->metal.current_drawable = drawable;
    return 1;
}

int sr_device_end(bool present) {
    // Sokol enqueues presentDrawable as part of the swapchain pass.
    (void)present;
    [pool drain];
    pool = nil;
    return 0;
}

int sr_gpu_samples(int requested) {
    for (int n = 8; n > 1; n /= 2) {
        if (n <= requested && [layer.device supportsTextureSampleCount:n])
            return n;
    }
    return 1;
}

bool sr_device_read(sg_image image, void *rgba, int width, int height) {
    @autoreleasepool {
        sg_mtl_image_info info = sg_mtl_query_image_info(image);
        id<MTLTexture> texture = (id<MTLTexture>)info.tex[info.active_slot];
        id<MTLCommandQueue> queue = (id<MTLCommandQueue>)sg_mtl_command_queue();
        const NSUInteger row = (width * 4u + 255u) & ~255u;
        id<MTLBuffer> buffer = [layer.device newBufferWithLength:row * height
                                                         options:MTLResourceStorageModeShared];
        if (!buffer || !texture) {
            [buffer release];
            return false;
        }
        id<MTLCommandBuffer> commands = [queue commandBuffer];
        id<MTLBlitCommandEncoder> blit = [commands blitCommandEncoder];
        [blit copyFromTexture:texture
                         sourceSlice:0
                         sourceLevel:0
                        sourceOrigin:MTLOriginMake(0, 0, 0)
                          sourceSize:MTLSizeMake(width, height, 1)
                            toBuffer:buffer
                   destinationOffset:0
              destinationBytesPerRow:row
            destinationBytesPerImage:row * height];
        [blit endEncoding];
        [commands commit];
        [commands waitUntilCompleted];
        const bool ok = commands.status == MTLCommandBufferStatusCompleted;
        if (ok) {
            for (int y = 0; y < height; ++y) {
                memcpy((uint8_t *)rgba + y * width * 4, (uint8_t *)buffer.contents + y * row,
                       width * 4);
            }
        }
        [buffer release];
        return ok;
    }
}
