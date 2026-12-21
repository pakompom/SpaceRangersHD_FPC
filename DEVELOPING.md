# Development notes

The game source is in `source/`, platform support in `platform/`, native
libraries and graphics in `native/`, and build scripts in `tools/`.
Development uses AI assistance through Codex.

## Graphics

`GameWindow` owns the SDL window and event pump. `GameGraphics` and
`native/gpu` handle presentation and device resets. The [CPU image module](native/okgf/)
decodes and processes images through `GR_Native`. Keep texture uploads and disposal on the render
thread. During planetary battles, [MatrixGame](native/matrix/README.md)
receives raw SDL input and runs its own frame loop on the shared display.
Commit engine changes in [MatrixGame](https://github.com/pakompom/MatrixGame),
then stage `native/matrix` here to pin that revision.

- Keep [MatrixSession.pas](source/game/MatrixSession.pas) in sync with the
  [SDL2 runtime](native/matrix/MatrixGame/Hosted/SDL2/Runtime.hpp) and
  [battle services](native/matrix/MatrixLib/Platform/include/MatrixPlatform/Battle.hpp).
  Check the API version, record layout, string encoding and calling convention.
- Regenerate shader headers for `native/gpu/screen.glsl` and
  `native/matrix/MatrixLib/Render/Battle.glsl` with the
  [pinned shader compiler](native/matrix/ThirdParty/sokol/README.md).
- To test drawing without game assets, run
  `cmake --build <build-dir>/native --target sr_gpu_test` after a desktop
  build. Replace `<build-dir>` with the profile directory, such as
  `.local/release` on macOS. Run `sr_gpu_test` with the game's runtime libraries
  and a working graphics driver. It creates a hidden window.
- To compare renderers, launch the game with `SRHD_RENDERER=sdl`.

## Compiler behavior

Make compiler changes in [fpc_sr](https://github.com/pakompom/fpc_sr),
then update the `vendor/fpc` submodule.

- **`Double` variables can still get Single-precision arithmetic.**
  [`GameOptions.inc`](source/GameOptions.inc) enables `LEGACYPC24`, which rounds
  arithmetic to a 24-bit significand even when the destination is `Double`.
  This also affects instrumentation added to game units: converting absolute
  clock readings to floating-point seconds before subtracting can erase short
  intervals. Keep timestamps and subtraction in 64-bit integer ticks or
  nanoseconds; convert only the elapsed interval for display.

- **Turning that directive off does not reset the CPU's precision mode.**
  On x86, game threads also set x87 to 24-bit precision. The setting follows the
  thread into called code, including code compiled without `LEGACYPC24`.
  For a helper needing ordinary precision, account for both settings and restore
  any floating-point environment you change.

- **Pascal `Extended` is 8 bytes on every game target.**
  The build passes `-dFPC_DOUBLE_EXTENDED` to the x86 target RTL, packages
  and game to match Win64, ARM and Wasm. Use the same flags for standalone
  tests. Keep the original source types because `DELPHIORDER` uses them
  for scheduling. Use `ctypes.clongdouble` for a C library's `long double`.
  PC24 operations can still overflow or underflow at the limits of
  `Single`, even when the destination is `Extended`.

- **Stateful expressions need not run left-to-right.**
  `DELPHIORDER` changes FPC's usual scheduling independently of `LEGACYPC24`.
  Two RNG calls can exchange which operand receives which value yet finish with
  the same seed. Use explicit sequencing for new code with interacting effects;
  a matching final seed alone cannot verify the result.

- **A wider destination does not widen earlier integer arithmetic.**
  `DELPHIINTEGER32` keeps arithmetic on narrow operands at 32 bits. For new
  64-bit calculations, widen an operand before the operation. Script cells are
  also wide enough to carry pointers, while script scalar arithmetic stays 32-bit.

- **A copied `WideString` may still share its buffer.**
  Writing through `PWideChar` can alter the source string too. Detach the
  destination before raw writes; see `TVarEC.PackAnsiString` in
  [`EC_Expression.pas`](source/script/EC_Expression.pas).

## Checking simulation changes

Measure turn calculation separately from loading, film playback and rendering.
Run both builds from the same save with the same mods and settings. Include
the player-star and galaxy jobs and their waits. Equipment selection costs
vary with difficulty, and modded turns can spend much of their time resolving
script names.

For replay comparisons, disable chaotic random and set the same global
`RandSeed` after loading. Missiles can use this stream even in that mode.
Compare intermediate state as well as the final turn. A temporary difference
can disappear by the end, and equal seeds can hide draws assigned to different
objects. Account for script object addresses separately from scalar values.
The normal save path can run scripts and mutate the world, so keep observation
free of save side effects.

## Mobile UI

Use `GameMobileUiEnabled` for layout and `GameWindowIsMobile` for Android or
iOS host behavior. Apply layout preferences during interface reload, after
closing the old controls and before building the new ones. Close callbacks
still need the layout that created their controls.

- **Window coordinates, output pixels and game coordinates are different.**
  SDL reports window points; rendering uses physical pixels; game layout uses
  logical coordinates. `GameWindow.TGamePresentation` calculates the output
  rectangle and input conversions from the same display measurements. Android
  density defines the size of a dp; it is not the screen's measured PPI.
  `GetGameMobileUiScale` converts a desired dp size to game-screen units.

- **Scaling a control also scales its position.**
  `AbsolutePosition` and `HitTestBounds` store unscaled coordinates. The effective
  display scale multiplies both the absolute origin and the dimensions.
  Use `GI_Main.PlaceControlAtScreen` to set a rendered position and effective
  scale, or `ScaledChildPosition` to anchor a child to a moving parent. Assign
  `DisplayScale` directly only for a scale relative to the parent. Camera zoom
  uses the world's child scale so it does not resize the HUD or dialogs.

- **Drawing and input must use the same conversions.**
  Despite its name, `ScreenToLogicalPoint` accepts game-screen coordinates, not
  physical pixels. For visibility checks in scaled controls, use
  `ControlViewportBounds` and `ControlIntersectsViewport` rather than comparing
  unscaled bounds with the screen dimensions.

- **Prepare each control tree once.**
  Keep artwork replacement, reparenting and inventory cell changes separate
  from positioning controls or refreshing their text. Share measurements
  through `GI_LayoutMetrics` and keep artwork cut positions with the skin.
  Preserve corners and bevels when composing larger panels.

- **A touch gesture has one owner.**
  Controls declare whether they accept taps, held actions, dragging or scrolling.
  The recognizer sends touch and drag messages before synthesizing mouse taps.
  A tap activates its original eligible target on release. Scrolling or cancelling
  must not activate a different row under the finger. Inventory and slider drags
  keep their own behavior. Inspection selection is separate from gesture ownership.

- **Callbacks and screen changes can invalidate control references.**
  The control tree owns its children; references held by screens and helpers are
  borrowed and become invalid on a rebuild. A callback can open a dialog or
  destroy a control, so check references before using them again. Modal transitions
  cancel held actions and discard pending releases to prevent click-through.

- **Scrollable tooltips must survive leaving their source icon.**
  Hover updates and hide timers use `KeepMobileTooltipVisible` before replacing
  or hiding a description. Icon-leave callbacks use `DeferMobileTooltipLeave`.
  This keeps the tooltip open while the pointer is inside or it owns a scroll
  gesture, even if that drag leaves the frame. Cancel the deferred timer when
  the tooltip body is deactivated or destroyed.

- **Android views and game controls live on different threads.**
  Java views and the keyboard belong to the Java UI thread. SDL events pass input
  and configuration changes to the game thread, which owns game controls,
  rendering and SDL hint updates. Native desktop previews can check layout and
  input routing, but do not reproduce Android's keyboard, activity lifecycle,
  cutouts or graphics driver.

## Diagnostics and exceptions

Keep the original exception's type, message and stack, adding context about the
operation, resource or script involved. Use `AddGameExceptionContext` followed by
bare `raise` to propagate it. Leave cancellation and other control-flow exceptions
alone. Log once on recovery or final failure. Preserve the original error if
cleanup also fails.

Set `SR_LOG_LEVEL` to `debug`, `info` (default), `warning` or `error`.
Use `LogGameMessage` for Unicode records with a severity and subsystem.
Debug is for routine progress, info for meaningful game events and script `SFT`
output, warning for recoverable problems, and error for failed operations. Decode
native UTF-8 before logging. `GameSDLDiagnostics` captures SDL errors immediately,
including the operation that failed.

Workers and C callbacks need a report that survives the exception handler.
Capture `TGameExceptionReport` inside that handler, before cleanup. Clone it for
each additional owner; free it unless ownership passes to `EGameDiagnosticException`.
Clones retain the original failure and share its logging identity. Workers log
terminal failures where they occur. C callbacks return an error after capture;
raise only after returning to Pascal, never through C.

## Formatting

Pascal source uses [pasfmt](https://github.com/integrated-application-development/pasfmt)
with `pasfmt.toml` and a 140-column limit. `tools/format.py` also uses clang-format, Ruff,
cmake-format, and xmllint.

```sh
./tools/format.py
./tools/format.py --check
```
