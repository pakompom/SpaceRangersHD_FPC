# Building the Windows version on Linux

This guide covers the legacy 32-bit Direct3D 9 build. For native Linux builds,
see [Building the portable engine](../README.md#building-the-portable-engine).

## Build

Install CMake 3.24+, Ninja and the i686 MinGW-w64 toolchain. On Arch Linux,
install the following packages.

```sh
sudo pacman -S cmake ninja mingw-w64-gcc mingw-w64-headers mingw-w64-winpthreads mingw-w64-binutils mingw-w64-crt
```

Run these commands from `native/matrix` to build the standalone executable.

```sh
cmake -S . -B build/win32 -G Ninja -DCMAKE_TOOLCHAIN_FILE=cmake/linux-toolchain.cmake -DCMAKE_BUILD_TYPE=Release -DMATRIXGAME_BUILD_DLL=OFF -DMATRIXGAME_PKG_SPACE_RANGERS=/path/to/game
cmake --build build/win32 --target MatrixGame
```

For the DLL, configure a separate build directory and omit
`-DMATRIXGAME_BUILD_DLL=OFF` and `-DMATRIXGAME_PKG_SPACE_RANGERS=...`.

## Run with Wine

Use a Wine installation with 32-bit support. Check the
[configuration and game files](../README.md#running-the-windows-build)
beside the executable, then run it from its output directory.

```sh
cd build/win32/MatrixGame
wine MatrixGame.exe
```

If Wine reports a missing MinGW runtime DLL, copy the matching 32-bit DLL
beside the executable. On Arch Linux, look in `/usr/i686-w64-mingw32/bin/`
for `libgcc_s_dw2-1.dll`, `libstdc++-6.dll` and `libwinpthread-1.dll`.
Text may be missing in the standalone executable under Wine.

## Debugging

Configure with `-DCMAKE_BUILD_TYPE=Debug` and run the Windows version of GDB
under Wine. In CLion, select `/usr/i686-w64-mingw32/bin/gdb.exe` as the debugger
if installed there. Pretty-printing C++ types such as `std::wstring` requires
a Python-enabled GDB and the libstdc++ pretty-printers.
