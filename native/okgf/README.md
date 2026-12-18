# HD image processing

The game owns this subset of [OKGF](https://github.com/pakompom/okgf) under
the [MIT license](LICENSE). Use the [game build](../../BUILDING.md). It includes
the image code in `sr_gpu` on every target, including SDL-only builds.
The CPU code also serves the SDL renderer and offscreen previews.

Keep asset lifetimes, layout, animation state and ZL envelopes in Pascal.
Declare C entry points in [GR_Native](../../source/graphics/GR_Native.pas).
The C code handles image codecs, decompression and pixel operations on caller
buffers. It has no dependency on SDL, the GPU or Matrix.
