# Space Rangers HD

A modern Free Pascal port of **Space Rangers HD: A War Apart**. Play the full
game on desktop, mobile or in a web browser.

## Getting started

[Download the latest build](https://github.com/pakompom/SpaceRangersHD_FPC/releases/latest)
for Windows x64, Linux x64 or Android ARM64. You’ll need your own game
files. Use the installation folder that contains `DATA` and `CFG`.

- **Windows** — Extract the ZIP, open PowerShell in the extracted folder and run
  `.\Rangers.exe --game-dir="C:\Games\Space Rangers HD"` with your game path.
- **Linux** — Extract the archive, install the libraries listed in `README.txt`
  and run `./Rangers --game-dir="/path/to/game"` from the extracted folder.
- **Android** — Install the APK, copy the game folder to your device and tap
  **Select game folder** in the launcher.

For other platforms, see [Build from source](BUILDING.md).

## Supported platforms

- Windows (x86, x64, ARM64)
- Linux and macOS (x64, ARM64)
- Android 8.0+ (ARM64, ARMv7)
- iOS 15+ (device and simulator builds)
- Web browsers (WebAssembly)
- Nintendo Switch homebrew (tested only in emulators)

Some desktop controls are small on Android. Planetary battles are unavailable
on Switch and when using the SDL fallback renderer.

## Reporting problems

Include `rangers-fpc.log` with your report. The error dialog shows its path.

- Windows — `%USERPROFILE%\Documents\SpaceRangersHD\`. If you moved Documents,
  enter `shell:Personal` in File Explorer and open `SpaceRangersHD`.
- macOS — `~/Library/Application Support/SpaceRangersHD/`
- Linux — `$XDG_DATA_HOME/SpaceRangersHD/` or `~/.local/share/SpaceRangersHD/`

Set `SR_LOG_LEVEL=debug` before launch for more detail.

## More information

- [Touch controls](CHANGES.md#mobile-layout-and-interaction) and [native mods](CHANGES.md#optional-native-mods)
- [Differences from the original game](CHANGES.md) and [development notes](DEVELOPING.md)
- [Personal branch with enhancements](https://github.com/pakompom/SpaceRangersHD_FPC/tree/personal)
- [Attribution](NOTICE.md) and [license](LICENSE)
