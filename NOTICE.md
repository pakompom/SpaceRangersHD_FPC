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
  follows the reference source and the distributed DLL's script interface.
- AutoSearch compatibility: ExpAutoSearch by uhanich, 100kg, and Klaxons.
  The native Pascal implementation follows the distributed AutoSearch.dll's
  behavior and script interface.
- Image processing and decoding: [OKGF](https://github.com/pakompom/okgf), under its
  [MIT license](vendor/okgf/LICENSE); bundled SoftFloat has its own
  [BSD 3-Clause license](vendor/okgf/vendor/softfloat/COPYING.txt).
- Planetary battles use [MatrixGame](https://github.com/pakompom/MatrixGame),
  under [GNU GPL v2 or later](vendor/MatrixGame/LICENSE).
- The shared renderer uses [sokol_gfx](https://github.com/floooh/sokol), under
  its [zlib license](vendor/MatrixGame/ThirdParty/sokol/LICENSE).
- Windowing, input, audio and fallback rendering use [SDL](https://libsdl.org/), under its zlib license.
- Ogg/Vorbis audio decoding: [Xiph.Org libraries](https://xiph.org/), under BSD-style licenses.
- AVI video decoding: [Xvid](https://www.xvid.com/), under the GNU GPL.
- Compiler and runtime: [Free Pascal](https://www.freepascal.org/), with
  [source and license details](vendor/fpc/PORT.md).
- Selected fixes adapted from
  [giantplaceholder/spacerangershd-fpc-fixes](https://github.com/giantplaceholder/spacerangershd-fpc-fixes),
  under its [MIT license](licenses/spacerangershd-fpc-fixes.txt).
- Selected fixes adapted from
  [rushellxyz/SpaceRangersHD_FPC](https://github.com/rushellxyz/SpaceRangersHD_FPC),
  under the same [MIT license](LICENSE).

The [MIT license](LICENSE) covers custom additions and modifications made for
this port. The recovered game and third-party components retain their original
notices and license terms.
