"""Package CI outputs without game assets or signing material."""

import io
import re
import shutil
import subprocess
import sys
import tarfile
import zipfile
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from build_support import (
    DEPENDENCY_SOURCES,
    dependency_archive,
    dependency_source,
    package_licenses,
    require_tool,
    sdl_source,
)
from targets import BuildConfig, host_cpu
from windows import discover_toolchain


def windows_runtime_files(binary: Path, readobj: Path) -> list[Path]:
    """Follow PE imports, excluding OS libraries and unused build outputs."""
    bundled = {
        name.lower(): binary.parent / name
        for name in (
            "sr_gpu.dll",
            "SDL2.dll",
            "vorbisfile.dll",
            "libvorbis.dll",
            "ogg.dll",
            "libzlib.dll",
            "libunwind.dll",
        )
    }
    system = {
        "advapi32.dll",
        "d3d11.dll",
        "d3dcompiler_47.dll",
        "dxgi.dll",
        "gdi32.dll",
        "imm32.dll",
        "kernel32.dll",
        "mpr.dll",
        "msvcrt.dll",
        "ntdll.dll",
        "ole32.dll",
        "oleaut32.dll",
        "setupapi.dll",
        "shell32.dll",
        "ucrtbase.dll",
        "user32.dll",
        "version.dll",
        "winmm.dll",
    }
    pending = [binary]
    files = {}
    while pending:
        path = pending.pop()
        if path.name.lower() in files:
            continue
        if not path.is_file():
            raise FileNotFoundError(f"Windows runtime dependency is missing: {path}")
        files[path.name.lower()] = path
        imports = subprocess.check_output([str(readobj), "--coff-imports", str(path)], text=True)
        for name in re.findall(r"^  Name: (\S+\.dll)$", imports, re.MULTILINE | re.IGNORECASE):
            name = name.lower()
            if name in system or name.startswith(("api-ms-win-", "ext-ms-win-")):
                continue
            if name not in bundled:
                raise RuntimeError(f"Unreviewed Windows dependency in {path.name}: {name}")
            pending.append(bundled[name])
    return sorted(files.values())


def git(*args: str) -> str:
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True).strip()


def package_sources(destination: Path) -> None:
    """Export the release commit and its pinned trees, never the runner's working files."""
    revision = git("rev-parse", "HEAD")
    name = "SpaceRangersHD-Source"
    with tarfile.open(destination / f"{name}.tar.gz", "w:gz", compresslevel=6) as archive:
        for path in ("", "native/matrix", "vendor/fpc"):
            tree = git("rev-parse", f"{revision}:{path}") if path else revision
            prefix = f"{name}/{path}/" if path else f"{name}/"
            command = ["git", "archive", "--format=tar", f"--prefix={prefix}", tree]
            with subprocess.Popen(command, cwd=ROOT / path, stdout=subprocess.PIPE) as export:
                with tarfile.open(fileobj=export.stdout, mode="r|") as files:
                    for item in files:
                        archive.addfile(item, files.extractfile(item) if item.isfile() else None)
                if export.wait():
                    raise RuntimeError(f"Failed to export {path or name} at {tree}")

        # Only the original source downloads belong here. The cache also holds SDK binaries.
        downloads = [ROOT / ".local/downloads/SDL2.zip"]
        downloads.extend(dependency_archive(key) for key in DEPENDENCY_SOURCES)
        for path in downloads:
            archive.add(path, arcname=f"{name}/.local/downloads/{path.name}")


def package(target: str) -> None:
    destination = ROOT / "build/release"
    if target == "source":
        destination.mkdir(parents=True, exist_ok=True)
        package_sources(destination)
        return
    if target == "android":
        destination.mkdir(parents=True, exist_ok=True)
        config = BuildConfig(target, release=True, root=ROOT, android_arch="both")
        shutil.copy2(config.artifact, destination / "SpaceRangersHD.apk")
        return
    platforms = {"linux": "Linux-x86_64", "win64": "Windows-x86_64"}
    if target not in platforms:
        raise ValueError(f"Unsupported release target: {target}")
    if target == "linux" and host_cpu() != "x86_64":
        raise ValueError("Linux releases require an x86_64 build host")
    platform = platforms[target]
    name = f"SpaceRangersHD-{platform}"
    destination.mkdir(parents=True, exist_ok=True)

    config = BuildConfig(target, release=True, root=ROOT)
    commit = git("rev-parse", "HEAD")
    info = config.work / "build.txt"
    info.write_text(
        f"Commit: {commit}\n"
        f"Subject: {git('show', '-s', '--format=%s', 'HEAD')}\n"
        f"Built: {datetime.now(timezone.utc).isoformat(timespec='seconds')}\n"
        f"Platform: {platform}\nProfile: release (-O4, no LTO)\n"
        f"FPC: {git('-C', 'vendor/fpc', 'rev-parse', 'HEAD')}\n"
        f"MatrixGame: {git('-C', 'native/matrix', 'rev-parse', 'HEAD')}\n"
    )

    if target == "win64":
        toolchain = discover_toolchain()
        binaries = windows_runtime_files(
            config.artifact, require_tool(str(toolchain / "bin/llvm-readobj"))
        )
    else:
        binaries = [
            config.artifact,
            config.binary_directory / "libsr_gpu.so",
        ]
    files = {binary.name: binary for binary in binaries}
    files.update({filename: ROOT / filename for filename in ("LICENSE", "NOTICE.md")})
    files["build.txt"] = info
    files.update({f"licenses/{key}": path for key, path in package_licenses(config).items()})
    files["licenses/pasjpeg.txt"] = ROOT / "vendor/fpc/packages/pasjpeg/readme.txt"
    if target == "win64":
        files["licenses/SDL2.txt"] = sdl_source(config.work / "native") / "LICENSE.txt"
        files["licenses/zlib.txt"] = dependency_source("zlib") / "LICENSE"
        files["licenses/LLVM.txt"] = toolchain / "LICENSE.TXT"
        files["licenses/MinGW-w64.txt"] = (
            toolchain / "x86_64-w64-mingw32/share/mingw32/COPYING.MinGW-w64-runtime.txt"
        )
        with zipfile.ZipFile(
            destination / f"{name}.zip", "w", compression=zipfile.ZIP_DEFLATED
        ) as archive:
            for filename, path in files.items():
                archive.write(path, f"{name}/{filename}")
        return

    readme = (
        "Space Rangers HD — Free Pascal port\n\n"
        "Requires your own Space Rangers HD game data (not included).\n"
        "Built on Ubuntu 24.04; requires glibc 2.39+ and an x86-64-v2 CPU.\n"
        "Install runtime libraries on Ubuntu 24.04:\n"
        "sudo apt-get install libsdl2-2.0-0 libogg0 libvorbisfile3 libjpeg-turbo8 libpng16-16t64 libgl1 libopengl0 libstdc++6\n\n"
        "Keep Rangers and libsr_gpu.so together, then run:\n"
        './Rangers --game-dir="/path/to/game"\n'
    )
    with tarfile.open(destination / f"{name}.tar.gz", "w:gz", dereference=True) as archive:
        for filename, path in files.items():
            archive.add(path, arcname=f"{name}/{filename}")
        content = readme.encode()
        member = tarfile.TarInfo(f"{name}/README.txt")
        member.size = len(content)
        member.mtime = info.stat().st_mtime
        archive.addfile(member, io.BytesIO(content))


if __name__ == "__main__":
    package(sys.argv[1])
