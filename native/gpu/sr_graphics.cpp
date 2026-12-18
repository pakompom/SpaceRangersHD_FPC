// Shared screen and scene targets.
#include "sr_device.h"
#include <MatrixPlatform/RenderTarget.h>
#include <SDL.h>
#include "screen.glsl.h"
#include <algorithm>
#include <array>
#include <cstring>
#include <utility>
#include <vector>

static_assert(sizeof(SDL_Vertex) == 20 && sizeof(SDL_Rect) == 16, "Pascal ABI mismatch");

namespace {
struct Pixels {
    sg_image image{};
    sg_view view{};

    bool init(const sg_image_desc &desc) {
        image = sg_make_image(desc);
        if (sg_query_image_state(image) != SG_RESOURCESTATE_VALID)
            return false;
        sg_view_desc v{};
        v.texture.image = image;
        view = sg_make_view(v);
        return sg_query_view_state(view) == SG_RESOURCESTATE_VALID;
    }

    void release() {
        sg_destroy_view(view);
        sg_destroy_image(image);
        *this = {};
    }
};

void commit();
MatrixRenderDevice device{0, 1, commit, {}, nullptr};

struct Surface {
    MatrixRenderTarget target{};
    Pixels color;
    sg_image depth{}, multisample{};

    bool create(int w, int h, int samples, bool withDepth) {
        sg_image_desc desc{};
        desc.width = w;
        desc.height = h;
        desc.sample_count = 1;
        desc.pixel_format = SG_PIXELFORMAT_RGBA8;
        desc.usage.color_attachment = samples == 1;
        desc.usage.resolve_attachment = samples > 1;
        desc.label = withDepth ? "Scene color" : "Game screen";
        if (!color.init(desc))
            return false;
        target.width = w;
        target.height = h;
        target.color = desc.pixel_format;
        target.samples = samples;
        target.device = &device;
        target.generation = device.generation;
        auto &attachments = target.pass.attachments;
        sg_view_desc view{};
        if (samples > 1) {
            view.resolve_attachment.image = color.image;
            attachments.resolves[0] = sg_make_view(view);
            if (sg_query_view_state(attachments.resolves[0]) != SG_RESOURCESTATE_VALID)
                return false;
            desc.usage = {};
            desc.usage.color_attachment = true;
            desc.sample_count = samples;
            desc.label = "Scene multisample";
            multisample = sg_make_image(desc);
            if (sg_query_image_state(multisample) != SG_RESOURCESTATE_VALID)
                return false;
        }
        view = {};
        view.color_attachment.image = samples > 1 ? multisample : color.image;
        attachments.colors[0] = sg_make_view(view);
        if (sg_query_view_state(attachments.colors[0]) != SG_RESOURCESTATE_VALID)
            return false;
        if (withDepth) {
            desc.usage = {};
            desc.usage.depth_stencil_attachment = true;
            desc.pixel_format = SG_PIXELFORMAT_DEPTH_STENCIL;
            desc.label = "Scene depth and stencil";
            depth = sg_make_image(desc);
            if (sg_query_image_state(depth) != SG_RESOURCESTATE_VALID)
                return false;
            view = {};
            view.depth_stencil_attachment.image = depth;
            attachments.depth_stencil = sg_make_view(view);
            if (sg_query_view_state(attachments.depth_stencil) != SG_RESOURCESTATE_VALID)
                return false;
        }
        return true;
    }

    void release() {
        auto &attachments = target.pass.attachments;
        sg_destroy_view(attachments.depth_stencil);
        sg_destroy_view(attachments.resolves[0]);
        sg_destroy_view(attachments.colors[0]);
        sg_destroy_image(multisample);
        sg_destroy_image(depth);
        color.release();
        *this = {};
    }
};

struct Batch {
    sg_view view;
    SDL_Rect clip;
    int first, count;
    bool linear;
};

struct SpriteQueue {
    std::vector<SDL_Vertex> vertices;
    std::vector<Batch> batches;
    bool clear = false;
    uint32_t background = 0;

    void reset() {
        clear = false;
        vertices.clear();
        batches.clear();
    }

    void add(const SDL_Vertex *v, int count, SDL_Rect clip, sg_view view, bool linear) {
        const int first = int(vertices.size());
        if (count == 4)
            vertices.insert(vertices.end(), {v[0], v[1], v[2], v[0], v[2], v[3]});
        else
            vertices.insert(vertices.end(), v, v + count);
        const int added = int(vertices.size()) - first;
        // Only adjacent draws with the same state can merge. Layer order
        // matters even when two sprites use the same atlas.
        if (!batches.empty()) {
            auto &last = batches.back();
            if (last.view.id == view.id && last.linear == linear &&
                SDL_RectEquals(&last.clip, &clip)) {
                last.count += added;
                return;
            }
        }
        batches.push_back({view, clip, first, added, linear});
    }
};

struct Graphics {
    Surface screen, scene;
    int requested_samples = 0;
    sg_pixel_format output{};
    bool rgb565 = false;
    sg_pipeline sprites{}, copy{}, present{}, adjust{};
    sg_sampler nearest{}, linear{};
    Pixels white, ramp;
    std::array<uint8_t, 256> gamma{};
    bool apply_gamma = false;
    SpriteQueue queue;
    std::vector<uint32_t> converted;
    std::vector<Pixels> retired;
    sg_buffer buffer{};
    size_t capacity = 0;
    uint64_t spriteFrame = 1;
};
Graphics gpu;

void log_message(const char *, uint32_t level, uint32_t item, const char *message, uint32_t line,
                 const char *, void *) {
    if (level > 2)
        return;
    SDL_LogMessage(SDL_LOG_CATEGORY_RENDER,
                   level < 2 ? SDL_LOG_PRIORITY_ERROR : SDL_LOG_PRIORITY_WARN,
                   "sokol_gfx %u at %u: %s", item, line, message ? message : "see SG_LOGITEM_*");
}

sg_color unpack(uint32_t color) {
    return {float((color >> 16) & 255) / 255, float((color >> 8) & 255) / 255,
            float(color & 255) / 255, float(color >> 24) / 255};
}

bool setup(sg_environment environment) {
    ++device.generation;
    gpu.output = environment.defaults.color_format;
    environment.defaults.depth_format = SG_PIXELFORMAT_NONE;
    environment.defaults.sample_count = 1;
    sg_desc desc{};
    desc.environment = environment;
    desc.logger.func = log_message;
    // Large mod maps use over 6500 images and 11000 views before accounting
    // for the suspended game.
    // These are handle slots. The images themselves are allocated on demand.
    desc.image_pool_size = 8192;
    desc.view_pool_size = 16384;
    desc.buffer_pool_size = 2048;
    desc.sampler_pool_size = 256;
    desc.pipeline_pool_size = 1024;
    // Metal reserves one buffer per in-flight frame, even outside a scene.
    // The engine splits larger submissions using this same budget.
    desc.uniform_buffer_size = 2 * 1024 * 1024;
    sg_setup(desc);
    if (!sg_isvalid())
        return false;
    const auto packed = sg_query_pixelformat(SG_PIXELFORMAT_RGB565);
    gpu.rgb565 = packed.sample && packed.filter;
    const auto backend = sg_query_backend();
    const sg_shader sprite = sg_make_shader(sprite_shader_desc(backend));
    const sg_shader blit = sg_make_shader(blit_shader_desc(backend));
    const sg_shader gamma = sg_make_shader(gamma_blit_shader_desc(backend));
    for (auto shader : {sprite, blit, gamma})
        if (sg_query_shader_state(shader) != SG_RESOURCESTATE_VALID)
            return false;

    sg_pipeline_desc p{};
    p.depth.pixel_format = SG_PIXELFORMAT_NONE;
    p.colors[0].pixel_format = SG_PIXELFORMAT_RGBA8;
    p.shader = blit;
    gpu.copy = sg_make_pipeline(p);
    p.colors[0].pixel_format = gpu.output;
    gpu.present = gpu.output == SG_PIXELFORMAT_RGBA8 ? gpu.copy : sg_make_pipeline(p);
    p.shader = gamma;
    gpu.adjust = sg_make_pipeline(p);
    p.shader = sprite;
    p.layout.buffers[0].stride = sizeof(SDL_Vertex);
    p.layout.attrs[ATTR_sprite_position].format = SG_VERTEXFORMAT_FLOAT2;
    p.layout.attrs[ATTR_sprite_color].format = SG_VERTEXFORMAT_UBYTE4N;
    p.layout.attrs[ATTR_sprite_texcoord].format = SG_VERTEXFORMAT_FLOAT2;
    p.colors[0].pixel_format = SG_PIXELFORMAT_RGBA8;
    auto &blend = p.colors[0].blend;
    blend.enabled = true;
    blend.src_factor_rgb = SG_BLENDFACTOR_SRC_ALPHA;
    blend.dst_factor_rgb = SG_BLENDFACTOR_ONE_MINUS_SRC_ALPHA;
    blend.src_factor_alpha = SG_BLENDFACTOR_ONE;
    blend.dst_factor_alpha = SG_BLENDFACTOR_ONE_MINUS_SRC_ALPHA;
    gpu.sprites = sg_make_pipeline(p);
    for (auto pipeline : {gpu.sprites, gpu.copy, gpu.present, gpu.adjust})
        if (sg_query_pipeline_state(pipeline) != SG_RESOURCESTATE_VALID)
            return false;

    sg_sampler_desc sampler{};
    sampler.wrap_u = sampler.wrap_v = SG_WRAP_CLAMP_TO_EDGE;
    gpu.nearest = sg_make_sampler(sampler);
    sampler.min_filter = sampler.mag_filter = SG_FILTER_LINEAR;
    gpu.linear = sg_make_sampler(sampler);
    if (sg_query_sampler_state(gpu.nearest) != SG_RESOURCESTATE_VALID ||
        sg_query_sampler_state(gpu.linear) != SG_RESOURCESTATE_VALID)
        return false;
    const uint32_t white = 0xffffffff;
    sg_image_desc image{};
    image.width = image.height = 1;
    image.pixel_format = SG_PIXELFORMAT_RGBA8;
    image.data = {&white, sizeof white};
    for (int i = 0; i < 256; ++i)
        gpu.gamma[i] = uint8_t(i);
    return gpu.white.init(image);
}

void release_graphics() {
    if (sg_isvalid())
        sr_device_shutdown_graphics();
    device.screen = {};
    gpu = {};
}

void commit() {
    sg_commit();
    ++device.frame;
    // A scene can exhaust its uniform storage while the loading panel
    // still has CPU-side draws referencing earlier versions of sprites.
    if (!gpu.queue.batches.empty())
        return;
    ++gpu.spriteFrame;
    for (auto &old : gpu.retired)
        old.release();
    gpu.retired.clear();
}

bool upload_vertices(const std::vector<SDL_Vertex> &vertices) {
    const auto bytes = vertices.size() * sizeof(SDL_Vertex);
    if (bytes > gpu.capacity) {
        sg_destroy_buffer(gpu.buffer);
        sg_buffer_desc desc{};
        desc.size = std::max<size_t>(64 * 1024, gpu.capacity);
        while (desc.size < bytes)
            desc.size *= 2;
        desc.usage.vertex_buffer = desc.usage.write_transient = true;
        desc.label = "2D vertices";
        gpu.buffer = sg_make_buffer(desc);
        if (sg_query_buffer_state(gpu.buffer) != SG_RESOURCESTATE_VALID) {
            gpu.capacity = 0;
            return false;
        }
        gpu.capacity = desc.size;
    }
    sg_write_buffer_desc write{};
    write.src.data = {vertices.data(), bytes};
    write.dst.buffer = gpu.buffer;
    write.size = bytes;
    sg_write_buffer_transient(write);
    return true;
}

bool flush() {
    auto &q = gpu.queue;
    if (!q.clear && q.batches.empty())
        return true;
    if (!q.batches.empty() && !upload_vertices(q.vertices))
        return false;
    const auto &target = gpu.screen.target;
    sg_pass pass = target.pass;
    auto &color = pass.action.colors[0];
    color.load_action = q.clear ? SG_LOADACTION_CLEAR : SG_LOADACTION_LOAD;
    color.clear_value = unpack(q.background);
    sg_begin_pass(pass);
    if (!q.batches.empty()) {
        sg_apply_pipeline(gpu.sprites);
        const projection_t projection{{2.0f / target.width, -2.0f / target.height, -1, 1}};
        sg_apply_uniforms(UB_projection, {&projection, sizeof projection});
        sg_bindings bindings{};
        bindings.vertex_buffers[0] = gpu.buffer;
        SDL_Rect clip{0, 0, target.width, target.height};
        for (const auto &batch : q.batches) {
            if (!SDL_RectEquals(&clip, &batch.clip)) {
                clip = batch.clip;
                sg_apply_scissor_rect(clip.x, clip.y, clip.w, clip.h, true);
            }
            const auto sampler = batch.linear ? gpu.linear : gpu.nearest;
            if (bindings.views[VIEW_sprite].id != batch.view.id ||
                bindings.samplers[SMP_sprite_sampler].id != sampler.id) {
                bindings.views[VIEW_sprite] = batch.view;
                bindings.samplers[SMP_sprite_sampler] = sampler;
                sg_apply_bindings(bindings);
            }
            sg_draw(batch.first, batch.count, 1);
        }
    }
    sg_end_pass();
    q.reset();
    return true;
}

bool set_gamma(const uint8_t *gamma) {
    if (!gamma)
        return true;
    if (!std::memcmp(gamma, gpu.gamma.data(), 256))
        return true;
    bool adjusted = false;
    for (int i = 0; i < 256; ++i)
        adjusted |= gamma[i] != i;
    Pixels next;
    if (adjusted) {
        sg_image_desc desc{};
        desc.width = 256;
        desc.height = 1;
        desc.pixel_format = SG_PIXELFORMAT_R8;
        desc.data = {gamma, 256};
        if (!next.init(desc)) {
            next.release();
            return false;
        }
    }
    gpu.ramp.release();
    gpu.ramp = next;
    std::memcpy(gpu.gamma.data(), gamma, 256);
    gpu.apply_gamma = adjusted;
    return true;
}

void blit(const Surface &src, const SDL_Rect &out, sg_pipeline pipeline, bool gamma) {
    sg_apply_viewport(out.x, out.y, out.w, out.h, true);
    sg_apply_pipeline(pipeline);
    const bool top = sg_query_features().origin_top_left;
    const orientation_t orientation{{top ? 1.f : -1.f, top ? 0.f : 1.f, 0, 0}};
    sg_apply_uniforms(UB_orientation, {&orientation, sizeof orientation});
    sg_bindings bindings{};
    bindings.views[VIEW_screen] = src.color.view;
    const bool integer = out.w % src.target.width == 0 && out.h % src.target.height == 0;
    bindings.samplers[SMP_screen_sampler] = integer ? gpu.nearest : gpu.linear;
    if (gamma) {
        bindings.views[VIEW_ramp] = gpu.ramp.view;
        bindings.samplers[SMP_ramp_sampler] = gpu.nearest;
    }
    sg_apply_bindings(bindings);
    sg_draw(0, 3, 1);
}

void copy_surface(const Surface &src, const Surface &dst) {
    auto pass = dst.target.pass;
    pass.action.colors[0].load_action = SG_LOADACTION_DONTCARE;
    sg_begin_pass(pass);
    blit(src, {0, 0, dst.target.width, dst.target.height}, gpu.copy, false);
    sg_end_pass();
}

int presentAcquired(const Surface *src, const SDL_Rect *output, sg_swapchain target, int acquired) {
    sg_pass pass{};
    pass.swapchain = target;
    pass.swapchain.color_format = gpu.output;
    pass.swapchain.depth_format = SG_PIXELFORMAT_NONE;
    pass.swapchain.sample_count = 1;
    pass.action.colors[0].load_action = SG_LOADACTION_CLEAR;
    pass.action.colors[0].clear_value = {0, 0, 0, 1};
    if (acquired > 0) {
        sg_begin_pass(pass);
        if (src && output && output->w > 0 && output->h > 0) {
            blit(*src, *output, gpu.apply_gamma ? gpu.adjust : gpu.present, gpu.apply_gamma);
        }
        sg_end_pass();
    }
    commit();
    const int result = sr_device_end(acquired > 0);
    return acquired < 0 ? acquired : result;
}

int present(const Surface *src, const SDL_Rect *output) {
    sg_swapchain target{};
    const int acquired = sr_device_acquire(&target);
    return presentAcquired(src, output, target, acquired);
}

#if defined(__ANDROID__)
// One GL context, one outstanding packet. Keep the context on this
// thread across battle frames. SDL must have it back on the event thread
// before backing up the surface on pause, or before any host 2D work.
struct SceneWorker {
    SDL_Thread *thread{};
    SDL_sem *ready{}, *done{};
    SDL_Window *window{};
    SDL_GLContext context{};
    MatrixRenderTask task{};
    void *data{};
    bool busy{}, attached{};

    static int SDLCALL loop(void *self) {
        auto &w = *static_cast<SceneWorker *>(self);
        w.attached = SDL_GL_MakeCurrent(w.window, w.context) == 0;
        if (!w.attached)
            SDL_LogWarn(SDL_LOG_CATEGORY_RENDER, "Cannot attach scene context: %s", SDL_GetError());
        SDL_SemPost(w.done);
        if (!w.attached)
            return 0;
        for (;;) {
            SDL_SemWait(w.ready);
            if (!w.task)
                break;
            w.task(w.data);
            SDL_SemPost(w.done);
        }
        SDL_GL_MakeCurrent(w.window, nullptr);
        return 0;
    }

    bool start() {
        if (thread)
            return true;
        window = SDL_GL_GetCurrentWindow();
        context = SDL_GL_GetCurrentContext();
        ready = SDL_CreateSemaphore(0);
        done = SDL_CreateSemaphore(0);
        if (ready && done && context && SDL_GL_MakeCurrent(window, nullptr) == 0) {
            thread = SDL_CreateThread(loop, "Matrix GL", this);
            if (thread) {
                SDL_SemWait(done);
                if (attached)
                    return true;
                SDL_WaitThread(thread, nullptr);
                thread = nullptr;
            }
            if (SDL_GL_MakeCurrent(window, context) < 0)
                SDL_LogError(SDL_LOG_CATEGORY_RENDER, "Restoring scene context: %s", SDL_GetError());
        }
        SDL_LogWarn(SDL_LOG_CATEGORY_RENDER, "Keeping GL on the game thread");
        stop();
        return false;
    }

    void wait() {
        if (busy) {
            SDL_SemWait(done);
            busy = false;
        }
    }

    void submit(MatrixRenderTask fn, void *arg) {
        SDL_assert(thread && !busy);
        task = fn;
        data = arg;
        busy = true;
        SDL_SemPost(ready);
    }

    void run(MatrixRenderTask fn, void *arg) {
        if (thread) {
            submit(fn, arg);
            wait();
        } else {
            fn(arg);
        }
    }

    void stop() {
        if (thread) {
            wait();
            submit(nullptr, nullptr);
            SDL_WaitThread(thread, nullptr);
            if (SDL_GL_MakeCurrent(window, context) < 0)
                SDL_LogError(SDL_LOG_CATEGORY_RENDER, "Restoring scene context: %s", SDL_GetError());
        }
        if (ready) SDL_DestroySemaphore(ready);
        if (done) SDL_DestroySemaphore(done);
        *this = {};
    }
};
SceneWorker worker;
bool sceneSuspended;

void invoke(MatrixRenderTask fn, void *data);
void releaseSceneContext();
MatrixRenderQueue queue{invoke, releaseSceneContext, nullptr, nullptr};

void invoke(MatrixRenderTask fn, void *data) {
    // Both previously presented work and an EndScene still waiting for
    // its present must execute before a synchronous device operation.
    worker.wait();
    if (auto draw = std::exchange(queue.draw, nullptr))
        worker.run(draw, queue.data);
    if (fn)
        worker.run(fn, data);
}

void releaseSceneContext() {
    invoke(nullptr, nullptr);
    if (worker.thread)
        worker.stop();
}

int SDLCALL watchLifecycle(void *, SDL_Event *event) {
    // Android emits this on the event thread before backing up EGL.
    // Resize events can hold the activity mutex needed by SwapWindow,
    // and termination can run on the Java thread. Drain those at the
    // normal scene resize and shutdown boundaries instead.
    if (event->type == SDL_APP_WILLENTERBACKGROUND) {
        // The app can drain queued input over several polls before SDL
        // backs up EGL. Don't let an intervening frame restart the worker.
        sceneSuspended = true;
        releaseSceneContext();
    } else if (event->type == SDL_APP_DIDENTERFOREGROUND) {
        sceneSuspended = false;
    }
    return 1;
}

// Do all window queries on the game thread. The worker only needs the
// existing scene, the output rectangle and the acquired swapchain.
bool presentScene(const SDL_Rect &out) {
    if (sceneSuspended)
        return false;
    worker.wait();
    struct Presentation {
        sg_swapchain target;
        SDL_Rect output;
        MatrixRenderTask draw;
        void *data;
    };
    // One slot, reused only after wait(). No references to the caller's
    // stack or the pending pass the game may record next.
    static Presentation frame;
    frame.target = {};
    if (sr_device_acquire(&frame.target) <= 0)
        return false;
    if (!worker.start()) {
        device.queue = nullptr;
        return false;
    }
    frame.output = out;
    frame.draw = std::exchange(queue.draw, nullptr);
    frame.data = queue.data;
    worker.submit([](void *data) {
        const auto &p = *static_cast<const Presentation *>(data);
        p.draw(p.data);
        presentAcquired(&gpu.scene, &p.output, p.target, 1);
    }, &frame);
    return true;
}
#else
void releaseSceneContext() {}
#endif
} // namespace

#if defined(__ANDROID__)
extern "C" void sr_device_sync(void) { releaseSceneContext(); }
#endif

struct sr_texture {
    Pixels pixels;
    uint32_t generation = 0;
    sg_buffer staging{};
    uint64_t used = 0;

    // Playback frames can span several presents. The image must persist, while
    // only the staging buffer is transient. A second version in the same
    // batch takes the normal replacement path so earlier draws keep theirs.
    bool updateFrame(const sg_image_desc &desc) {
        const auto image = pixels.image;
        if (!image.id || used == gpu.spriteFrame || !sg_query_image_usage(image).copy_dst ||
            sg_query_image_width(image) != desc.width ||
            sg_query_image_height(image) != desc.height)
            return false;
        if (!staging.id) {
            sg_buffer_desc buffer{};
            buffer.size = desc.data.size;
            buffer.usage.staging_buffer = buffer.usage.copy_src = buffer.usage.write_transient =
                true;
            staging = sg_make_buffer(buffer);
            if (sg_query_buffer_state(staging) != SG_RESOURCESTATE_VALID)
                return false;
        }
        sg_write_buffer_desc write{};
        write.src.data = desc.data;
        write.dst.buffer = staging;
        sg_write_buffer_transient(write);
        sg_copy_buffer_to_image_desc copy{};
        copy.src.buffer = staging;
        copy.dst.image = image;
        sg_copy_buffer_to_image(copy);
        used = gpu.spriteFrame;
        return true;
    }

    void retire() {
        if (staging.id)
            sg_destroy_buffer(staging);
        staging = {};
        if (used == gpu.spriteFrame)
            gpu.retired.push_back(pixels);
        else
            pixels.release();
        pixels = {};
        used = 0;
    }
};

int sr_gpu_open(SDL_Window *window, int vsync) {
    if (sg_isvalid())
        return SDL_SetError("A graphics device is already active");
    sg_environment env{};
    if (!sr_device_open(window, &env)) {
        sr_device_close();
        return -1;
    }
    if (!setup(env)) {
        sr_gpu_close();
        return SDL_SetError("Failed to initialize the %s graphics pipeline", sr_gpu_backend());
    }
#if defined(__ANDROID__)
    sceneSuspended = false;
    SDL_AddEventWatch(watchLifecycle, nullptr);
    device.queue = &queue;
#endif
    if (sr_gpu_vsync(vsync) < 0)
        SDL_LogWarn(SDL_LOG_CATEGORY_RENDER, "Swap interval: %s", SDL_GetError());
    return 0;
}

void sr_gpu_close() {
#if defined(__ANDROID__)
    SDL_DelEventWatch(watchLifecycle, nullptr);
    device.queue = nullptr;
#endif
    releaseSceneContext();
    release_graphics();
    sr_device_close();
}

int sr_gpu_reset() {
    releaseSceneContext();
    if (!sg_isvalid())
        return SDL_SetError("Graphics device is closed");
    auto env = sg_query_desc().environment;
    release_graphics();
    if (!sr_device_restore(&env)) {
        sr_device_close();
        return -1;
    }
    if (!setup(env)) {
        sr_gpu_close();
        return SDL_SetError("Could not restore the graphics device");
    }
    return 0;
}

int sr_gpu_limit() { return sg_isvalid() ? sg_query_limits().max_image_size_2d : 0; }

int sr_gpu_blank() {
    releaseSceneContext();
    if (!sg_isvalid())
        return SDL_SetError("Graphics device is closed");
    sr_device_begin();
    return present(nullptr, nullptr);
}

int sr_gpu_resize(int w, int h, int preserve) {
    releaseSceneContext();
    if (w < 1 || h < 1 || w > sr_gpu_limit() || h > sr_gpu_limit())
        return SDL_SetError("Invalid game resolution %dx%d", w, h);
    sr_device_begin();
    auto &screen = gpu.screen;
    const bool same = w == screen.target.width && h == screen.target.height;
    if (!preserve)
        gpu.queue.reset();
    if (!same) {
        Surface resized;
        if (!resized.create(w, h, 1, false)) {
            resized.release();
            return SDL_SetError("Cannot create %dx%d game screen", w, h);
        }
        if (screen.color.image.id && preserve) {
            if (!flush()) {
                resized.release();
                return SDL_SetError("Cannot upload 2D vertices before resize");
            }
            copy_surface(screen, resized);
            commit();
        } else {
            sr_gpu_clear(0);
        }
        screen.release();
        screen = resized;
        device.screen = screen.color.view;
    } else if (!preserve) {
        sr_gpu_clear(0);
    }
    return 0;
}

void sr_gpu_clear(uint32_t color) {
    releaseSceneContext();
    gpu.queue.reset();
    gpu.queue.clear = true;
    gpu.queue.background = color;
}

int sr_gpu_upload(sr_texture **handle, int format, int w, int h, const void *data, int pitch) try {
    releaseSceneContext();
    if (!handle || !data || format < SR_RGB565 || format > SR_STREAM_ARGB8888 || w <= 0 || h <= 0 ||
        w > sr_gpu_limit() || h > sr_gpu_limit() || pitch < w * (format == SR_RGB565 ? 2 : 4))
        return SDL_SetError("Invalid 2D texture");
    sr_device_begin();
    if (!*handle)
        *handle = new sr_texture;
    auto &texture = **handle;
    if (texture.generation != device.generation) {
        texture = {};
        texture.generation = device.generation;
    }

    // The sprite shader samples BGRA. Keep opaque 16-bit artwork at its
    // original depth where the device can sample and filter RGB565.
    const bool packed = format == SR_RGB565 && gpu.rgb565;
    const int stride = w * (packed ? 2 : 4);
    const size_t bytes = size_t(stride) * h;
    if (format == SR_RGB565 || format == SR_XRGB8888 || pitch != w * 4) {
        gpu.converted.resize((bytes + 3) / 4);
        if (packed) {
            // The shader swaps red and blue for every sprite, so the packed
            // path needs BGR565 too. Odd pitches can leave rows unaligned.
            for (int y = 0; y < h; ++y) {
                const auto *row = static_cast<const uint8_t *>(data) + size_t(y) * pitch;
                auto *out = reinterpret_cast<uint8_t *>(gpu.converted.data()) + size_t(y) * stride;
                for (int x = 0; x < w; ++x) {
                    uint16_t pixel;
                    std::memcpy(&pixel, row + x * 2, 2);
                    pixel = uint16_t((pixel >> 11) | (pixel & 0x07e0) | (pixel << 11));
                    std::memcpy(out + x * 2, &pixel, 2);
                }
            }
        } else if (format == SR_RGB565) {
            if (SDL_ConvertPixels(w, h, SDL_PIXELFORMAT_RGB565, data, pitch,
                                  SDL_PIXELFORMAT_ARGB8888, gpu.converted.data(), stride) < 0)
                return -1;
        } else {
            // Fold opacity into the copy, even when rows are unaligned.
            const uint32_t alpha = format == SR_XRGB8888 ? 0xff000000 : 0;
            for (int y = 0; y < h; ++y) {
                const auto *row = static_cast<const uint8_t *>(data) + size_t(y) * pitch;
                auto *out = gpu.converted.data() + y * w;
                for (int x = 0; x < w; ++x) {
                    uint32_t pixel;
                    std::memcpy(&pixel, row + x * 4, 4);
                    out[x] = pixel | alpha;
                }
            }
        }
        data = gpu.converted.data();
    }

    sg_image_desc desc{};
    desc.width = w;
    desc.height = h;
    desc.pixel_format = packed ? SG_PIXELFORMAT_RGB565 : SG_PIXELFORMAT_RGBA8;
    desc.data = {data, bytes};
    // Repeated updates keep a staging buffer as large as the image. Video
    // and delta animations reuse it across frames, unlike most edited sprites.
    desc.usage.copy_dst = format == SR_XRGB8888 || format == SR_STREAM_ARGB8888;
    if (desc.usage.copy_dst && texture.updateFrame(desc))
        return 0;
    if (texture.pixels.image.id)
        texture.retire();
    if (!texture.pixels.init(desc)) {
        texture.pixels.release();
        return SDL_SetError("Cannot upload %dx%d game image", w, h);
    }
    return 0;
} catch (...) {
    return SDL_OutOfMemory();
}

void sr_gpu_destroy(sr_texture *handle) {
    if (!handle)
        return;
    releaseSceneContext();
    if (handle->generation == device.generation && sg_isvalid()) {
        // Normally destroyed by the host just after present. If an image
        // goes away sooner, a queued batch can still reference its view.
        try {
            handle->retire();
        } catch (...) {
            gpu.queue.reset();
            handle->pixels.release();
        }
    }
    delete handle;
}

int sr_gpu_triangles(const SDL_Vertex *vertices, int count, const SDL_Rect *clip,
                     sr_texture *texture, int linear) try {
    releaseSceneContext();
    if (!sg_isvalid() || !vertices || count <= 0 || (count != 4 && count % 3 != 0))
        return SDL_SetError("Invalid 2D geometry");
    if (texture && (texture->generation != device.generation || !texture->pixels.view.id))
        return SDL_SetError("Game image needs uploading");
    const auto &target = gpu.screen.target;
    SDL_Rect bounds{0, 0, target.width, target.height};
    if (clip && !SDL_IntersectRect(&bounds, clip, &bounds))
        return 0;
    if (texture)
        texture->used = gpu.spriteFrame;
    gpu.queue.add(vertices, count, bounds, texture ? texture->pixels.view : gpu.white.view,
                  texture && linear);
    return 0;
} catch (...) {
    gpu.queue.reset();
    return SDL_OutOfMemory();
}

int sr_gpu_present(const SDL_Rect *output, const uint8_t *gamma, int scene) {
#if defined(__ANDROID__)
    if (scene && output && device.queue && queue.draw && gpu.queue.batches.empty() &&
        !gpu.queue.clear && (!gamma || !std::memcmp(gamma, gpu.gamma.data(), 256)) &&
        presentScene(*output))
        return 0;
#endif
    releaseSceneContext();
    const auto &surface = scene ? gpu.scene : gpu.screen;
    if (!surface.color.image.id)
        return SDL_SetError("No current screen");
    sr_device_begin();
    if (!flush())
        return SDL_SetError("Cannot upload 2D geometry");
    if (!set_gamma(gamma))
        return SDL_SetError("Cannot create gamma table");
    return present(&surface, output);
}

int sr_gpu_capture(void *argb, int w, int h, int scene) {
    releaseSceneContext();
    const auto &source = scene ? gpu.scene : gpu.screen;
    if (!source.color.image.id || !argb || w <= 0 || h <= 0 || w > sr_gpu_limit() ||
        h > sr_gpu_limit())
        return SDL_SetError("Invalid capture target");
    sr_device_begin();
    if (!flush())
        return SDL_SetError("Cannot upload 2D geometry");
    Surface resized;
    sg_image image = source.color.image;
    if (source.target.width != w || source.target.height != h) {
        if (!resized.create(w, h, 1, false)) {
            resized.release();
            return SDL_SetError("Cannot allocate capture target");
        }
        copy_surface(source, resized);
        image = resized.color.image;
    }
    commit();
    const bool ok = sr_device_read(image, argb, w, h);
    resized.release();
    if (!ok)
        return SDL_SetError("Cannot read screen pixels");
    auto *pixels = static_cast<uint32_t *>(argb);
    for (size_t i = 0; i < size_t(w) * h; ++i) {
        const auto color = pixels[i];
        pixels[i] = 0xff000000 | ((color & 0xff) << 16) | (color & 0xff00) | ((color >> 16) & 0xff);
    }
    return 0;
}

MatrixRenderTarget *sr_gpu_scene_target(int w, int h, int samples) {
    if (!sg_isvalid()) {
        SDL_SetError("Graphics device is closed");
        return nullptr;
    }
    sr_device_begin();
    auto &scene = gpu.scene;
    if (scene.color.image.id && scene.target.width == w && scene.target.height == h &&
        samples == gpu.requested_samples)
        return &scene.target;
    releaseSceneContext();
    if (w < 1 || h < 1 || w > sr_gpu_limit() || h > sr_gpu_limit()) {
        SDL_SetError("Invalid scene resolution %dx%d", w, h);
        return nullptr;
    }
    scene.release();
    gpu.requested_samples = samples;
    for (int n = sr_gpu_samples(samples); n >= 1; n /= 2) {
        if (scene.create(w, h, n, true))
            return &scene.target;
        scene.release();
    }
    SDL_SetError("Cannot allocate scene target %dx%d", w, h);
    return nullptr;
}

void sr_gpu_release_scene() {
    releaseSceneContext();
    if (gpu.scene.color.image.id) {
        sr_device_begin();
        commit();
        gpu.scene.release();
    }
}
