# Attribution

This unofficial port is based on the reconstructed Delphi source for
**Space Rangers HD: A War Apart**.
It is not affiliated with the game's developers or publisher.

- Game developers: SNK Games, Elemental Games, and Katauri Interactive.
- Publisher: Fulqrum Publishing.
- Original game notices: © 2013 Fulqrum Publishing Ltd.; © 2024 СНК-Games.
- Recovered source for the October 6, 2026 prerelease:
  [SpaceRangersHD_decomp at `cd488c5`](https://github.com/pakompom/SpaceRangersHD_decomp/tree/cd488c5be075beec9e97e54c2dd92a7ff8e5b1a7).
- Utility Functions Pack compatibility: KIaxons' [Utility-Functions-Pack](https://github.com/KIaxons/Utility-Functions-Pack),
  version 2.2.1, reference revision `b24d0fd`. The native Pascal implementation
  follows the reference source and the script interface of the
  [distributed 2.2.2 DLL](https://github.com/space-rangers-mods-museum/UtilityFunctionsPack__uni/releases/tag/v1.0.0).
  Additional bindings follow the [legacy UFP 1.5.016 source](https://github.com/denballakh/SR-Mods/blob/8ac10a71e9dfc99602f0b91ef37b3c9d074b69ff/src/UtilityFunctionsPack/main.cpp)
  and the [Universe Redux UFP extensions](https://github.com/MarshalskaRokossovsky/Universe-Redux/blob/b590d8949324e25c91470845d1cacca902ea2c19/Tweaks/UtilityFunctionsPack/Source/CustomFunctions/dllmain.cpp#L449-L646).
- AutoSearch compatibility: ExpAutoSearch by uhanich, 100kg, and Klaxons.
  The native Pascal implementation follows the distributed AutoSearch.dll's
  behavior and script interface.
- Image processing and decoding incorporate code from [OKGF](https://github.com/pakompom/okgf)
  under its [MIT license](native/okgf/LICENSE).
- Planetary battles use [MatrixGame](https://github.com/pakompom/MatrixGame),
  © 2012 Elemental Games, Katauri Interactive and CHK-Games, with changes
  from [murgesku](https://github.com/murgesku/MatrixGame),
  [vladislavrv](https://github.com/vladislavrv/MatrixGame) and the FPC port
  contributors, under [GNU GPL v2 or later](native/matrix/LICENSE).
- The shared renderer uses [sokol_gfx](https://github.com/floooh/sokol), under
  its [zlib license](native/matrix/ThirdParty/sokol/LICENSE).
- Windowing, input, audio and fallback rendering use [SDL](https://libsdl.org/), under its zlib license.
- Ogg/Vorbis audio decoding: [Xiph.Org libraries](https://xiph.org/), under BSD-style licenses.
- AVI video decoding uses [Xvid 1.3.7](https://downloads.xvid.com/downloads/xvidcore-1.3.7.tar.bz2)
  under GNU GPL v2 or later.
- Compiler and runtime: [Free Pascal](https://www.freepascal.org/), with
  [source and license details](vendor/fpc/PORT.md).
- Selected fixes adapted from
  [giantplaceholder/spacerangershd-fpc-fixes](https://github.com/giantplaceholder/spacerangershd-fpc-fixes),
  under its [MIT license](licenses/spacerangershd-fpc-fixes.txt).
- Selected fixes adapted from
  [rushellxyz/SpaceRangersHD_FPC](https://github.com/rushellxyz/SpaceRangersHD_FPC),
  under the same [MIT license](LICENSE).

## Native library and sources

The combined `sr_gpu` library (`sr_gpu.dll` or `libsr_gpu.so`) is distributed
under GNU GPL v2 or later. The [MIT license](LICENSE) covers original port
contributions. The recovered game and third-party components retain their
respective notices and terms.

For the matching source and build scripts, download **SpaceRangersHD-Source.tar.gz**
from the [same release](https://github.com/pakompom/SpaceRangersHD_FPC/releases)
as your binary. GitHub's automatic source archives omit the submodule contents.
