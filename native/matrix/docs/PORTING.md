# Porting notes

Use `MatrixHosted` to embed the engine. The host supplies the window,
graphics device, input, text and audio. The [legacy DLL](#legacy-dll-interface)
uses Direct3D 9.

## Hosted sessions

For SDL2, define the `SDL2::SDL2` target before adding `MatrixHosted` and call
[`matrix_run`](../MatrixGame/Hosted/SDL2/Runtime.hpp) on the game thread.
Pass through SDL input events with their original timestamps. MatrixGame
handles controls, cursors and frame pacing. A nonnegative outcome stands
even if shutdown reports a warning.

Static hosts with their own frame loop can use the [session API](../MatrixGame/Hosted/Session.hpp).
After `matrix_session_begin`, pass events and unscaled milliseconds to
`matrix_session_step`. While it returns `MatrixRunning`, call
`matrix_session_draw` and present the frame. Call `matrix_session_end` once
per successful begin, including after errors. Only one session may run at a time.

Use UTF-8 for paths, UTF-16 for game text and the same [Sokol header](../../../vendor/sokol/README.md)
on both sides. Keep callbacks and the [device record](../MatrixLib/Platform/include/MatrixPlatform/RenderTarget.h)
alive through shutdown. Advance `frame` on every submission and `generation`
on device replacement, including during loading. The optional `screen` view
borrows the host's last frame for the transition.

Leave `queue` null for synchronous rendering. A host that presents on a
separate thread can take one completed scene pass at a time. It must drain
that pass before synchronous device work and return the context before
surface changes or host drawing. On Android the SDL event thread also
needs the context back before SDL saves it on pause. See the queue contract
in the device record and the host implementation in
[`sr_graphics.cpp`](../../gpu/sr_graphics.cpp).

## Native tests

The [basic build](../README.md#building-the-portable-engine) runs without a
display. The `native-*` presets also build the SDL3 window harness. Install
SDL3 3.2+ or add `-DMATRIXGAME_BUILD_WINDOWING=OFF` when configuring.
Run the commands below from `native/matrix`.

```sh
cmake --preset native-debug
cmake --build --preset native-debug
ctest --preset native-debug
```

- Use `ctest --preset native-debug -LE gui` to skip tests that open windows.
- Add `-DMATRIXGAME_ASSET_ROOT=/path/to/game` at configure time to test
  installed packages and battle sessions.
- Use `native-release` for optimized builds or `native-sanitize` for ASan and
  UBSan with Clang or GCC.

On macOS, Apple Clang 21's ASan can report a false ODR violation when a test
reloads a dynamic library. To run the suite with Homebrew LLVM, use a separate
build directory.

```sh
cmake --preset native-sanitize -B build/native-sanitize-llvm -DCMAKE_OSX_SYSROOT=macosx -DCMAKE_C_COMPILER="$(brew --prefix llvm)/bin/clang" -DCMAKE_CXX_COMPILER="$(brew --prefix llvm)/bin/clang++"
cmake --build build/native-sanitize-llvm
ctest --test-dir build/native-sanitize-llvm --output-on-failure
```

## Files and logging

`Base::FileEnvironment` mounts packages and sets the data and output roots
for one run. It activates only after all packages open and restores the
previous roots on destruction. It leaves the working directory unchanged.
The standalone Windows executable looks beside itself for assets. The DLL
uses the host's current directory at the start of each run.

`CFile` checks loose files before packages, tries extensions in order and
accepts legacy backslashes and differences in ASCII case. Open streams keep
their packages alive after unmounting.

Relative output goes to the writable root. The engine opens
`Logs/MatrixGame.log` there at startup and closes it on exit. Logs use UTC.
An unwritable log does not prevent play.

| Platform | Default user data | Default cache |
| --- | --- | --- |
| macOS | `~/Library/Application Support/SpaceRangersHD` | `~/Library/Caches/SpaceRangersHD` |
| Linux | XDG data directory | XDG cache directory |
| Windows | `Documents/SpaceRangersHD` | `Cache` under user data |

## Inspecting game files

The following tools read installed files without extracting or modifying them.

```sh
build/native-debug/tools/MatrixInspectAssets /path/to/game/DATA/robots.pkg --verify
build/native-debug/tools/map_inspector/MatrixInspectMaps /path/to/game/DATA/robots.pkg
build/native-debug/tools/MatrixInspectConfig /path/to/game Rus
```

- **Packages.** `--verify` reads each entry. Substitute `--verify-storage`
  to round-trip STRG map and model containers, or `--verify-images` to decode
  embedded PNGs through the game's `CBitmap`.
- **Maps.** `MatrixInspectMaps` round-trips the zone, road, placement and
  region graph for every map in the package.
- **Configuration.** Replace `Rus` with the language directory under `CFG`.
  `MatrixInspectConfig` loads the [robot configuration](../MatrixGame/CFG/README.txt)
  twice and checks the startup blocks, interface and sound bindings.

### File formats

Package directories use 158-byte records and ZL02 compressed blocks. Decode
little-endian integers and UTF-16 explicitly. Keep the serialized layout
independent of pointer size, native `long` and `size_t`. STRG arrays need
aligned storage in memory even when their allocation tables are packed on disk.

PNG decoding preserves row pitches and transparency without implicit gamma
correction. Keep PNG errors inside libpng's error boundary. BMP and DDS
headers use fixed-width fields. Navigation data requires zero-filled array
growth and validation of counts and references before use.

## SDL3 window harness

`MatrixWindow` creates standalone windows, borrows host SDL windows, and wraps
native Cocoa, Win32 and X11 windows. On Wayland, pass an SDL window directly.

The host owns the event queue. Create and destroy wrappers on the main
thread and forward events there with `Window::translate`. A borrowed window
must outlive its wrapper. Detaching restores input modes and leaves the
window open. See SDL's [window wrapping API](https://wiki.libsdl.org/SDL3/SDL_CreateWindowWithProperties).

`MatrixFormEvents` converts pointer coordinates to drawable pixels and
accumulates fractional scroll steps before calling `CForm`. Bindings use
the original numeric IDs. Focus loss clears held keys and buttons. The host
handles close, resize, UTF-8 text and composition events.

On macOS, this command opens a Cocoa window without creating a renderer.

```sh
build/native-debug/tools/MatrixWindowHarness.app/Contents/MacOS/MatrixWindowHarness --game-root /path/to/game
```

Add `--smoke` to close the window automatically after startup.

## Sound

`MatrixAudio` manages the sound catalog, 16 channels, named layers, distance
attenuation, panning and ambient timers. The host resolves keys such as
`Sound.ButtonClick` and plays sounds through the original UTF-16 callbacks.

Each voice owns a host handle. Release it once, keep the current voice if a
replacement fails and reject stale IDs after replacement. Tests exercise
these callbacks. Check audible playback in the host game.

## Random number generation

The library owns both original random streams. The game stream uses the
[MSVC CRT recurrence](https://github.com/huangqinjin/ucrt/blob/master/stdlib/rand.cpp)
with a [32767 maximum](https://learn.microsoft.com/en-us/cpp/c-runtime-library/reference/rand?view=msvc-170).
The range helpers preserve the fractional arguments used by particle effects,
water and other callers. A map seeds its separate 31-bit Park–Miller sequence
from one game draw, then discards its first result as in the original map
constructor. Additional effects draws cannot advance the map sequence.
Neither stream consumes the host libc state. Other simulation inputs, including
frame timing, can still affect whole-game behavior.

## Legacy DLL interface

[MatrixGameDll.hpp](../MatrixGame/src/MatrixGameDll.hpp) declares `GetRobotInterface` and the original
four-function table. Windows x86 retains its 56-byte settings layout and calling
conventions. Native 64-bit builds widen only pointer-bearing fields (graphics
objects, host sound tokens, text-image owners, and window/instance handles).
Settings are 64 bytes on 64-bit hosts. Hosts and libraries must have equal bitness.

Use UTF-16 for DLL strings. `RobotChar` is `wchar_t` on Windows and
`char16_t` on macOS and Linux. Convert native `std::wstring` at the boundary.
Keep the platform's native `wchar_t` width and avoid `-fshort-wchar`.

Only explicit entry points are exported. Keep STL objects and exceptions
inside their owning module. `Run` rejects reentrant calls, cleans up on
failure and retains the original `+100` error convention. The Direct3D 9
capability probe uses a temporary object to protect the host's device.

`MatrixHostAbiFixture` tests loading, function lookup, UTF-16 and callbacks
with high pointer bits. `MatrixResourceFixture` checks package and configuration
startup, including retries after failure. To run the latter with installed
game files on macOS, use the release preset and run the following command.

```sh
build/native-release/tests/MatrixResourceHostTest build/native-release/tests/libMatrixResourceFixture.dylib /path/to/game
```
