"""Identify reusable compiler and native builds across Ubuntu runners."""

import os
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "tools"))
from android import discover_ndk, ndk_toolchain
from build_support import command_signature, output
from compiler import VENDOR, compiler_plan, recipe_revision
from targets import ROOT, BuildConfig, windows_triple
from windows import discover_toolchain


def cache_inputs(target: str) -> dict[str, str]:
    # FPC and CMake embed absolute paths. Runner image revisions, unrelated
    # packages and the number of parallel workers can vary between jobs.
    common: list[str | Path] = [
        target,
        os.environ["RUNNER_OS"],
        os.environ["RUNNER_ARCH"],
        os.environ["GITHUB_WORKSPACE"],
    ]
    shared_recipes = (ROOT / "tools/build_support.py", ROOT / "tools/targets.py")
    config = BuildConfig(target)
    toolchain = None
    native_tools: list[str | Path] = ["ninja"]
    native_inputs: tuple[Path, ...] = ()
    if target == "android":
        ndk = discover_ndk()
        toolchain = ndk_toolchain(ndk) / "bin"
        common.extend([ndk, (ndk / "source.properties").read_text()])
        native_tools.extend([toolchain / "clang", toolchain / "clang++"])
        native_inputs = (ROOT / "tools/android.py", ndk / "build/cmake/android.toolchain.cmake")
    elif target == "win64":
        toolchain = discover_toolchain() / "bin"
        common.extend([toolchain, os.environ["LLVM_MINGW_SHA256"]])
        triple = windows_triple(config.cpu)
        native_tools.append("nasm")
        native_tools.extend(
            toolchain / f"{triple}-{tool}" for tool in ("clang", "clang++", "windres")
        )
        native_inputs = (ROOT / "tools/windows.py",)

    # An exact Actions hit cannot be replaced if a build stamp rejects it.
    # Use the same tool paths and contents as the stamps, including Clang backends.
    plan = compiler_plan(config, toolchain)
    backend = output(plan.bootstrap, "-PB")
    compiler_tools: list[str | Path] = [plan.make, plan.bootstrap, backend, "clang", "as", "ld"]
    if toolchain:
        compiler_tools.append(toolchain / "clang")
    keys = {
        "compiler": recipe_revision(
            output("git", "-C", str(VENDOR), "rev-parse", "HEAD"),
            common,
            tuple(compiler_tools),
            inputs=(*shared_recipes, ROOT / "tools/compiler.py"),
        ),
    }
    if toolchain:
        # Allow source edits to reuse native builds, but keep build recipes in
        # the restore prefix. A changed codec pin moves its CMake source tree.
        keys["native"] = recipe_revision(
            command_signature(["cmake"]),
            common,
            (plan.make, toolchain / "ld.lld", *native_tools),
            inputs=(
                *shared_recipes,
                *native_inputs,
                *ROOT.glob("native/**/CMakeLists.txt"),
                *ROOT.glob("native/**/*.cmake"),
                *ROOT.glob("native/*.patch"),
            ),
        )
    return keys


if __name__ == "__main__":
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as stream:
        for name, value in cache_inputs(sys.argv[1]).items():
            print(f"{name}={value}", file=stream)
