"""Build invalidation checks using temporary sources and a simulated compiler.

Run with: python3 -m unittest discover -s tests
No installed compiler, game assets, or build cache is used.
"""

import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import ExitStack
from pathlib import Path
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
import build_support as native
import compiler
import pascal
import windows
from targets import BuildConfig

import build

EXE_SUFFIX = ".exe" if os.name == "nt" else ""


def make_tool(path, contents="simulated tool"):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(contents)
    path.chmod(0o755)
    return path


class BuildFixture(unittest.TestCase):
    temporary_prefix = "srhd build "

    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix=self.temporary_prefix)
        self.addCleanup(temporary.cleanup)
        self.contexts = ExitStack()
        self.addCleanup(self.contexts.close)
        self.root = Path(temporary.name)
        self.work = self.root / "work"
        self.work.mkdir()
        self.sources = self.root / "sources"
        self.sources.mkdir()
        self.source = self.sources / "main.pas"
        self.source.write_text("program main; begin end.")
        self.unit = self.work / "main.ppu"
        self.artifact = self.work / "Rangers"
        self.compiler = make_tool(self.root / ("fpc" + EXE_SUFFIX))
        self.clang = make_tool(self.root / ("clang" + EXE_SUFFIX))
        self.contexts.enter_context(patch.dict(os.environ, {"PATH": str(self.root)}))

    @staticmethod
    def edit(path, *, offset_ns=0):
        """Change content while controlling the timestamp seen by FPC."""
        before = path.stat()
        contents = path.read_text()
        path.write_text(("b" if contents[0] == "a" else "a") + contents[1:])
        os.utime(path, ns=(before.st_atime_ns, before.st_mtime_ns + offset_ns))


class PascalBuildTests(BuildFixture):
    def setUp(self):
        super().setUp()
        self.command = [self.compiler, f"-Fu{self.sources}", f"-FU{self.work}", self.source]
        self.dependencies = ()
        self.calls = []
        self.units_present = []

        def compile_step(work, name, command):
            self.calls.append(command)
            self.units_present.append(self.unit.exists())
            self.unit.write_text("compiled unit")
            self.artifact.write_text("compiled program")

        self.runner = self.contexts.enter_context(
            patch.object(pascal, "run_step", side_effect=compile_step)
        )

    def build(self, rebuild=False):
        return pascal.compile_pascal(
            self.work, self.command, rebuild, self.artifact, self.dependencies
        )

    def assert_full_rebuild(self):
        self.assertTrue(self.build())
        self.assertIn("-B", self.calls[-1])
        self.assertFalse(self.build(), "the rebuilt outputs must be cached")

    def test_first_build_then_unchanged(self):
        self.assert_full_rebuild()
        self.assertEqual(len(self.calls), 1)

    def test_ordinary_edit_uses_fpc_incremental_compilation(self):
        self.build()
        self.edit(self.source, offset_ns=2_000_000_000)
        self.assertTrue(self.build())
        self.assertNotIn("-B", self.calls[-1])
        self.assertFalse(self.build())

    def test_preserved_mtime_edit_forces_rebuild(self):
        self.build()
        self.edit(self.source)
        self.assert_full_rebuild()

    def test_two_edits_in_same_second_force_rebuild(self):
        second = self.source.stat().st_mtime_ns // 1_000_000_000 * 1_000_000_000
        os.utime(self.source, ns=(second, second + 100))
        self.build()
        self.edit(self.source, offset_ns=100)
        self.assert_full_rebuild()

    def test_added_and_removed_input_force_rebuild(self):
        self.build()
        include = self.sources / "options.inc"
        include.write_text("{$define EXAMPLE}")
        self.assert_full_rebuild()
        include.unlink()
        self.assert_full_rebuild()
        self.assertFalse(self.units_present[-1])

    def test_deleted_source_clears_only_own_unit_outputs(self):
        external = self.root / "library"
        external.mkdir()
        library = external / "installed.ppu"
        library.write_text("prebuilt")
        self.command.insert(1, f"-Fu{external}")
        unit = self.sources / "gone.pas"
        unit.write_text("unit gone; interface implementation end.")
        self.build()
        unit.rename(self.sources / "renamed.pas")
        self.assert_full_rebuild()
        self.assertFalse(self.units_present[-1])
        self.assertEqual(library.read_text(), "prebuilt")

    def test_bitcode_in_unit_and_search_directories_is_tracked(self):
        self.command.insert(1, "-Clflto")
        emitted = self.work / "main.bc"
        external = self.sources / "library.bc"
        external.write_text("library")
        compile_step = self.runner.side_effect

        def emit_bitcode(*args):
            compile_step(*args)
            emitted.write_text("generated")

        self.runner.side_effect = emit_bitcode
        self.assert_full_rebuild()
        for path in (emitted, external):
            with self.subTest(path=path):
                self.edit(path, offset_ns=2_000_000_000)
                self.assert_full_rebuild()
                path.unlink()
                self.assert_full_rebuild()

    def test_edit_during_compilation_cannot_certify_an_old_program(self):
        header = self.sources / "options.inc"
        library = self.root / "lib.a"
        self.dependencies = (library,)
        for path in (header, library):
            path.write_text("before")
        self.build()
        compile_step = self.runner.side_effect
        for path in (self.source, header, library):
            with self.subTest(path=path):
                self.edit(self.source, offset_ns=2_000_000_000)

                def save_during_build(*args, path=path):
                    compile_step(*args)
                    self.edit(path, offset_ns=2_000_000_000)

                with (
                    patch.object(pascal, "run_step", side_effect=save_during_build),
                    self.assertRaisesRegex(RuntimeError, "changed during compilation"),
                ):
                    self.build()
                self.assert_full_rebuild()

    def test_missing_and_replaced_unit_force_rebuild(self):
        self.build()
        self.unit.unlink()
        self.assert_full_rebuild()
        self.edit(self.unit)
        self.assert_full_rebuild()

    def test_missing_binary_is_recreated(self):
        self.build()
        self.artifact.unlink()
        self.assertTrue(self.build())
        self.assertTrue(self.artifact.is_file())

    def test_changed_link_dependency_does_not_recompile_all_units(self):
        library = self.root / "libsr_gpu.a"
        library.write_text("native library")
        self.dependencies = (library,)
        self.build()
        self.edit(library)
        self.assertTrue(self.build())
        self.assertNotIn("-B", self.calls[-1])

    def test_flag_change_forces_rebuild(self):
        self.build()
        self.command.insert(1, "-O4")
        self.assert_full_rebuild()

    def test_worker_count_does_not_invalidate_units(self):
        self.command.insert(1, "-j6")
        self.build()
        self.command[1] = "-j3"
        self.assertFalse(self.build())

    def test_relevant_environment_change_forces_rebuild(self):
        self.build()
        with patch.dict(os.environ, {"SDKROOT": "/different/sdk"}):
            self.assert_full_rebuild()

    def test_compiler_replaced_with_older_mtime_forces_rebuild(self):
        self.build()
        self.edit(self.compiler, offset_ns=-10_000_000_000)
        self.assert_full_rebuild()

    def test_clang_replacement_including_wrapped_backend_forces_rebuild(self):
        backend = make_tool(self.root / ("clang-23" + EXE_SUFFIX))
        library = make_tool(self.root / "libclang-cpp.dll")
        self.build()
        for executable in (self.clang, backend, library):
            with self.subTest(executable=executable.name):
                self.edit(executable)
                self.assert_full_rebuild()

    def test_explicit_rebuild_forces_rebuild(self):
        self.build()
        self.assertTrue(self.build(rebuild=True))
        self.assertIn("-B", self.calls[-1])
        self.assertFalse(self.units_present[-1])

    def test_released_package_discards_units_after_input_change(self):
        self.command.insert(1, "-Ur")
        self.build()
        self.edit(self.source, offset_ns=2_000_000_000)
        self.assert_full_rebuild()
        self.assertFalse(self.units_present[-1])

    def test_failed_build_invalidates_previous_success(self):
        self.build()
        self.command.insert(1, "-O4")
        with (
            patch.object(pascal, "run_step", side_effect=RuntimeError("compile failed")),
            self.assertRaisesRegex(RuntimeError, "compile failed"),
        ):
            self.build()
        self.command.remove("-O4")
        self.assert_full_rebuild()

    def test_retry_only_reuses_intact_units_after_an_ordinary_error(self):
        self.build()
        for code, partial in ((1, False), (1, True), (217, False)):
            with self.subTest(code=code, partial=partial):
                self.edit(self.source, offset_ns=2_000_000_000)

                def fail(work, name, command, *, partial=partial, code=code):
                    if partial:
                        self.edit(self.unit)
                    raise RuntimeError("failed") from subprocess.CalledProcessError(code, command)

                with (
                    patch.object(pascal, "run_step", side_effect=fail),
                    self.assertRaisesRegex(RuntimeError, "failed"),
                ):
                    self.build()
                self.edit(self.source, offset_ns=2_000_000_000)
                self.assertTrue(self.build())
                self.assertEqual("-B" in self.calls[-1], partial or code != 1)
                self.assertFalse(self.build())

    def test_retry_never_skips_even_if_inputs_match(self):
        self.build()
        self.artifact.unlink()

        def failed_link(work, name, command):
            self.artifact.write_text("partial")
            raise RuntimeError("failed") from subprocess.CalledProcessError(1, command)

        with (
            patch.object(pascal, "run_step", side_effect=failed_link),
            self.assertRaisesRegex(RuntimeError, "failed"),
        ):
            self.build()
        self.assertTrue(self.build())
        self.assertEqual(self.artifact.read_text(), "compiled program")


class NativeBuildTests(BuildFixture):
    def test_save_during_compile_invalidates_source_and_known_headers(self):
        header = self.sources / "header.h"
        header.write_text("header")
        obj = self.work / "native.o"
        command = [self.clang, "-c", self.source, "-o", obj]

        def compile_step(work, name, args):
            obj.write_text("object")
            depfile = args[args.index("-MF") + 1]
            depfile.write_text(f'native.o: "{header.as_posix()}"\n')
            if change:
                self.edit(change)

        with patch.object(native, "run_step", side_effect=compile_step) as runner:
            for path in (self.source, header):
                change = path
                with self.assertRaisesRegex(RuntimeError, "changed during compilation"):
                    native.compile_native(self.work, command, True)
                change = None
                native.compile_native(self.work, command, False)
                native.compile_native(self.work, command, False)
            self.assertEqual(runner.call_count, 4)

    def test_depfile_tracks_header_changes(self):
        header = self.sources / "header with spaces.h"
        header.write_text("a declaration")
        obj = self.work / "native.o"
        command = [self.clang, "-c", self.source, "-o", obj]

        def compile_step(work, name, command):
            obj.write_text("object")
            depfile = Path(command[command.index("-MF") + 1])
            escaped = header.as_posix().replace(" ", "\\ ")
            depfile.write_text(f"native.o: {escaped}\n")

        with patch.object(native, "run_step", side_effect=compile_step) as runner:
            native.compile_native(self.work, command, False)
            native.compile_native(self.work, command, False)
            self.assertEqual(runner.call_count, 1)
            self.edit(header)
            native.compile_native(self.work, command, False)
            self.assertEqual(runner.call_count, 2)
            (self.work / "native.d").write_text("malformed dependency file")
            native.compile_native(self.work, command, False)
            self.assertEqual(runner.call_count, 3)

    def test_link_requires_all_outputs_and_tracks_inputs(self):
        wasm = self.work / "game.wasm"
        loader = self.work / "game.js"
        command = [self.clang, self.source, "-o", loader]

        def link_step(*args):
            wasm.write_text("wasm")
            loader.write_text("javascript")

        def link():
            native.link_native(self.work, command, [self.source], [loader, wasm], False)

        with patch.object(native, "run_step", side_effect=link_step) as runner:
            link()
            link()
            self.assertEqual(runner.call_count, 1)
            self.edit(self.source)
            link()
            self.assertEqual(runner.call_count, 2)
            wasm.unlink()
            link()
            self.assertEqual(runner.call_count, 3)

    def test_bootstrap_revision_tracks_tool_replacement(self):
        command = [self.compiler, "compiler_cycle"]
        before = compiler.recipe_revision("source revision", command, (self.compiler,))
        self.edit(self.compiler, offset_ns=-10_000_000_000)
        after = compiler.recipe_revision("source revision", command, (self.compiler,))
        self.assertNotEqual(before, after)

    def test_bootstrap_revision_survives_restored_tool_metadata(self):
        command = [self.compiler, "compiler_cycle"]
        before = compiler.recipe_revision("source revision", command, (self.compiler,))
        original = self.compiler.read_bytes()
        self.compiler.write_bytes(original)
        stat = self.compiler.stat()
        os.utime(self.compiler, ns=(stat.st_atime_ns, stat.st_mtime_ns + 10_000_000_000))
        self.assertEqual(
            compiler.recipe_revision("source revision", command, (self.compiler,)), before
        )
        self.edit(self.compiler)
        self.assertNotEqual(
            compiler.recipe_revision("source revision", command, (self.compiler,)), before
        )


class WasmLinkTests(BuildFixture):
    def setUp(self):
        super().setUp()
        self.config = BuildConfig("wasm", release=True, lto=True, root=self.root)
        self.config.create_directories()
        self.script = self.config.binary_directory / "ppas.sh"
        self.linker = self.root / "wasm-ld"
        self.contexts.enter_context(patch.object(build, "ROOT", self.root))
        self.contexts.enter_context(patch.object(build, "sdl_source", return_value=self.root))
        self.help = self.contexts.enter_context(patch.object(build, "output", return_value=""))

        def link_step(work, name, command):
            for suffix in (".js", ".wasm"):
                (self.config.binary_directory / ("srhd-fpc" + suffix)).touch()

        self.runner = self.contexts.enter_context(patch.object(native, "run_step", wraps=link_step))

    def link(self):
        tools = (self.compiler, self.clang, self.linker)
        build.link_wasm(self.config, self.root, tools, self.clang, False)
        return self.runner.call_args.args[2]

    def test_mixed_inputs_keep_order_and_track_relative_bitcode(self):
        obj = self.sources / "first.o"
        bc = self.config.work / "relative, path.bc"
        bc.write_text("bitcode")
        self.script.write_text(f'wasm-ld "{obj.as_posix()}" "{bc.name}" last.o -o game.wasm\n')
        command = self.link()
        start = command.index(obj)
        self.assertEqual(
            command[start : start + 4], [obj, "-Xlinker", bc, self.config.work / "last.o"]
        )
        self.help.assert_called_once_with(str(self.linker), "-mllvm", "--help-hidden")
        self.assertNotIn("-Wl,-mllvm,-wasm-enable-eh", command)
        self.link()
        self.assertEqual(self.runner.call_count, 1)
        self.edit(bc)
        self.link()
        self.assertEqual(self.runner.call_count, 2)

    def test_old_exception_option_only_for_bitcode_on_supporting_linker(self):
        self.help.return_value = "  --wasm-enable-eh    - WebAssembly exception handling"
        self.script.write_text("wasm-ld unit.o\n")
        self.assertNotIn("-Xlinker", self.link())
        self.help.assert_not_called()
        self.script.write_text("wasm-ld unit.bc\n")
        self.assertIn("-Wl,-mllvm,-wasm-enable-eh", self.link())


class CMakeBuildTests(BuildFixture):
    """Exercise cache decisions and filesystem effects; CMake itself is simulated."""

    def setUp(self):
        super().setUp()
        self.directory = self.work / "native"
        self.directory.mkdir()
        self.cache = self.directory / "CMakeCache.txt"
        self.generated = self.directory / "CMakeFiles"
        self.download = self.directory / "_deps/source.txt"
        self.download.parent.mkdir()
        self.download.write_text("downloaded source")
        self.recipe = self.root / "native/CMakeLists.txt"
        self.recipe.parent.mkdir()
        self.recipe.write_text("add_library(example example.c)")
        self.cache_present = []
        self.contexts.enter_context(patch.object(native, "ROOT", self.root))
        self.runner = self.contexts.enter_context(
            patch.object(native, "run_step", side_effect=self.configure_step)
        )

    def configure_step(self, work, name, command):
        self.cache_present.append((self.cache.exists(), self.generated.exists()))
        # Emulate only the cache entries the caller requested, not CMake's reset logic.
        entries = [str(arg)[2:].split("=", 1) for arg in command if str(arg).startswith("-D")]
        self.cache.write_text("".join(
            f"{key.split(':')[0]}:FILEPATH={value}\n" for key, value in entries
        ))
        self.generated.mkdir(exist_ok=True)

    def configure(self, *options):
        return native.configure_native(
            self.work, self.directory,
            [self.clang, "configure", *(options or (f"-DCMAKE_C_COMPILER={self.clang}",))],
        )

    def test_compiler_content_change_requires_clean_build(self):
        backend = make_tool(self.root / ("clang-23" + EXE_SUFFIX))
        library = make_tool(self.root / "libLLVM-23.dll")
        self.assertFalse(self.configure())
        self.assertFalse(self.configure())
        self.assertEqual(self.runner.call_count, 1)
        for executable in (self.clang, backend, library):
            with self.subTest(executable=executable.name):
                before = self.runner.call_count
                self.edit(executable, offset_ns=-10_000_000_000)
                self.assertTrue(self.configure())
                self.assertEqual(self.runner.call_count, before + 1)

    @unittest.skipIf(os.name == "nt", "Creating symbolic links needs Windows privileges")
    def test_compiler_symlink_retarget_requires_clean_build(self):
        driver = self.root / "cc"
        driver.symlink_to(self.clang)
        option = f"-DCMAKE_C_COMPILER={driver}"
        self.configure(option)
        replacement = make_tool(self.root / "replacement", "new compiler")
        driver.unlink()
        driver.symlink_to(replacement)
        self.assertTrue(self.configure(option))

    def test_toolchain_path_change_clears_metadata_but_preserves_downloads(self):
        replacement = make_tool(self.root / "replacement")
        for variable in (
            "CMAKE_C_COMPILER", "CMAKE_CXX_COMPILER", "CMAKE_RC_COMPILER", "CMAKE_TOOLCHAIN_FILE"
        ):
            with self.subTest(variable=variable):
                self.configure(f"-D{variable}={self.compiler}")
                # Typed and untyped -D options must select the same cache variable.
                self.assertTrue(self.configure(f"-D{variable}:FILEPATH={replacement}"))
                self.assertEqual(self.cache_present[-1], (False, False))
                self.assertEqual(self.download.read_text(), "downloaded source")
                before = self.runner.call_count
                self.assertFalse(self.configure(f"-D{variable}:FILEPATH={replacement}"))
                self.assertEqual(self.runner.call_count, before)

    def test_toolchain_file_edit_with_preserved_mtime_requires_clean_build(self):
        toolchain = self.root / "toolchain.cmake"
        toolchain.write_text("set(CMAKE_SYSTEM_NAME Windows)")
        option = f"-DCMAKE_TOOLCHAIN_FILE={toolchain}"
        self.configure(option)
        self.edit(toolchain)
        self.assertTrue(self.configure(option))
        self.assertEqual(self.cache_present[-1], (False, False))
        self.assertEqual(self.runner.call_count, 2)

    def test_windows_path_spelling_does_not_discard_cache(self):
        # These Windows paths are already absolute; do not prepend a POSIX cwd.
        with patch.object(native, "tool_identity_files", side_effect=lambda path: (path,)):
            self.configure("-DCMAKE_C_COMPILER=C:/SDK/bin/clang.exe")
            self.assertFalse(self.configure(r"-DCMAKE_C_COMPILER=c:\sdk\bin\clang.exe"))
        self.assertEqual(self.cache_present[-1], (True, True))

    def test_content_cache_survives_restore_and_tracks_recipe_edits(self):
        self.configure()
        for path in (self.clang, self.recipe):
            path.write_bytes(path.read_bytes())
            stat = path.stat()
            os.utime(path, ns=(stat.st_atime_ns, stat.st_mtime_ns + 10_000_000_000))
        self.assertFalse(self.configure())
        self.assertEqual(self.runner.call_count, 1)
        self.edit(self.recipe)
        self.assertFalse(self.configure(), "recipe edits reconfigure without discarding objects")
        self.assertEqual(self.runner.call_count, 2)

    def test_interrupted_configure_retries_from_clean_metadata(self):
        self.configure()
        self.edit(self.recipe)

        def interrupted(*args):
            self.cache.write_text("partial cache")
            raise RuntimeError("configure failed")

        with (
            patch.object(native, "run_step", side_effect=interrupted),
            self.assertRaisesRegex(RuntimeError, "configure failed"),
        ):
            self.configure()
        self.assertTrue(self.configure())
        self.assertEqual(self.cache_present[-1], (False, False))
        self.assertEqual(self.download.read_text(), "downloaded source")
        before = self.runner.call_count
        self.assertFalse(self.configure())
        self.assertEqual(self.runner.call_count, before)


class StampTests(BuildFixture):
    def test_failed_post_build_signature_does_not_cache_success(self):
        stamp = native.BuildStamp(self.work / "build.stamp")
        with stamp.recording("previous"):
            self.artifact.write_text("previous output")

        def signature():
            raise ValueError("invalid depfile")

        with self.assertRaisesRegex(ValueError, "invalid depfile"), stamp.recording(signature):
            self.artifact.write_text("new output")
        self.assertFalse(native.BuildStamp(stamp.path).matches("previous", self.artifact))


class ConfigurationTests(unittest.TestCase):
    def test_windows_target_cpu_is_independent_of_host(self):
        with patch("targets.host_cpu", return_value="aarch64"):
            for target, cpu in (("win32", "i386"), ("win64", "x86_64")):
                config = BuildConfig(target, True, True, Path("/project"))
                self.assertEqual(config.cpu, cpu)
                self.assertEqual(config.work, Path(f"/project/.local/{target}-{cpu}/release-lto"))
                self.assertEqual(config.artifact.name, "Rangers.exe")

    def test_windows_arm64_uses_separate_native_profile(self):
        config = BuildConfig("win64", windows_arch="arm64", root=Path("/project"))
        self.assertEqual(config.cpu, "aarch64")
        self.assertEqual(config.work, Path("/project/.local/win64-aarch64/debug"))
        with self.assertRaisesRegex(ValueError, "omit --lto"):
            BuildConfig("win64", windows_arch="arm64", lto=True)
        for target in ("win32", "linux"):
            with self.assertRaisesRegex(ValueError, "--windows-arch"):
                BuildConfig(target, windows_arch="arm64")

    def test_existing_output_layout_for_all_profiles(self):
        root = Path("/project")
        directories = {
            "macos": root / ".local",
            "linux": root / ".local/linux-aarch64",
            "wasm": root / ".local/wasm",
        }
        with patch("targets.host_cpu", return_value="aarch64"):
            for target, directory in directories.items():
                for release in (False, True):
                    for lto in (False, True):
                        with self.subTest(target=target, release=release, lto=lto):
                            config = BuildConfig(target, release, lto, root)
                            profile = ("release" if release else "debug") + ("-lto" if lto else "")
                            self.assertEqual(config.work, directory / profile)
                            if target == "macos":
                                self.assertEqual(
                                    config.artifact, config.work / "Space Rangers HD.app"
                                )
                                self.assertEqual(
                                    config.binary_directory, config.artifact / "Contents/MacOS"
                                )
                            else:
                                self.assertEqual(config.binary_directory, config.work / "bin")
                                name = "index.html" if target == "wasm" else "Rangers"
                                self.assertEqual(config.artifact, config.binary_directory / name)

    def test_unknown_target_is_rejected(self):
        with self.assertRaisesRegex(ValueError, "Unsupported target"):
            BuildConfig("unknown")


class CompilerSourceTests(BuildFixture):
    def test_separate_host_target_and_shared_runtime_inputs(self):
        vendor = self.root / "vendor"
        self.contexts.enter_context(patch.object(compiler, "VENDOR", vendor))
        startup = vendor / "rtl/android/prt0.as"
        windows = vendor / "rtl/win64/system.pp"
        shared = vendor / "rtl/inc/system.inc"
        for path in (startup, windows, shared):
            path.parent.mkdir(parents=True)
            path.write_text("source")

        def revisions():
            return {
                system: compiler.source_revision(system)
                for system in ("darwin", "android", "win64")
            }

        before = revisions()
        for path, targets in (
            (startup, {"android"}),
            (windows, {"win64"}),
            (shared, {"darwin", "android", "win64"}),
        ):
            self.edit(path)
            after = revisions()
            self.assertEqual({s for s in before if before[s] != after[s]}, targets)
            before = after


class WindowsToolchainFixture(BuildFixture):
    temporary_prefix = "srhd-build-"
    triples = (
        ("i386", "i686-w64-mingw32"),
        ("x86_64", "x86_64-w64-mingw32"),
        ("aarch64", "aarch64-w64-mingw32"),
    )

    def setUp(self):
        super().setUp()
        self.sdk = self.root / "llvm-mingw"
        self.bin = self.sdk / "bin"
        for _, triple in self.triples:
            for name in ("clang", "clang++", "windres"):
                make_tool(self.bin / (f"{triple}-{name}" + EXE_SUFFIX))
        self.sdk_clang = make_tool(self.bin / ("clang" + EXE_SUFFIX))
        self.sdk_backend = make_tool(self.bin / ("clang-23" + EXE_SUFFIX))
        self.sdk_library = make_tool(self.bin / "libclang-cpp.dll")


class WindowsBuildTests(WindowsToolchainFixture):
    def test_arm64_can_link_hybrid_sdk_dll_but_requires_native_executable(self):
        headers = "Machine: IMAGE_FILE_MACHINE_ARM64X (0xA64E)"
        with patch("windows.subprocess.check_output", return_value=headers):
            windows.verify_binary(Path("libunwind.dll"), "aarch64", Path("llvm-readobj"))
            for name, cpu in (("Rangers.exe", "aarch64"), ("libunwind.dll", "i386")):
                with self.assertRaisesRegex(RuntimeError, "wrong CPU"):
                    windows.verify_binary(Path(name), cpu, Path("llvm-readobj"))

    def test_win32_native_faults_have_unwind_tables(self):
        with patch.dict(os.environ, {"CFLAGS": "-g"}):
            options = windows.cmake_options(BuildConfig("win32"), self.sdk, self.work)
            self.assertIn("-DCMAKE_C_FLAGS=-g -fasynchronous-unwind-tables", options)
            options = windows.cmake_options(BuildConfig("win64"), self.sdk, self.work)
            self.assertFalse(any(arg.startswith("-DCMAKE_C_FLAGS=") for arg in options))

    @unittest.skipIf(os.name == "nt", "Creating symbolic links needs Windows privileges")
    def test_prefixed_driver_symlink_keeps_its_target_selection(self):
        for cpu, triple in self.triples:
            target = "win32" if cpu == "i386" else "win64"
            with self.subTest(target=target):
                driver = self.bin / f"{triple}-clang"
                driver.unlink()
                driver.symlink_to(self.sdk_clang)
                config = BuildConfig(target, windows_arch="arm64" if cpu == "aarch64" else None)
                options = windows.cmake_options(config, self.sdk, self.work)
                self.assertIn(f"-DCMAKE_C_COMPILER={driver.as_posix()}", options)


class WindowsCompilerTests(WindowsToolchainFixture):
    """Check orchestration contracts; full compiler cycles are tested on Windows separately."""

    def setUp(self):
        super().setUp()
        self.clang.unlink()  # Host and target compilers must both use the SDK.
        vendor = self.root / "vendor"
        for name in ("compiler/pp.pas", "rtl/Makefile"):
            path = vendor / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text("source")
        make_tool(self.root / ("make" + EXE_SUFFIX))
        self.builtins = {}
        for cpu, triple in self.triples:
            library = self.sdk / triple / "builtins/clang_rt.builtins.a"
            library.parent.mkdir(parents=True)
            library.write_text("compiler runtime")
            self.builtins[cpu] = library
        unwind = self.sdk / "x86_64-w64-mingw32" / "bin/libunwind.dll"
        unwind.parent.mkdir()
        unwind.write_text("Win64 unwinder")
        self.identity = {"-iV": "3.2.2", "-iSP": "x86_64", "-iSO": "win64"}
        self.commands = {"compiler": [], "runtime": []}
        self.unwind_at_bootstrap = []
        enter = self.contexts.enter_context
        for name, value in (("VENDOR", vendor), ("WORK", self.work)):
            enter(patch.object(compiler, name, value))
        enter(patch.object(compiler, "host_cpu", return_value="x86_64"))
        enter(patch("compiler.platform.system", return_value="Windows"))
        enter(patch.object(compiler, "source_revision", return_value="source revision"))
        enter(patch.object(compiler, "record_build_source"))
        self.llvm = enter(patch.object(compiler, "llvm_options", return_value=("-Clv17.0",)))
        enter(patch.object(compiler, "output", side_effect=self.query))
        self.runner = enter(patch.object(compiler, "run_step", side_effect=self.build_step))
        enter(patch.dict(os.environ, {
            "FPC_BOOTSTRAP": str(self.compiler), "FPC_SOURCE": "", "FPC_COMPILER": "",
        }))

    def query(self, tool, option):
        if option == "-print-libgcc-file-name":
            cpu = "i386" if Path(tool).name.startswith("i686-") else "x86_64"
            return str(self.builtins[cpu])
        return self.identity[option]

    def build_step(self, work, name, command):
        self.commands[name].append(command)
        if name == "compiler":
            unwind = work / "source/compiler/libunwind.dll"
            self.unwind_at_bootstrap.append(unwind.read_text() if unwind.exists() else None)
            executable = {"i386": "ppcross386.exe", "aarch64": "ppcrossa64.exe"}.get(
                work.name.split("-")[0], "ppcx64.exe"
            )
            make_tool(work / "source/compiler" / executable, "compiled backend")
        else:
            units = work / "src/rtl/units" / work.parent.name
            (units / "classes.ppu").write_text("compiled RTL")
            if "-Clflto" in " ".join(command):
                (units / "classes.bc").write_text("classes")
                (units / "system.bc").write_text("system")

    def prepare(self, target="win64"):
        return compiler.prepare_compiler(BuildConfig(target, root=self.root), self.bin)

    def test_arm64_uses_native_pascal_and_pe_linker(self):
        config = BuildConfig("win64", windows_arch="arm64", root=self.root)
        executable, flags = compiler.prepare_compiler(config, self.bin)
        self.assertEqual(executable.name, "ppcrossa64.exe")
        self.assertIn("-Twin64", flags)
        self.llvm.assert_not_called()
        for name in ("compiler", "runtime"):
            command = " ".join(self.commands[name][0])
            self.assertIn("CPU_TARGET=aarch64", command)
            self.assertIn("OS_TARGET=win64", command)
            for option in ("LLVM=1", "-Aclang-llvm", "-XLL"):
                self.assertNotIn(option, command)
                self.assertNotIn(option, flags)

    def test_parallelism_is_applied_without_rebuilding(self):
        with patch.object(compiler, "build_jobs", return_value=6):
            self.prepare()
        for name in ("compiler", "runtime"):
            self.assertIn("-j6", " ".join(self.commands[name][0]))
        with patch.object(compiler, "build_jobs", return_value=3):
            _, flags = self.prepare()
        self.assertIn("-j3", flags)
        self.assertEqual(self.runner.call_count, 2)

    def test_replaced_or_missing_runtime_bitcode_rebuilds_only_the_runtime(self):
        config = BuildConfig("win64", lto=True, root=self.root)
        _, flags = compiler.prepare_compiler(config, self.bin)
        units = Path(next(arg[3:] for arg in flags if arg.startswith("-Fu")))
        bitcode = units / "system.bc"
        compiler.prepare_compiler(config, self.bin)
        self.assertEqual(self.runner.call_count, 2)
        self.edit(bitcode)
        compiler.prepare_compiler(config, self.bin)
        self.assertEqual(bitcode.read_text(), "system")
        bitcode.unlink()
        compiler.prepare_compiler(config, self.bin)
        self.assertEqual(bitcode.read_text(), "system")
        self.assertEqual(len(self.commands["compiler"]), 1)
        self.assertEqual(len(self.commands["runtime"]), 3)

    def test_win32_uses_host_libraries_for_bootstrap_and_target_libraries_for_runtime(self):
        _, flags = self.prepare("win32")
        bootstrap = " ".join(self.commands["compiler"][0])
        runtime = " ".join(self.commands["runtime"][0])
        host = f"-Fl{self.builtins['x86_64'].parent.as_posix()}"
        target = f"-Fl{self.builtins['i386'].parent.as_posix()}"
        self.assertIn(host, bootstrap)
        self.assertNotIn(target, bootstrap)
        self.assertIn(target, runtime)
        self.assertNotIn(host, runtime)
        self.assertIn(f"-Fl{self.builtins['i386'].parent}", flags)
        self.assertEqual(self.unwind_at_bootstrap, ["Win64 unwinder"])

    def test_clang_backend_replacement_behind_wrapper_invalidates_cached_build(self):
        self.prepare()
        self.prepare()
        self.assertEqual(self.runner.call_count, 2)
        for executable in (self.sdk_backend, self.sdk_library):
            with self.subTest(executable=executable.name):
                before = {name: len(calls) for name, calls in self.commands.items()}
                self.edit(executable)
                self.prepare()
                self.assertEqual(
                    {name: len(calls) for name, calls in self.commands.items()},
                    {name: count + 1 for name, count in before.items()},
                )

    def test_missing_host_unwinder_is_restored_before_bootstrap(self):
        executable, _ = self.prepare()
        executable.with_name("libunwind.dll").unlink()
        self.prepare()
        self.assertEqual(self.unwind_at_bootstrap, ["Win64 unwinder", "Win64 unwinder"])

    def test_invalid_bootstrap_is_rejected_before_sdk_probing_or_building(self):
        for option, value in (("-iV", "3.0.4"), ("-iSP", "i386"), ("-iSO", "linux")):
            with (
                self.subTest(option=option),
                patch.dict(self.identity, {option: value}),
                self.assertRaisesRegex(RuntimeError, "native Win64 FPC"),
            ):
                self.prepare()
        self.llvm.assert_not_called()
        self.runner.assert_not_called()
        self.assertEqual(list(self.work.iterdir()), [])

    def test_spaced_paths_are_rejected_before_sdk_probing_or_building(self):
        with (
            patch.object(compiler, "WORK", self.work / "path with spaces"),
            self.assertRaisesRegex(RuntimeError, "paths without spaces"),
        ):
            self.prepare()
        self.llvm.assert_not_called()
        self.runner.assert_not_called()
        self.assertEqual(list(self.work.iterdir()), [])


if __name__ == "__main__":
    unittest.main()
