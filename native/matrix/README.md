# MatrixGame

MatrixGame is the 3D engine for planetary battles in **Space Rangers 2** and
**Space Rangers HD**.

The [game build](../../BUILDING.md) links the portable engine as `MatrixHosted`.
The [legacy Windows build](#legacy-windows-build) targets the original game.

![A planetary battle in Space Rangers](docs/image.png)

## Building the portable engine

To build the engine and run its tests separately, install a C++20 compiler,
CMake 3.24+, Ninja and development packages for zlib, libpng and libjpeg.
Run the commands in this guide from `native/matrix`.

```sh
cmake -S . -B build/hosted -G Ninja -DCMAKE_BUILD_TYPE=Release -DMATRIXGAME_BUILD_HOSTED=ON
cmake --build build/hosted
ctest --test-dir build/hosted --output-on-failure
```

To test real maps, add `-DMATRIXGAME_ASSET_ROOT=/path/to/game` to the first
command. The folder must contain `DATA/robots.pkg`. Tests use a dummy graphics
backend. Check rendering in the game itself.

See the [porting notes](docs/PORTING.md) for the session API, native test
presets and resource tools.

## Legacy Windows build

The original Direct3D 9 engine targets 32-bit Windows. By default it builds
`MatrixGame.dll` for the original game. CMake can fetch missing zlib and libpng
sources on Windows.

### Visual Studio 2022

Install the June 2010 DirectX SDK and set `DXSDK_DIR` to its root containing
`Include` and `Lib/x86`.

```sh
cmake -S . -B build/msvc -G "Visual Studio 17 2022" -A Win32
cmake --build build/msvc --config Release
```

### MinGW-w64

Add a 32-bit [MinGW-w64 toolchain](https://winlibs.com/) and Ninja to
`PATH`. MinGW-w64 includes the DirectX headers and libraries.

```sh
cmake -S . -B build/mingw -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build build/mingw
```

You can also [cross-compile on Linux](docs/CROSS_COMPILATION.md).

### Running the Windows build

To test the DLL, back up the original `MatrixGame.dll` in your game folder,
copy in the new DLL and start a planetary battle.

For a standalone executable, add `-DMATRIXGAME_BUILD_DLL=OFF` when configuring
CMake. Place these files beside `MatrixGame.exe`.

- `CFG/` contains the [robot configuration](MatrixGame/CFG/README.txt).
  CMake copies it into the build tree.
- `DATA/robots.pkg` comes from your game installation. Set
  `MATRIXGAME_PKG_SPACE_RANGERS` to the installation folder to copy it
  automatically.

With Visual Studio, copy `CFG/` and `DATA/` into the `Release/` or `Debug/`
folder containing the executable.

| CMake option | Default | Effect |
| --- | --- | --- |
| `MATRIXGAME_CHEATS` | `ON` | Enable developer cheats |
| `MATRIXGAME_PKG_BRING_FROM_GAME` | `ON` | Copy the package for the standalone executable |
| `MATRIXGAME_PKG_SYMLINK` | `OFF` | Link the package instead of copying it (may require administrator rights) |

## Sources and license

The engine is based on [murgesku/MatrixGame](https://github.com/murgesku/MatrixGame).
The [original source archive](https://snk-games.net/matrixgame.tar.gz) is also
[mirrored on GitHub](https://github.com/twoweeks/MatrixGame).

The engine sources in `MatrixGame/` and `MatrixLib/` are distributed under the
[GNU General Public License, version 2 or later](LICENSE).
[libpng](https://github.com/glennrp/libpng/), [zlib](https://github.com/madler/zlib),
libjpeg and [sokol_gfx](../../vendor/sokol/README.md) retain their own licenses.
Elemental Games, Katauri Interactive and CHK-Games claim no authorship or
exclusive rights over libpng or zlib and cannot change their distribution terms.
