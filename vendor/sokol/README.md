# Sokol graphics

The shared graphics backend is based on the
[sokol_gfx.h](https://github.com/floooh/sokol/tree/6658226af31cb10cc5857b188a10925a30409350)
header under the [zlib license](LICENSE). The game and MatrixGame share this
header. Define `SOKOL_IMPL` once per executable or library that owns a device,
as in [the Metal backend](../../native/gpu/sr_gpu_metal.m) or
[the other graphics backends](../../native/gpu/sr_gpu.c).

The local `SG_PIXELFORMAT_RGB565` addition keeps the host's 16-bit artwork
in native texture storage. Check sampling and filtering support before use.
When updating Sokol, preserve the local changes listed at the top of
[sokol_gfx.h](sokol_gfx.h) and rebuild the game and battle engine together.

Shaders are generated with
[sokol-shdc](https://github.com/floooh/sokol-tools-bin/tree/4f5b2796806875dcf0a5a5dfa9f9dab462726a5e).
Keep the generated headers beside their GLSL sources so cross builds need no
host shader toolchain. Generate source for each platform with
`--no-log-cmdline -l glsl410:glsl300es:hlsl5:metal_macos:metal_ios:metal_sim`.
