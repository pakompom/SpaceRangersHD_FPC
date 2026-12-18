// Exercise the same ABI and byte layout used by GameGraphics without assets.
#define SDL_MAIN_HANDLED
#include <SDL.h>
#include "../sr_gpu.h"
#include <MatrixPlatform/RenderTarget.h>
#include <array>
#include <cstdio>
#include <cstdlib>

namespace {
constexpr int W = 16, H = 10;
constexpr uint32_t Red = 0xffff0000, Green = 0xff00ff00, Blue = 0xff0000ff;
constexpr SDL_Rect left{0, 0, W / 2, H}, right{W / 2, 0, W / 2, H};

void check(bool success, const char *message) {
    if (!success) {
        std::fprintf(stderr, "%s (%s)\n", message, SDL_GetError());
        std::exit(1);
    }
}

void quad(sr_texture *texture, const SDL_Rect *clip = nullptr,
          SDL_Color tint = {255, 255, 255, 255}, bool linear = false) {
    const SDL_Vertex vertices[] = {{{0, 0}, tint, {0, 0}},
                                   {{W, 0}, tint, {1, 0}},
                                   {{W, H}, tint, {1, 1}},
                                   {{0, H}, tint, {0, 1}}};
    check(sr_gpu_triangles(vertices, 4, clip, texture, linear) == 0, "queue quad");
}

void expect(uint32_t a, uint32_t b, bool vertical = false) {
    std::array<uint32_t, W * H> pixels;
    check(sr_gpu_capture(pixels.data(), W, H, 0) == 0, "screen readback");
    for (int y = 0; y < H; ++y)
        for (int x = 0; x < W; ++x)
            check(pixels[y * W + x] == ((vertical ? y < H / 2 : x < W / 2) ? a : b),
                  "unexpected pixel color, clip or orientation");
}

void exercise() {
    check(sr_gpu_blank() == 0 && sr_gpu_resize(W, H, 0) == 0, "prepare window");
    check(sr_gpu_resize(0, H, 0) < 0 && !sr_gpu_scene_target(-1, H, 1),
          "reject invalid render sizes");
    SDL_ClearError();
    sr_gpu_clear(Blue);
    quad(nullptr, &left, {255, 0, 0, 255});
    expect(Red, Blue);

    sr_texture *texture = nullptr;
    auto upload = [&](uint32_t color) {
        check(sr_gpu_upload(&texture, SR_ARGB8888, 1, 1, &color, 4) == 0, "upload color");
    };
    upload(Green);
    quad(texture, &left);
    upload(Red);
    quad(texture, &right);
    expect(Green, Red);
    upload(Blue);
    quad(texture, &right);
    expect(Green, Blue);

    // An edited image can be drawn unchanged again after a frame boundary.
    sr_gpu_clear(Red);
    quad(texture, &left);
    expect(Blue, Red);

    // Replacing an image must handle a new size and unaligned rows.
    const uint8_t rows[] = {0, 0, 255, 0, 0, 255, 0, 0, 0};
    check(sr_gpu_upload(&texture, SR_XRGB8888, 1, 2, rows, 5) == 0, "opaque padded image");
    quad(texture);
    expect(Red, Blue, true);
    const uint32_t movie[] = {0x0000ff00, 0x7f00ff00};
    check(sr_gpu_upload(&texture, SR_XRGB8888, 1, 2, movie, 4) == 0, "next video frame");
    quad(texture);
    expect(Green, Green);
    quad(texture);
    expect(Green, Green);
    check(sr_gpu_upload(&texture, SR_XRGB8888, 1, 2, rows, 5) == 0, "reuse video staging");
    quad(texture, &left);
    check(sr_gpu_upload(&texture, SR_XRGB8888, 1, 2, movie, 4) == 0, "second frame in batch");
    quad(texture, &right);
    sr_gpu_destroy(texture);
    texture = nullptr;
    std::array<uint32_t, W * H> video;
    check(sr_gpu_capture(video.data(), W, H, 0) == 0, "video readback");
    check(video.front() == Red && video[W * (H - 1)] == Blue && video.back() == Green,
          "queued video versions");

    // Transparent animation pixels must reveal the prior frame, including on reuse.
    sr_gpu_clear(Blue);
    const uint32_t base[] = {Red, Green};
    check(sr_gpu_upload(&texture, SR_STREAM_ARGB8888, 1, 2, base, 4) == 0, "animation base");
    quad(texture);
    expect(Red, Green, true);
    const uint8_t delta[] = {255, 0, 0, 0, 0, 255, 0, 0, 255};
    check(sr_gpu_upload(&texture, SR_STREAM_ARGB8888, 1, 2, delta, 5) == 0, "padded animation");
    quad(texture);
    expect(Red, Blue, true);
    check(sr_gpu_upload(&texture, SR_STREAM_ARGB8888, 1, 2, base, 4) == 0, "reuse animation");
    quad(texture, &left);
    check(sr_gpu_upload(&texture, SR_STREAM_ARGB8888, 1, 2, delta, 5) == 0, "replace in batch");
    quad(texture, &right);
    sr_gpu_destroy(texture);
    texture = nullptr;
    check(sr_gpu_capture(video.data(), W, H, 0) == 0, "animation readback");
    check(video.front() == Red && video[W * (H - 1)] == Green && video.back() == Blue,
          "queued animation versions");

    // Keep an incremental screen intact across resize, scene and gamma passes.
    check(sr_gpu_samples(0) == 1 && sr_gpu_samples(3) <= 2, "MSAA setting limits");
    auto *scene = sr_gpu_scene_target(W, H, 4);
    check(scene && scene->pass.attachments.depth_stencil.id &&
              scene->pass.attachments.colors[0].id && scene->samples <= sr_gpu_samples(4),
          "scene attachments");
    check((scene->samples == 1) == !scene->pass.attachments.resolves[0].id, "MSAA resolve");
    const auto generation = scene->generation;
    const auto *device = scene->device;
    const auto screen = device->screen;
    check(screen.id, "sampleable screen");
    const auto frame = device->frame;
    upload(Green);
    quad(texture, &left);
    upload(Blue);
    device->commit();
    check(device->frame == frame + 1, "scene submission");
    quad(texture, &right);
    expect(Green, Blue);
    sr_gpu_release_scene();
    check(sr_gpu_resize(2 * W, 2 * H, 1) == 0, "resize");
    check(device->screen.id && device->screen.id != screen.id, "resized screen view");
    std::array<uint8_t, 256> ramp;
    for (int i = 0; i < 256; ++i)
        ramp[i] = uint8_t(255 - i);
    const SDL_Rect output{0, 0, W, H};
    check(sr_gpu_present(&output, ramp.data(), 0) == 0, "gamma presentation");
    expect(Green, Blue);

    upload(Blue);
    check(sr_gpu_reset() == 0 && !device->screen.id && sr_gpu_resize(W, H, 0) == 0, "device reset");
    scene = sr_gpu_scene_target(W, H, 1);
    check(scene && device->generation != generation && scene->generation == device->generation,
          "device generation");
    sr_gpu_release_scene();
    upload(Green);
    quad(texture);
    expect(Green, Green);
    sr_gpu_destroy(texture);

    texture = nullptr;
    const uint16_t padded[] = {0xf800, 0, 0x001f, 0};
    check(sr_gpu_upload(&texture, SR_RGB565, 1, 2, padded, 4) == 0, "padded RGB565");
    quad(texture);
    expect(Red, Blue, true);

    // Sample the same 16-bit image with two different filters in one frame.
    // Row 4 lies 40% of the way from red to blue with bilinear filtering.
    quad(texture, &left);
    quad(texture, &right, {255, 255, 255, 255}, true);
    std::array<uint32_t, W * H> pixels;
    check(sr_gpu_capture(pixels.data(), W, H, 0) == 0, "filtered screen readback");
    const uint32_t mix = pixels[4 * W + W - 1];
    check(pixels[4 * W] == Red && (mix & 0xff00ff00) == 0xff000000 &&
              std::abs(int(mix >> 16 & 255) - 153) <= 1 && std::abs(int(mix & 255) - 102) <= 1,
          "independent nearest and linear RGB565 sampling");
    sr_gpu_destroy(texture);
}
} // namespace

int main() {
    SDL_SetMainReady();
    check(SDL_Init(SDL_INIT_VIDEO) == 0, "initialize SDL");
    auto *window =
        SDL_CreateWindow("Screen test", 0, 0, 64, 64, SDL_WINDOW_HIDDEN | sr_gpu_window_flags());
    check(window && sr_gpu_open(window, 0) == 0, "open device");
    check(sr_gpu_open(window, 0) < 0, "reject a second device");
    exercise();
    const auto *scene = sr_gpu_scene_target(W, H, 1);
    check(scene, "scene before shutdown");
    const auto *device = scene->device;
    sr_gpu_close();
    sr_gpu_release_scene();
    sr_gpu_close();
    check(!device->screen.id && sr_gpu_reset() < 0 && sr_gpu_limit() == 0 &&
              sr_gpu_samples(4) == 1 && !sr_gpu_scene_target(W, H, 1),
          "closed graphics device");
    std::printf("%s screen checks passed\n", sr_gpu_backend());
    SDL_DestroyWindow(window);
    SDL_Quit();
}
