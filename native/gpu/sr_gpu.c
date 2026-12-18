// Sokol device and presentation glue. The SDL window always belongs to Pascal.
#include "sr_gpu.h"
#include <SDL.h>
#if defined(_WIN32)
#define COBJMACROS
#define SOKOL_D3D11
#elif defined(__EMSCRIPTEN__) || defined(__ANDROID__)
#define SOKOL_GLES3
#else
#define SOKOL_GLCORE
#endif
#define SOKOL_IMPL
#include "sr_device.h"
static SDL_Window *window;

void sr_device_begin(void) {}

#if defined(_WIN32)
#include <SDL_syswm.h>

static ID3D11Device *device;
static ID3D11DeviceContext *context;
static IDXGISwapChain *swap;
static ID3D11RenderTargetView *target;
static int swap_width, swap_height;
static UINT sync_interval;

int sr_gpu_window_flags(void) { return 0; }

const char *sr_gpu_backend(void) { return "Direct3D 11"; }

bool sr_device_open(SDL_Window *win, sg_environment *env) {
    window = win;
    SDL_SysWMinfo info;
    SDL_VERSION(&info.version);
    if (!SDL_GetWindowWMInfo(win, &info))
        return false;
    DXGI_SWAP_CHAIN_DESC desc = {0};
    desc.BufferDesc.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    desc.SampleDesc.Count = 1;
    desc.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    desc.BufferCount = 2;
    desc.OutputWindow = info.info.win.window;
    desc.Windowed = TRUE;
    desc.SwapEffect = DXGI_SWAP_EFFECT_DISCARD;
    const D3D_FEATURE_LEVEL level = D3D_FEATURE_LEVEL_11_0;
    HRESULT result = D3D11CreateDeviceAndSwapChain(
        NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, D3D11_CREATE_DEVICE_BGRA_SUPPORT, &level, 1,
        D3D11_SDK_VERSION, &desc, &swap, &device, NULL, &context);
    if (FAILED(result)) {
        SDL_SetError("Creating Direct3D device failed (0x%08lx)", (unsigned long)result);
        return false;
    }
    env->d3d11.device = device;
    env->d3d11.device_context = context;
    env->defaults.color_format = SG_PIXELFORMAT_BGRA8;
    return true;
}

void sr_device_close(void) {
    if (context)
        ID3D11DeviceContext_ClearState(context);
    if (target)
        ID3D11RenderTargetView_Release(target);
    if (swap)
        IDXGISwapChain_Release(swap);
    if (context)
        ID3D11DeviceContext_Release(context);
    if (device)
        ID3D11Device_Release(device);
    target = NULL;
    swap = NULL;
    context = NULL;
    device = NULL;
    window = NULL;
    swap_width = swap_height = 0;
}

bool sr_device_restore(sg_environment *env) {
    SDL_Window *win = window;
    sr_device_close();
    return sr_device_open(win, env);
}

static int swap_error(HRESULT error, const char *operation) {
    // Let the game retire its texture handles and invalidate all open screens
    // before replacing the device. Never recreate it halfway through a draw.
    if (error == DXGI_ERROR_DEVICE_REMOVED || error == DXGI_ERROR_DEVICE_RESET) {
        SDL_Event event = {0};
        event.type = SDL_RENDER_DEVICE_RESET;
        if (SDL_PushEvent(&event) == 1)
            return 0;
    }
    return SDL_SetError("Direct3D %s failed (0x%08lx)", operation, (unsigned long)error);
}

int sr_gpu_vsync(int enabled) {
    sync_interval = enabled ? 1 : 0;
    return 0;
}

int sr_device_acquire(sg_swapchain *chain) {
    int w, h;
    SDL_GetWindowSizeInPixels(window, &w, &h);
    if (w <= 0 || h <= 0)
        return 0;
    if (!target || swap_width != w || swap_height != h) {
        if (target) {
            ID3D11DeviceContext_OMSetRenderTargets(context, 0, NULL, NULL);
            ID3D11RenderTargetView_Release(target);
            target = NULL;
            sg_reset_state_cache();
        }
        HRESULT hr = IDXGISwapChain_ResizeBuffers(swap, 0, w, h, DXGI_FORMAT_UNKNOWN, 0);
        // Keep the C backend independent of a separate dxguid import library.
        static const GUID texture_id = {
            0x6f15aaf2, 0xd208, 0x4e89, {0x9a, 0xb4, 0x48, 0x95, 0x35, 0xd3, 0x4f, 0x9c}};
        ID3D11Texture2D *buffer = NULL;
        if (SUCCEEDED(hr))
            hr = IDXGISwapChain_GetBuffer(swap, 0, &texture_id, (void **)&buffer);
        if (SUCCEEDED(hr)) {
            hr = ID3D11Device_CreateRenderTargetView(device, (ID3D11Resource *)buffer, NULL,
                                                     &target);
            ID3D11Texture2D_Release(buffer);
        }
        if (FAILED(hr))
            return swap_error(hr, "resize");
        swap_width = w;
        swap_height = h;
    }
    chain->width = w;
    chain->height = h;
    chain->d3d11.render_view = target;
    return 1;
}

int sr_device_end(bool present) {
    if (!present)
        return 0;
    HRESULT hr = IDXGISwapChain_Present(swap, sync_interval, 0);
    if (FAILED(hr))
        return swap_error(hr, "present");
    if (hr == DXGI_STATUS_OCCLUDED)
        SDL_Delay(16);
    return 0;
}

int sr_gpu_samples(int requested) {
    if (!device)
        return 1;
    for (int n = 8; n > 1; n /= 2) {
        UINT color = 0, depth = 0;
        if (n > requested)
            continue;
        ID3D11Device_CheckMultisampleQualityLevels(device, DXGI_FORMAT_R8G8B8A8_UNORM, n, &color);
        ID3D11Device_CheckMultisampleQualityLevels(device, DXGI_FORMAT_D32_FLOAT_S8X24_UINT, n,
                                                   &depth);
        if (color && depth)
            return n;
    }
    return 1;
}

bool sr_device_read(sg_image image, void *rgba, int width, int height) {
    ID3D11Texture2D *source = (ID3D11Texture2D *)sg_d3d11_query_image_info(image).tex2d;
    if (!source)
        return false;
    D3D11_TEXTURE2D_DESC desc;
    ID3D11Texture2D_GetDesc(source, &desc);
    desc.Usage = D3D11_USAGE_STAGING;
    desc.BindFlags = 0;
    desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
    desc.MiscFlags = 0;
    ID3D11Texture2D *copy = NULL;
    if (FAILED(ID3D11Device_CreateTexture2D(device, &desc, NULL, &copy)))
        return false;
    ID3D11DeviceContext_CopyResource(context, (ID3D11Resource *)copy, (ID3D11Resource *)source);
    D3D11_MAPPED_SUBRESOURCE mapped;
    HRESULT hr =
        ID3D11DeviceContext_Map(context, (ID3D11Resource *)copy, 0, D3D11_MAP_READ, 0, &mapped);
    if (SUCCEEDED(hr)) {
        for (int y = 0; y < height; ++y)
            memcpy((uint8_t *)rgba + y * width * 4, (uint8_t *)mapped.pData + y * mapped.RowPitch,
                   width * 4);
        ID3D11DeviceContext_Unmap(context, (ID3D11Resource *)copy, 0);
    }
    ID3D11Texture2D_Release(copy);
    return SUCCEEDED(hr);
}

#else
static SDL_GLContext context;

#if defined(__EMSCRIPTEN__)
#include <emscripten/html5.h>

static SDL_atomic_t context_lost;

// Return true on the browser thread to preventDefault during loss. Rebuild
// the proxy's back buffer here, then let the game thread rebuild Sokol.
static bool webgl_context_event(int type, const void *event, void *data) {
    (void)event;
    (void)data;
    SDL_Event message = {0};
    if (type == EMSCRIPTEN_EVENT_WEBGLCONTEXTLOST) {
        SDL_AtomicSet(&context_lost, 1);
        message.type = SDL_APP_WILLENTERBACKGROUND;
    } else {
        // SDL uses Emscripten's proxied explicit swap. WebGL restores the
        // context but invalidates its objects, including the proxy's FBO.
        // Replacing the whole context would remove SDL's input listeners.
        EM_ASM({
            const ctx = GL.currentContext;
            for (const names of[GL.buffers, GL.textures, GL.programs, GL.shaders, GL.vaos,
                                GL.framebuffers, GL.renderbuffers, GL.samplers])
                names.fill(null);
            ctx.initExtensionsDone = false;
            GL.initExtensions(ctx);
            if (ctx.defaultFbo)
                GL.createOffscreenFramebuffer(ctx);
        });
        message.type = SDL_RENDER_DEVICE_RESET;
        SDL_PushEvent(&message);
        message.type = SDL_APP_DIDENTERFOREGROUND;
    }
    SDL_PushEvent(&message);
    return true;
}

static void webgl_listen(em_webgl_context_callback handler) {
    const pthread_t browser = EM_CALLBACK_THREAD_CONTEXT_MAIN_RUNTIME_THREAD;
    emscripten_set_webglcontextlost_callback_on_thread("#canvas", NULL, false, handler, browser);
    emscripten_set_webglcontextrestored_callback_on_thread("#canvas", NULL, false, handler,
                                                           browser);
}
#endif

bool sr_device_restore(sg_environment *env) {
    (void)env;
#if defined(__ANDROID__)
    // SDL sends SDL_RENDER_DEVICE_RESET after installing a replacement EGL
    // context. Keep that context for both drawing and final teardown.
    SDL_GLContext replacement = SDL_GL_GetCurrentContext();
    if (!replacement) {
        SDL_SetError("No current EGL context after device loss");
        return false;
    }
    if (replacement != context) {
        SDL_GL_DeleteContext(context);
        context = replacement;
    }
#endif
    return true;
}

int sr_gpu_window_flags(void) {
#if defined(SOKOL_GLES3)
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_ES);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 3);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 0);
#else
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_PROFILE_MASK, SDL_GL_CONTEXT_PROFILE_CORE);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MAJOR_VERSION, 4);
    SDL_GL_SetAttribute(SDL_GL_CONTEXT_MINOR_VERSION, 1);
#endif
    SDL_GL_SetAttribute(SDL_GL_DOUBLEBUFFER, 1);
    SDL_GL_SetAttribute(SDL_GL_RED_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_GREEN_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_BLUE_SIZE, 8);
    SDL_GL_SetAttribute(SDL_GL_DEPTH_SIZE, 0);
    SDL_GL_SetAttribute(SDL_GL_STENCIL_SIZE, 0);
    return SDL_WINDOW_OPENGL;
}

const char *sr_gpu_backend(void) {
#if defined(__EMSCRIPTEN__)
    return "WebGL 2";
#elif defined(__ANDROID__)
    return "OpenGL ES 3";
#else
    return "OpenGL Core";
#endif
}

bool sr_device_open(SDL_Window *win, sg_environment *env) {
    window = win;
    context = SDL_GL_CreateContext(win);
    if (!context)
        return false;
#if defined(__EMSCRIPTEN__)
    webgl_listen(webgl_context_event);
#endif
    env->defaults.color_format = SG_PIXELFORMAT_RGBA8;
    return true;
}

void sr_device_close(void) {
#if defined(__EMSCRIPTEN__)
    if (context)
        webgl_listen(NULL);
#endif
    if (context)
        SDL_GL_DeleteContext(context);
    context = NULL;
    window = NULL;
}

int sr_gpu_vsync(int enabled) {
#if defined(__ANDROID__)
    sr_device_sync();
#endif
#if defined(__EMSCRIPTEN__)
    (void)enabled; // BrowserWaitFrame owns pacing for the proxied canvas.
    return 0;
#else
    return SDL_GL_SetSwapInterval(enabled ? 1 : 0);
#endif
}

int sr_device_acquire(sg_swapchain *chain) {
    SDL_GL_GetDrawableSize(window, &chain->width, &chain->height);
    return chain->width > 0 && chain->height > 0;
}

int sr_device_end(bool present) {
    if (present)
        SDL_GL_SwapWindow(window);
    return 0;
}

int sr_gpu_samples(int requested) {
#if defined(__ANDROID__)
    sr_device_sync();
#endif
    if (!context)
        return 1;
    GLint limit = 0;
    glGetIntegerv(GL_MAX_SAMPLES, &limit);
    for (int n = 8; n > 1; n /= 2) {
        if (n <= limit && n <= requested)
            return n;
    }
    return 1;
}

bool sr_device_read(sg_image image, void *rgba, int width, int height) {
    sg_gl_image_info info = sg_gl_query_image_info(image);
    GLint previous;
    GLuint fbo;
    glGetIntegerv(GL_READ_FRAMEBUFFER_BINDING, &previous);
    glGenFramebuffers(1, &fbo);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, fbo);
    glFramebufferTexture2D(GL_READ_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D,
                           info.tex[info.active_slot], 0);
    bool ok = glCheckFramebufferStatus(GL_READ_FRAMEBUFFER) == GL_FRAMEBUFFER_COMPLETE;
    if (ok)
        glReadPixels(0, 0, width, height, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    glBindFramebuffer(GL_READ_FRAMEBUFFER, previous);
    glDeleteFramebuffers(1, &fbo);
    if (!ok)
        return false;

    const size_t stride = width * 4u;
    uint8_t *tmp = SDL_malloc(stride);
    if (!tmp)
        return false;
    for (int y = 0; y < height / 2; ++y) {
        uint8_t *top = (uint8_t *)rgba + y * stride;
        uint8_t *bottom = (uint8_t *)rgba + (height - 1 - y) * stride;
        memcpy(tmp, top, stride);
        memcpy(top, bottom, stride);
        memcpy(bottom, tmp, stride);
    }
    SDL_free(tmp);
    return true;
}
#endif

void sr_device_shutdown_graphics(void) {
#if defined(SOKOL_GLES3)
#if defined(__ANDROID__)
    const bool lost = SDL_GL_GetCurrentContext() != context;
#else
    const bool lost = SDL_AtomicSet(&context_lost, 0) != 0;
#endif
    if (lost) {
        // SDL and WebGL can already have installed a new context that reuses
        // old names. Sokol has no abandon call. Only the listener and resource
        // pools own CPU allocations on GLES, so run just that part of sg_shutdown.
        _sg_discard_commit_listeners();
        _sg_discard_pools(&_sg.pools);
        _sg_clear(&_sg, sizeof(_sg));
        return;
    }
#endif
    sg_shutdown();
}
