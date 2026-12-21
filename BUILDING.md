# Building

## Requirements

All targets require Python 3.10+, FPC 3.2.2, GNU Make, CMake 3.20+ and Clang 14+.
Set `FPC_BOOTSTRAP` to select the compiler used to build the bundled FPC.
Windows, Android, iOS and Switch also require Ninja. Windows, browser and iOS
builds download SDL2 and codecs automatically.

Linux and macOS builds also need pkg-config and development libraries for SDL2 2.26+
(or SDL2-compat), libogg, libvorbis, libjpeg, libpng and zlib.

- Linux: binutils, `ld.lld`, OpenGL headers and libraries, and a C++20 compiler
  and standard library (e.g. Clang 18 with libstdc++ 13).
- macOS: Xcode command-line tools and Homebrew.

Linux and macOS builds use the host CPU: x86_64 or AArch64. x86_64 requires x86-64-v2
(SSE4.2 and POPCNT). All targets download and build the Xvid decoder into
`sr_gpu`. AVI playback needs no separate codec installation.

## Build and run

After cloning or updating the repository, run `git submodule update --init --recursive`
from its root to check out the pinned MatrixGame and Free Pascal revisions.

If you downloaded **SpaceRangersHD-Source.tar.gz** from a release, skip the Git
step. The archive contains both submodules and the original SDL2 and codec
downloads in `.local/downloads/`. Keep that directory when extracting. You
still need the toolchain and system libraries for your target.

On Windows, continue with the [PowerShell setup](#windows).
On Linux and macOS, build and run with the following commands.

```sh
./tools/build.py
./tools/run.py --game-dir=/path/to/game
```

The scripts target the host by default and look for game data in `game/`.
Use the same target, architecture and profile options for both commands.

- `--target` selects the platform. Desktop defaults are `linux`, `macos` and `win64`.
- `--release` selects `-O4` instead of the default `-O2`.
- `--lto` enables LLVM link-time optimization except on Switch and Windows ARM64.
- `--sdl-renderer` builds the 2D-only version used on Switch.
- `--rebuild` recompiles all game units and native code (build only).

## Build output

Profiles are `debug` and `release`, with optional `-lto` and `-sdl` suffixes.
The default graphics API depends on the target.

| Platform | Output | Graphics |
| --- | --- | --- |
| Linux | `.local/linux-<cpu>/<profile>/bin/` | OpenGL 4.1 |
| macOS | `.local/<profile>/Space Rangers HD.app` | Metal |
| Windows x86 | `.local/win32-i386/<profile>/bin/` | Direct3D 11 |
| Windows x64 and ARM64 | `.local/win64-<cpu>/<profile>/bin/` | Direct3D 11 |
| Browser | `.local/wasm/<profile>/bin/` | WebGL 2 |
| Android | `.local/android-<arch>/<profile>/Rangers.apk` | OpenGL ES 3.0 |
| iOS and simulator | `.local/<target>-<cpu>/<profile>/SpaceRangersHD.app` | Metal |
| Switch | `.local/switch-aarch64/<profile>/bin/Rangers.nro` | SDL 2D |

`<cpu>` is `x86_64` or `aarch64`. On Linux, keep `Rangers` and `libsr_gpu.so`
together. Install SDL and codecs through your package manager.

## Windows

On Windows x64, run setup in each PowerShell session. It configures that session
and caches tools in `.local/windows-tools/` without administrator access.
Keep the checkout path free of spaces.

```powershell
Set-ExecutionPolicy -Scope Process Bypass
. ./tools/setup-windows.ps1
python tools/build.py --release
python tools/run.py --release --game-dir='C:\Games\Space Rangers HD'
```

Windows builds default to x86_64. Use `--target=win32` for x86 or
`--target=win64 --windows-arch=arm64` for ARM64. Keep `Rangers.exe` and its
DLLs together.

For macOS/Linux cross builds, install [LLVM-MinGW](https://github.com/mstorsjo/llvm-mingw/releases)
and Ninja, set `LLVM_MINGW` to the SDK directory, and select `--target=win64` or
`--target=win32`. `run.py` uses CrossOver or Wine; `WINE` overrides the executable
and `--bottle` selects a CrossOver bottle.

## Browser

Requires Emscripten and a browser supporting WebAssembly threads and exception
handling.

```sh
./tools/build.py --target=wasm --release
./tools/run.py --target=wasm --release --game-dir=/path/to/game
```

Open `http://127.0.0.1:8788/` and select **Start game**. The server streams the
original game assets and supplies the isolation headers needed for shared memory.
Saves are stored in this browser. Use `--port` to select a different server port.

## Android

Requires JDK 17+, Android SDK platform 35, build-tools 35+ and NDK r28+.
Build on macOS or x86_64 Linux for ARM64 or ARMv7 devices running Android 8.0+.
Set `ANDROID_HOME`, `ANDROID_NDK_HOME` or `JAVA_HOME` to override tool locations.

```sh
./tools/build.py --target=android
```

ARM64 is the default. Pass `--android-arch=arm32` for ARMv7 with NEON or
`--android-arch=both` to bundle both architectures in one APK. Release APKs
keep function symbols so you can map crash offsets to function names.

Install the APK, copy your game folder to the device, and choose **Select game
folder** in the launcher. Keep `build/android-signing/` to sign updates with the
same key.

`ANDROID_VERSION_CODE` and `ANDROID_VERSION_NAME` override the defaults in
`tools/targets.py`; `ANDROID_BUILD_TOOLS_VERSION` selects a specific SDK build-tools version.

## iOS

Requires macOS and full Xcode. Select Xcode with `xcode-select` or
`DEVELOPER_DIR`. To run in the simulator, install an iOS runtime in Xcode's
Components settings.

```sh
./tools/build.py --target=ios-simulator
./tools/run.py --target=ios-simulator --simulator="iPhone 15" --game-dir=/path/to/game
```

The simulator uses the host CPU; pass `--simulator-arch=x86_64` or `arm64` to both
commands to override it. Select a device by name or UDID with `--simulator`;
otherwise the single booted device is used. `xcrun simctl list devices available`
lists installed devices. Use `--game-dir` for the initial asset import; omit it
on later runs to reuse them. Reinstalling preserves assets and saves.

```sh
./tools/build.py --target=ios
```

Device builds use ARM64 and require signing with an Apple identity and
provisioning profile before installation. Copy game files to
`Documents/Game` through Files or Finder file sharing. Saves and logs are in
`Library/Application Support/SpaceRangersHD` within the app sandbox.

## Nintendo Switch (homebrew)

Requires devkitPro's ARM64/libnx SDK on macOS or Linux.
`DEVKITPRO` defaults to `/opt/devkitpro`. Install the SDK packages and build:

```sh
sudo dkp-pacman -Syu --needed switch-dev switch-cmake switch-sdl2 switch-mesa switch-libogg switch-libvorbis switch-libjpeg-turbo switch-libpng switch-zlib
./tools/build.py --target=switch
```

Put the NRO in `switch/SpaceRangersHD/` on the SD card and game assets in
`switch/SpaceRangersHD/game/`. Saves and logs go in `switch/SpaceRangersHD/user/`.
Use application mode/title takeover for enough memory. Keep the matching
`Rangers.elf` and `Rangers.map` for crash diagnostics.

For a Ryujinx-compatible emulator, the launcher links assets into an already
configured profile's virtual SD card:

```sh
./tools/run.py --target=switch --emulator-root=/path/to/development-profile --game-dir=/path/to/game
```

`--emulator` or `SWITCH_EMULATOR` selects the executable; `SWITCH_EMULATOR_ROOT`
can supply the profile path. For touchscreen emulation, use Handheld mode with
Direct Mouse Access disabled.

## Compiler development

The build uses `vendor/fpc` and caches the compiler and runtime in
`.local/fpc/<cpu>-<system>/`. To sync a local compiler checkout before building,
set `FPC_SOURCE`.

```sh
FPC_SOURCE=../fpc_sr ./tools/build.py
```

The sync preserves Git metadata and stops on conflicting vendor edits.
`python3 tools/sync_fpc.py ../fpc_sr` syncs without building. Commit compiler
changes in `fpc_sr`, then update the vendor pin when integrating them.

`FPC_COMPILER=/path/to/ppcross386` selects a prebuilt LLVM compiler; the build
still compiles its target RTL. Compiler changes invalidate RTL and game caches.
On macOS and Linux, `FPC_SOURCE` retains the bootstrap compiler after the first
build to speed up cross-CPU compiler development.
