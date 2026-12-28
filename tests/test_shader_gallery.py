import asyncio
import contextlib
import enum
import errno
import fcntl
import html
import importlib
import importlib.util
import inspect
import io
import itertools
import json
import os
from pathlib import Path
import runpy
import select
import shutil
import signal
import socket
import stat
import subprocess
import sys
import tempfile
import threading
import time
from types import SimpleNamespace
import unittest
from unittest import mock
import weakref


ROOT = Path(__file__).resolve().parents[1]
GALLERY = runpy.run_path(str(ROOT / "tools/shader_gallery.py"))


class DelegatingStdout:
    """A Python stdout wrapper, such as a tee or a notebook stream, with no binary buffer."""

    def __init__(self, stream):
        self.stream = stream

    def write(self, text):
        return self.stream.write(text)

    def flush(self):
        return self.stream.flush()


class TeeStdout(DelegatingStdout):
    """A tee that exposes the primary stream's attributes, including its binary buffer, but writes text."""

    def __init__(self, stream, mirror):
        super().__init__(stream)
        self.mirror = mirror

    def __getattr__(self, name):
        return getattr(self.stream, name)

    def write(self, text):
        self.mirror.write(text)
        return super().write(text)


def stack_names(frame):
    names = []
    while frame is not None:
        names.append(frame.f_code.co_name)
        frame = frame.f_back
    return names


class PreviewTimesTests(unittest.TestCase):
    def test_missing_config_names_the_checkout_relative_path(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with self.assertRaises(FileNotFoundError) as caught:
                GALLERY["read_preview_times"](root, ["aurora"])
            self.assertEqual(caught.exception.filename, "gallery/preview-times.json")
            self.assertEqual(GALLERY["read_provenance"](root), {})

    def test_reads_optional_overrides(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            gallery = root / "gallery"
            gallery.mkdir()
            (gallery / "preview-times.json").write_text('{"aurora": 2.5}', encoding="utf-8")

            times = GALLERY["read_preview_times"](root, ["aurora", "waves"])

            self.assertEqual(times, {"aurora": 2.5})
            self.assertEqual(times.get("waves", GALLERY["DEFAULT_TIME"]), 3)

    def test_rejects_invalid_overrides(self):
        samples = [
            ("[]", "expected a JSON object"),
            ("null", "expected a JSON object"),
            ("{", "Expecting property name"),
            ('{"aurora":1,"aurora":2}', "duplicate key 'aurora'"),
            ('{"unlisted":3}', "unknown indexed shaders: unlisted"),
            ('{"aurora":true}', "timestamp for 'aurora'"),
            ('{"aurora":-1}', "timestamp for 'aurora'"),
            ('{"aurora":NaN}', "timestamp for 'aurora'"),
            ('{"aurora":1e39}', "timestamp for 'aurora'"),
            ('{"aurora":1e500}', "timestamp for 'aurora'"),
            ('{"aurora":' + "9" * 1000 + "}", "timestamp for 'aurora'"),
        ]
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            gallery = root / "gallery"
            gallery.mkdir()
            path = gallery / "preview-times.json"
            for content, diagnostic in samples:
                with self.subTest(diagnostic=diagnostic):
                    path.write_text(content, encoding="utf-8")
                    with self.assertRaisesRegex(ValueError, rf"preview-times\.json: {diagnostic}"):
                        GALLERY["read_preview_times"](root, ["aurora"])


    def test_build_keeps_valid_times_when_some_entries_are_bad(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            gallery = root / "gallery"
            gallery.mkdir()
            (gallery / "preview-times.json").write_text(
                '{"aurora": 1, "aurora": 2, "waves": 4, "plasma": -1, "unlisted": 3}',
                encoding="utf-8",
            )
            warnings = []

            times = GALLERY["read_preview_times"](root, ["aurora", "waves", "plasma"], warn=warnings.append)

            self.assertEqual(times, {"aurora": None, "waves": 4, "plasma": None})
            self.assertEqual(len(warnings), 3)
            self.assertIn("unknown indexed shaders: unlisted", warnings[0])
            self.assertIn("Skipping the frame time check for aurora", warnings[1])
            self.assertIn("Skipping the frame time check for plasma", warnings[2])


class InputFileTests(unittest.TestCase):
    def test_json_opens_each_parent_without_following_links(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            path = Path("shaders/aurora/metadata.json")
            (root / path).parent.mkdir(parents=True)
            (root / path).write_text('{"name": "Aurora"}', encoding="utf-8")

            with mock.patch.object(os, "open", wraps=os.open) as opened:
                self.assertEqual(GALLERY["read_json"](root, path), {"name": "Aurora"})

        self.assertEqual([call.args[0] for call in opened.call_args_list], [root, *path.parts])
        for call in opened.call_args_list:
            self.assertTrue(call.args[1] & os.O_NOFOLLOW)
        for call in opened.call_args_list[:-1]:
            self.assertTrue(call.args[1] & os.O_DIRECTORY)
        self.assertTrue(opened.call_args.args[1] & os.O_NONBLOCK)
        self.assertTrue(all("dir_fd" in call.kwargs for call in opened.call_args_list[1:]))

    def test_nonregular_descriptor_is_rejected_before_reading(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "index.json").write_text("{}", encoding="utf-8")
            with mock.patch.object(os, "fstat", return_value=SimpleNamespace(st_mode=stat.S_IFDIR)):
                with mock.patch.object(os, "fdopen") as reader:
                    with self.assertRaisesRegex(OSError, "expected a regular file"):
                        GALLERY["read_json"](root, Path("index.json"))
                    reader.assert_not_called()

    def test_regular_descriptor_is_blocking_when_read(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "input").write_bytes(b"contents")
            with GALLERY["open_input_directory"](root, Path()) as parent:
                with GALLERY["open_regular_input"](parent, "input") as source:
                    self.assertTrue(os.get_blocking(source.fileno()))
                    self.assertEqual(source.read(), b"contents")


class PreviewProvenanceTests(unittest.TestCase):
    def test_detects_stale_or_unverified_previews(self):
        with tempfile.TemporaryDirectory() as directory:
            assembled = Path(directory) / "aurora.metal"
            assembled.write_bytes(b"assembled source\n")
            preview = Path(directory) / "aurora.webp"
            preview.write_bytes(b"original still")
            record = {
                "sourceSha256": GALLERY["file_hash"](assembled),
                "previewSha256": GALLERY["file_hash"](preview),
                "timeSeconds": 3,
            }
            issue = GALLERY["preview_issue"]
            self.assertIsNone(issue(assembled, preview, record, 3))
            self.assertIsNone(issue(assembled, preview, record, None))
            self.assertEqual(issue(assembled, preview, record, 5), "preview timestamp changed")

            source_mismatch = {**record, "sourceSha256": "0" * 64}
            self.assertEqual(issue(assembled, preview, source_mismatch, 3), "preview source differs from the download")
            old_record = {"sourceSha256": record["sourceSha256"], "timeSeconds": 3}
            self.assertEqual(issue(assembled, preview, old_record, 3), "preview provenance is missing or invalid")

            preview.write_bytes(b"swapped still")
            self.assertEqual(issue(assembled, preview, record, 3), "preview image differs from its recorded hash")

    def test_summary_preserves_existing_content_and_escapes_warning_text(self):
        with tempfile.TemporaryDirectory() as directory:
            summary = Path(directory) / "step-summary.md"
            summary.write_text("Existing content\n", encoding="utf-8")
            with mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": str(summary)}):
                GALLERY["write_warning_summary"](["aurora: unexpected </pre> & more"])
            content = summary.read_text(encoding="utf-8")
            self.assertTrue(content.startswith("Existing content\n"))
            self.assertIn("Shader gallery preview check", content)
            self.assertIn("aurora: unexpected &lt;/pre&gt; &amp; more", content)

    def test_summary_uses_escaped_bytes_and_existing_size_for_overflow(self):
        with tempfile.TemporaryDirectory() as directory:
            summary = Path(directory) / "step-summary.md"
            existing = "Existing content\n".encode("utf-8")
            summary.write_bytes(existing)
            warning = "é<&" * 128
            report = GALLERY["write_warning_summary"]
            with mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": str(summary)}):
                report([warning], failed=True, failure_detail="checker <detail>")
                full_report = summary.read_bytes()
                self.assertIn(html.escape(warning).encode("utf-8"), full_report)
                for remaining in (len(full_report), len(full_report) - 1):
                    with self.subTest(limit=remaining):
                        summary.write_bytes(existing)
                        with mock.patch.dict(report.__globals__, {"STEP_SUMMARY_LIMIT": remaining}):
                            report([warning], failed=True, failure_detail="checker <detail>")
                        result = summary.read_bytes()
                        self.assertTrue(result.startswith(existing))
                        self.assertLessEqual(len(result), remaining)
                        if remaining == len(full_report):
                            self.assertEqual(result, full_report)
                        else:
                            self.assertIn(b"Gallery build failed", result)
                            self.assertIn(b"checker &lt;detail&gt;", result)
                            self.assertIn(b"full gallery report exceeds", result)
                            self.assertNotIn(html.escape(warning).encode("utf-8"), result)


class MarkupTests(unittest.TestCase):
    def test_escapes_shader_ids_and_links_in_attributes(self):
        shader_id = 'Example "A" & B'
        escaped_id = "Example &quot;A&quot; &amp; B"
        card = GALLERY["card"]({"name": "Example"}, shader_id, True, "revision")
        page = GALLERY["page"]({"shaders": [shader_id]}, [card])

        self.assertIn(f'id="{escaped_id}"', page)
        self.assertIn(f'data-shaders="{escaped_id}"', page)
        self.assertIn(f'src="previews/{escaped_id}.webp"', page)
        self.assertIn(f'href="sources/{escaped_id}.metal"', page)
        self.assertIn(
            f'href="https://github.com/hbmartin/HolodeckShaders/blob/revision/shaders/{escaped_id}/body.metal"',
            page,
        )


@unittest.skipUnless(os.environ.get("GALLERY_PARITY_CHECKER_ARTIFACT"), "requires a prepared checker")
class CheckerIDParityTests(unittest.TestCase):
    def test_gallery_id_rule_matches_the_pinned_checker(self):
        package = "holodeck_shader_check"

        def checker_modules():
            return [name for name in sys.modules if name == package or name.startswith(f"{package}.")]

        self.assertFalse(checker_modules(), "Checker modules are already loaded")
        samples = (
            "aurora", "7", "aurora-wave-2", "a" * 100, "a" * 101, "", None, 42, [],
            "Aurora", "aurora wave", "aurora_wave", "aurora--wave", "-aurora", "aurora-", "aurora\n", "élan",
        )
        with tempfile.TemporaryDirectory() as directory:
            artifact = Path(directory).resolve() / "checker.pyz"
            shutil.copyfile(os.environ["GALLERY_PARITY_CHECKER_ARTIFACT"], artifact)
            subprocess.run([
                sys.executable, "-I", str(ROOT / "tools/checker_bootstrap.py"),
                "verify-artifact", "--artifact", str(artifact),
            ], check=True)
            with mock.patch.object(sys, "path", [str(artifact), *sys.path]):
                try:
                    authoring = importlib.import_module(f"{package}.authoring")
                    self.assertEqual(getattr(authoring.__spec__.loader, "archive", None), str(artifact))
                    checker = authoring.Authoring(ROOT)
                    for shader_id in samples:
                        with self.subTest(shader_id=shader_id):
                            self.assertEqual(GALLERY["valid_id"](shader_id), checker.valid_id(shader_id))
                finally:
                    for name in checker_modules():
                        del sys.modules[name]


class BuildSummaryTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.index = self.root / "index.json"
        self.catalog = {"shaders": ["aurora"], "defaultShaderID": "aurora"}
        self.collection = {"id": "featured", "name": "Featured", "shaderIDs": ["aurora"]}
        self.index.write_text(json.dumps(self.catalog), encoding="utf-8")
        self.write_shader_metadata("aurora")
        self.gallery = self.root / "gallery"
        self.gallery.mkdir()
        (self.gallery / "preview-times.json").write_text('{"unlisted": 3}', encoding="utf-8")
        (self.gallery / "style.css").write_text("body {}", encoding="utf-8")
        (self.gallery / "gallery.js").write_text("", encoding="utf-8")
        self.summary = self.root / "step-summary.md"
        self.artifact = self.root / "prepared checker.pyz"
        self.artifact.write_bytes(b"prepared checker")
        self.site = self.root / "dist/HolodeckShaders"

    def write_shader_metadata(self, shader_id):
        asset = self.root / "shaders" / shader_id
        asset.mkdir(parents=True)
        (asset / "metadata.json").write_text(json.dumps({
            "name": shader_id, "shared": ["common", "fragment"],
            "colors": [[0, 0, 0], [1, 1, 1]],
        }), encoding="utf-8")

    def run_build(self, *, checker_artifact=None, run=None, assembly=None):
        def assemble(command, shader_id):
            Path(command[-1]).write_text("assembled Metal", encoding="utf-8")

        outputs = ["revision"]
        if checker_artifact is None:
            outputs.append(json.dumps({"artifactPath": str(self.artifact)}))
        outputs.append(b"")
        with contextlib.ExitStack() as stack:
            stack.enter_context(mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": str(self.summary)}))
            lookup = stack.enter_context(mock.patch.object(GALLERY["subprocess"], "check_output", side_effect=outputs))
            stack.enter_context(mock.patch.object(subprocess, "run", side_effect=run))
            stack.enter_context(mock.patch.dict(GALLERY["build"].__globals__, {"run_assembly": assembly or assemble}))
            stack.enter_context(contextlib.redirect_stdout(io.StringIO()))
            self.stderr = stack.enter_context(contextlib.redirect_stderr(io.StringIO()))
            GALLERY["build"](self.root, checker_artifact=checker_artifact)
        return [call.args[0] for call in lookup.call_args_list]

    def test_preview_warnings_allow_the_build_to_succeed(self):
        self.run_build()

        self.assertTrue((self.root / "dist/HolodeckShaders/index.html").is_file())
        for name in ("style.css", "gallery.js"):
            self.assertEqual((self.site / name).read_bytes(), (self.gallery / name).read_bytes())
        content = self.summary.read_text(encoding="utf-8")
        self.assertIn("unknown indexed shaders: unlisted", content)
        self.assertNotIn("Gallery build failed", content)

    def test_rejected_preview_is_skipped_and_uses_a_placeholder(self):
        previews = self.gallery / "previews"
        previews.mkdir()
        (previews / "aurora.webp").write_bytes(b"sample still")
        open_file = os.open

        def reject_preview(path, flags, *args, **kwargs):
            if path == "aurora.webp":
                self.assertTrue(flags & os.O_NOFOLLOW)
                raise OSError(errno.ELOOP, "preview is a symlink", path)
            return open_file(path, flags, *args, **kwargs)

        with mock.patch.object(os, "open", side_effect=reject_preview):
            self.run_build()

        self.assertFalse((self.site / "previews/aurora.webp").exists())
        self.assertIn("Preview pending", (self.site / "index.html").read_text(encoding="utf-8"))
        self.assertIn("Skipping preview 'gallery/previews/aurora.webp'", self.stderr.getvalue())
        self.assertIn("gallery/previews/aurora.webp", self.summary.read_text(encoding="utf-8"))

    def test_rejected_static_asset_preserves_the_previous_site(self):
        self.site.mkdir(parents=True)
        previous_page = self.site / "index.html"
        previous_page.write_text("previous gallery", encoding="utf-8")
        previous_assets = {"style.css": b"previous CSS", "gallery.js": b"previous JS"}
        for name, contents in previous_assets.items():
            (self.site / name).write_bytes(contents)
        open_file = os.open

        for asset in ("style.css", "gallery.js"):
            with self.subTest(asset=asset):
                def reject_asset(path, flags, *args, **kwargs):
                    if path == asset:
                        self.assertTrue(flags & os.O_NOFOLLOW)
                        self.assertIn("dir_fd", kwargs)
                        raise OSError(errno.ELOOP, "linked asset", path)
                    return open_file(path, flags, *args, **kwargs)

                with mock.patch.object(os, "open", side_effect=reject_asset):
                    with self.assertRaisesRegex(OSError, f"gallery/{asset}"):
                        self.run_build()
                self.assertEqual(previous_page.read_text(encoding="utf-8"), "previous gallery")
                for name, contents in previous_assets.items():
                    self.assertEqual((self.site / name).read_bytes(), contents)
                self.assertIn("Gallery build failed", self.summary.read_text(encoding="utf-8"))
                self.summary.unlink()

    def test_nonregular_static_asset_error_names_the_source_without_an_errno(self):
        self.site.mkdir(parents=True)
        asset = self.gallery / "style.css"
        asset.unlink()
        asset.mkdir()

        with self.assertRaisesRegex(OSError, r"^gallery/style\.css: .*expected a regular file") as caught:
            GALLERY["copy_gallery_assets"](self.root, self.site)
        self.assertNotIn("[Errno None]", str(caught.exception))

    def test_static_asset_read_failure_survives_a_destination_close_failure(self):
        self.site.mkdir(parents=True)
        source = mock.Mock()
        source.read.side_effect = OSError(errno.EIO, "read failed")
        target = mock.Mock()
        target.close.side_effect = OSError(errno.ENOSPC, "close failed")
        copy_assets = GALLERY["copy_gallery_assets"]
        reader = mock.Mock(return_value=contextlib.nullcontext(source))
        with mock.patch.dict(copy_assets.__globals__, {"open_regular_input": reader}), mock.patch.object(
            Path, "open", return_value=target,
        ):
            with self.assertRaises(OSError) as caught:
                copy_assets(self.root, self.site)
        self.assertEqual(caught.exception.filename, "gallery/style.css")
        self.assertEqual(caught.exception.errno, errno.EIO)
        self.assertIn("read failed", str(caught.exception))
        target.close.assert_called_once_with()

    def test_static_asset_write_or_flush_failure_names_the_destination(self):
        self.site.mkdir(parents=True)
        target_path = self.site / "style.css"
        original_open = Path.open

        def open_path(path, *args, **kwargs):
            if path == target_path:
                return target
            return original_open(path, *args, **kwargs)

        for operation in ("write", "close"):
            with self.subTest(operation=operation):
                target = mock.Mock()
                getattr(target, operation).side_effect = OSError(errno.ENOSPC, "disk full")
                with mock.patch.object(Path, "open", open_path):
                    with self.assertRaises(OSError) as caught:
                        GALLERY["copy_gallery_assets"](self.root, self.site)
                self.assertEqual(caught.exception.filename, str(target_path))
                self.assertEqual(caught.exception.errno, errno.ENOSPC)

    def test_rejected_index_preserves_previous_site(self):
        previous_page = self.site / "index.html"
        self.site.mkdir(parents=True)
        previous_page.write_text("previous gallery", encoding="utf-8")
        open_file = os.open

        def reject_index(path, flags, *args, **kwargs):
            if path == "index.json":
                self.assertTrue(flags & os.O_NOFOLLOW)
                raise OSError(errno.ELOOP, "index is a symlink", path)
            return open_file(path, flags, *args, **kwargs)

        with mock.patch.object(os, "open", side_effect=reject_index):
            with self.assertRaisesRegex(ValueError, r"index\.json: .*index is a symlink"):
                self.run_build()
        self.assertEqual(previous_page.read_text(encoding="utf-8"), "previous gallery")

    def test_preview_warnings_preserve_all_sorted_keys_and_abbreviate_oversized_keys(self):
        ids = ["a" * 100, *(f"sample-{n:02d}" for n in range(30))]
        timestamps = {key: 3 for key in ["z" * 10_000, *reversed(ids)]}
        provenance = {key: {} for key in ["y" * 10_000, *reversed(ids[:-1])]}
        (self.gallery / "preview-times.json").write_text(json.dumps(timestamps), encoding="utf-8")
        (self.gallery / "preview-provenance.json").write_text(json.dumps(provenance), encoding="utf-8")
        previews = self.gallery / "previews"
        previews.mkdir()
        (previews / f"{ids[-1]}.webp").touch()

        report_warning = mock.Mock()
        with mock.patch.dict(GALLERY["build"].__globals__, {"warn": report_warning}):
            self.run_build()

        warnings = [call.args[0] for call in report_warning.call_args_list]
        preview_times_warning, orphans_warning = warnings
        listed = ", ".join(ids)
        self.assertTrue(preview_times_warning.startswith(f"preview-times.json: unknown indexed shaders: {listed}, "))
        self.assertTrue(orphans_warning.startswith(
            f"Remove preview files or provenance for unindexed shaders: {listed}, ",
        ))
        summary = self.summary.read_text(encoding="utf-8")
        for warning in warnings:
            self.assertIn("...", warning)
            self.assertLess(len(warning), len(listed) + 220)
            self.assertIn(html.escape(warning), summary)

    def test_build_verifies_and_uses_a_private_copy_of_either_checker(self):
        indexed = ["aurora", "waves"]
        self.index.write_text(json.dumps({
            "shaders": ["aurora", "aurora", "waves"],
            "defaultShaderID": "aurora",
            "collections": [{**self.collection, "shaderIDs": ["waves", "aurora", "waves"]}],
        }), encoding="utf-8")
        self.write_shader_metadata("waves")

        def run(command, *, check):
            self.assertTrue(check)
            staged = Path(command[-1])
            self.assertEqual(command, [
                sys.executable, "-I", str(self.root / "tools/checker_bootstrap.py"),
                "verify-artifact", "--artifact", str(staged),
            ])
            self.assertNotEqual(staged, self.artifact)
            self.assertEqual(staged.read_bytes(), self.artifact.read_bytes())
            verified.append(staged)

        def assemble(command, shader_id):
            checker = Path(command[2])
            self.assertEqual(verified, [checker])
            output = checker.parent / "site/sources" / f"{shader_id}.metal"
            self.assertEqual(command, [
                sys.executable, "-I", str(checker), "assemble", str(self.root), "shader", shader_id,
                "--output", str(output),
            ])
            output.write_text("assembled Metal", encoding="utf-8")
            assembled.append(shader_id)

        for checker_artifact in (None, self.artifact):
            with self.subTest(checker_artifact=checker_artifact):
                verified = []
                assembled = []
                lookups = self.run_build(checker_artifact=checker_artifact, run=run, assembly=assemble)
                prepare_commands = [command[-1] for command in lookups if command[0] != "git"]
                self.assertEqual(prepare_commands, ["prepare"] if checker_artifact is None else [])
                self.assertEqual(assembled, indexed)
                self.assertEqual(len(verified), 1)
                self.assertFalse(verified[0].exists())
                self.assertFalse(list(self.site.rglob("*.pyz")))
                self.assertFalse(list(self.site.parent.glob(".gallery-backup-*")))
                page = (self.site / "index.html").read_text(encoding="utf-8")
                self.assertEqual(page.count('id="aurora"'), 1)
                # The index lists aurora first, so waves is newer and leads both filters and the cards.
                self.assertEqual(page.count('data-shaders="waves aurora"'), 2)
                self.assertLess(page.index('id="waves"'), page.index('id="aurora"'))
                summary = self.summary.read_text(encoding="utf-8")
                self.assertIn("index.json: shaders[1]: duplicate shader ID &#x27;aurora&#x27;", summary)
                self.assertIn("index.json: collections[0].shaderIDs[2]: duplicate shader ID &#x27;waves&#x27;", summary)
                self.summary.unlink()

    def test_checker_verification_failure_names_the_original_file_and_status(self):
        def reject(command, *, check):
            raise subprocess.CalledProcessError(status, command)

        for checker_artifact, origin, status, message in (
            (None, "the prepared cache", 1, "exit status 1"),
            (self.artifact, "--checker-artifact", 2, "exit status 2"),
            (self.artifact, "--checker-artifact", -signal.SIGKILL, "terminated by SIGKILL"),
            (self.artifact, "--checker-artifact", -999, "terminated by signal 999"),
        ):
            with self.subTest(origin=origin, status=status):
                with self.assertRaises(ValueError) as caught:
                    self.run_build(checker_artifact=checker_artifact, run=reject)
                self.assertIn(f"checker from {origin}: {self.artifact}", str(caught.exception))
                self.assertIn(f"({message})", str(caught.exception))
                self.assertIn("Gallery build failed", self.summary.read_text(encoding="utf-8"))
                self.summary.unlink()

    def test_assembly_streams_stderr_and_summarizes_the_start_and_end(self):
        marker = self.root / "received-progress"
        diagnostic = "holodeck-shader-check: Missing name/description for <aurora>\n"
        progress = "starting assembly!"
        omitted = "intermediate checker output"
        remainder = "\n" + "é" * 600 + omitted + "é" * 1024 + "\n" + diagnostic
        script = """
import os
from pathlib import Path
import sys
import time

marker = Path(sys.argv[1])
os.write(2, sys.argv[2].encode('utf-8'))
deadline = time.monotonic() + 5
while not marker.exists():
    if time.monotonic() >= deadline:
        sys.exit(99)
    time.sleep(0.01)
os.write(2, sys.argv[3].encode('utf-8'))
sys.exit(1)
"""

        def assemble(command, shader_id):
            def flushed():
                if self.stderr.getvalue().endswith(progress):
                    marker.touch()

            with mock.patch.object(self.stderr, "flush", side_effect=flushed):
                GALLERY["run_assembly"](
                    [sys.executable, "-I", "-c", script, str(marker), progress, remainder], shader_id,
                )

        with self.assertRaisesRegex(ValueError, r"^Could not assemble shader 'aurora' \(exit status 1\)$"):
            self.run_build(assembly=assemble)
        self.assertTrue(self.stderr.getvalue().endswith(progress + remainder))
        summary = self.summary.read_text(encoding="utf-8")
        self.assertIn("Gallery build failed", summary)
        self.assertIn("Could not assemble shader &#x27;aurora&#x27; (exit status 1)", summary)
        self.assertIn(html.escape(diagnostic.strip()), summary)
        self.assertIn(progress, summary)
        self.assertIn("Middle of checker output omitted", summary)
        self.assertNotIn(omitted, summary)
        self.assertLess(len(summary.encode("utf-8")), GALLERY["CHECKER_SUMMARY_LIMIT"] + 600)

    def test_assembly_deadline_with_stderr_open_or_closed(self):
        run_assembly = GALLERY["run_assembly"]
        limit = GALLERY["CHECKER_TIMEOUT"]
        self.assertEqual(limit, 30)
        for close_stderr in (False, True):
            with self.subTest(close_stderr=close_stderr):
                reader, writer = os.pipe()
                with os.fdopen(reader, "rb") as stderr, os.fdopen(writer, "wb", buffering=0) as child_stderr:
                    child_stderr.write(b"checker progress\n")
                    if close_stderr:
                        child_stderr.close()
                    checker = mock.Mock(stderr=stderr)
                    checker.poll.return_value = None
                    checker.wait.side_effect = [subprocess.TimeoutExpired("checker", limit), -signal.SIGKILL]
                    clock = SimpleNamespace(now=0)

                    def select(*, timeout):
                        self.assertLessEqual(selector.select.call_count, 2)
                        if selector.select.call_count == 1 or close_stderr:
                            clock.now += 1
                            return [object()]
                        clock.now = limit
                        return []

                    selector = mock.Mock()
                    selector.select.side_effect = select
                    selectors = SimpleNamespace(EVENT_READ=1, DefaultSelector=lambda: contextlib.nullcontext(selector))
                    hooks = {"monotonic": lambda: clock.now, "selectors": selectors}
                    with mock.patch.dict(run_assembly.__globals__, hooks), mock.patch.object(subprocess, "Popen") as popen:
                        popen.return_value.__enter__.return_value = checker
                        with self.assertRaisesRegex(GALLERY["AssemblyError"], "aurora.*timed out after 30 seconds"):
                            self.run_build(assembly=run_assembly)
                        popen.assert_called_once_with(mock.ANY, stdin=subprocess.DEVNULL, stderr=subprocess.PIPE)

                    timeout = limit - 2 if close_stderr else 0
                    checker.wait.assert_has_calls([mock.call(timeout=timeout), mock.call()])
                    checker.kill.assert_called_once_with()
                    summary = self.summary.read_text(encoding="utf-8")
                    self.assertIn("Gallery build failed", summary)
                    self.assertIn("timed out after 30 seconds", summary)
                    self.assertIn("checker progress", summary)
                    self.summary.unlink()

    def test_assembly_drains_queued_stderr_without_waiting_for_an_inherited_writer(self):
        reader, writer = os.pipe()
        with os.fdopen(reader, "rb") as stderr, os.fdopen(writer, "wb", buffering=0) as inherited:
            inherited.write(b"final error\n")
            checker = mock.Mock(stderr=stderr)
            checker.poll.return_value = checker.wait.return_value = 1
            watchdog = threading.Timer(5, inherited.close)
            watchdog.start()
            try:
                with mock.patch.object(subprocess, "Popen") as popen, contextlib.redirect_stderr(io.StringIO()) as log:
                    popen.return_value.__enter__.return_value = checker
                    with self.assertRaises(GALLERY["AssemblyError"]) as caught:
                        GALLERY["run_assembly"](["checker"], "aurora")
                self.assertFalse(inherited.closed)
                self.assertEqual(log.getvalue(), "final error\n")
                self.assertEqual(caught.exception.summary, "Could not assemble shader 'aurora' (exit status 1)\nfinal error")
                checker.kill.assert_not_called()
            finally:
                watchdog.cancel()
                watchdog.join()

    def test_invalid_metadata_stops_before_assembly_and_keeps_the_previous_site(self):
        previous_page = self.site / "index.html"
        self.site.mkdir(parents=True)
        previous_page.write_text("previous gallery", encoding="utf-8")
        metadata = self.root / "shaders/aurora/metadata.json"
        valid = json.loads(metadata.read_text(encoding="utf-8"))
        cases = (
            ("{", "Expecting property name"),
            ("[]", "expected a JSON object"),
            ('{"name": 42, "name": "Aurora"}', "duplicate key 'name'"),
            (json.dumps({**valid, "name": 42}), "name must be a string"),
            (json.dumps({**valid, "name": "\ud800"}), "name must be valid UTF-8 text"),
            (json.dumps({**valid, "description": []}), "description must be a string"),
            (json.dumps({**valid, "description": "\ud800"}), "description must be valid UTF-8 text"),
            (json.dumps({key: value for key, value in valid.items() if key != "colors"}), "missing field 'colors'"),
            (json.dumps({**valid, "colors": [[0, 0, 0], [1, 2, 1]]}), "colors must contain two RGB triplets"),
            (json.dumps({key: value for key, value in valid.items() if key != "shared"}), "missing field 'shared'"),
            (json.dumps({**valid, "shared": ["common", 42]}), "shared must be a list of strings"),
        )
        for contents, detail in cases:
            with self.subTest(contents=contents):
                metadata.write_text(contents, encoding="utf-8")
                run = mock.Mock()
                with self.assertRaisesRegex(ValueError, rf"shaders/aurora/metadata\.json: {detail}"):
                    self.run_build(run=run)
                self.assertEqual([call.args[0][3] for call in run.call_args_list], ["verify-artifact"])
                self.assertEqual(previous_page.read_text(encoding="utf-8"), "previous gallery")

    def test_card_errors_are_not_reported_as_metadata_errors(self):
        broken_card = mock.Mock(side_effect=TypeError("invalid card template"))
        with mock.patch.dict(GALLERY["build"].__globals__, {"card": broken_card}):
            with self.assertRaisesRegex(TypeError, "invalid card template"):
                self.run_build()

    def test_json_depth_errors_identify_the_input(self):
        loads = json.loads
        sentinel = '{"too_deep": true}'

        def reject_deep_json(contents, **kwargs):
            if contents == sentinel:
                raise RecursionError("decoder depth exceeded")
            return loads(contents, **kwargs)

        with mock.patch.object(json, "loads", side_effect=reject_deep_json):
            metadata = self.root / "shaders/aurora/metadata.json"
            for path, diagnostic in (
                (self.index, r"index\.json: JSON nesting is too deep"),
                (metadata, r"shaders/aurora/metadata\.json: JSON nesting is too deep"),
            ):
                with self.subTest(path=path):
                    original = path.read_text(encoding="utf-8")
                    try:
                        path.write_text(sentinel, encoding="utf-8")
                        with self.assertRaisesRegex(ValueError, diagnostic):
                            self.run_build()
                        if path == self.index:
                            self.assert_render_rejects_catalog(diagnostic)
                    finally:
                        path.write_text(original, encoding="utf-8")
                        self.summary.unlink(missing_ok=True)

            for name in ("preview-times.json", "preview-provenance.json"):
                (self.gallery / name).write_text(sentinel, encoding="utf-8")
            self.run_build()

        summary = self.summary.read_text(encoding="utf-8")
        self.assertIn("preview-times.json: JSON nesting is too deep. Skipping preview timestamp comparisons.", summary)
        self.assertIn("Cannot read preview provenance: preview-provenance.json: JSON nesting is too deep", summary)
        self.assertNotIn("Gallery build failed", summary)

    def test_invalid_catalog_fields_keep_the_previous_site(self):
        previous_page = self.site / "index.html"
        self.site.mkdir(parents=True)
        previous_page.write_text("previous gallery", encoding="utf-8")
        samples = [
            ([], r"index\.json: expected a JSON object"),
            ('{"shaders": [], "shaders": ["aurora"], "defaultShaderID": "aurora"}',
             r"index\.json: duplicate key 'shaders'"),
            ('{"collections": [{"id": "featured", "id": "favorites"}]}', r"index\.json: duplicate key 'id'"),
            ({**self.catalog, "shaders": []}, r"index\.json: shaders must be a nonempty list"),
            ({"shaders": [{}]}, r"index\.json: shaders\[0\]"),
            ({"shaders": [""]}, r"index\.json: shaders\[0\]"),
            ({"shaders": ["  "]}, r"index\.json: shaders\[0\]"),
            ({"shaders": ["aurora wave"]}, r"index\.json: shaders\[0\]"),
            ({"shaders": ["Aurora"]}, r"index\.json: shaders\[0\]"),
            ({"shaders": ["aurora--wave"]}, r"index\.json: shaders\[0\]"),
            ({"shaders": ["a" * 101]}, r"index\.json: shaders\[0\]"),
            ({"shaders": ["aurora"]}, r"index\.json: defaultShaderID"),
            ({**self.catalog, "defaultShaderID": "unlisted"}, r"index\.json: defaultShaderID"),
            ({**self.catalog, "defaultShaderID": {}}, r"index\.json: defaultShaderID"),
            ({**self.catalog, "collections": None}, r"index\.json: collections must be a list"),
            ({**self.catalog, "collections": [42]}, r"index\.json: collections\[0\] must be an object"),
        ]
        for collection, field in (
            ({"name": "Featured", "shaderIDs": ["aurora"]}, r"\[0\]\.id must be"),
            ({**self.collection, "id": "Featured!"}, r"\[0\]\.id must be"),
            ({**self.collection, "id": "a" * 101}, r"\[0\]\.id must be"),
            ({**self.collection, "id": "all"}, r"\[0\]\.id: 'all' is reserved"),
            ({**self.collection, "name": ""}, r"\[0\]\.name"),
            ({**self.collection, "name": "\ud800"}, r"\[0\]\.name must be valid UTF-8 text"),
            ({**self.collection, "shaderIDs": "aurora"}, r"\[0\]\.shaderIDs"),
            ({**self.collection, "shaderIDs": ["unlisted"]}, r"\[0\]\.shaderIDs"),
        ):
            samples.append(({**self.catalog, "collections": [collection]}, rf"index\.json: collections{field}"))
        samples.append((
            {**self.catalog, "collections": [self.collection, {**self.collection, "name": "Favorites"}]},
            r"index\.json: collections\[1\]\.id: duplicate collection ID 'featured'",
        ))
        for index, diagnostic in samples:
            with self.subTest(index=index):
                self.index.write_text(index if isinstance(index, str) else json.dumps(index), encoding="utf-8")
                with self.assertRaisesRegex(ValueError, diagnostic):
                    self.run_build()
                self.assertEqual(previous_page.read_text(encoding="utf-8"), "previous gallery")
                self.assertIn("Gallery build failed", self.summary.read_text(encoding="utf-8"))
                self.summary.unlink()
                self.assert_render_rejects_catalog(diagnostic)

    def assert_render_rejects_catalog(self, message):
        main = GALLERY["main"]
        render = mock.Mock()
        fixture = {"__file__": str(self.root / "tools/shader_gallery.py"), "render": render}
        with contextlib.ExitStack() as stack:
            stack.enter_context(mock.patch.dict(main.__globals__, fixture))
            stack.enter_context(mock.patch.object(sys, "argv", ["shader_gallery.py", "render"]))
            diagnostic = stack.enter_context(contextlib.redirect_stderr(io.StringIO()))
            with self.assertRaises(SystemExit) as caught:
                main()
        self.assertEqual(caught.exception.code, 1)
        self.assertRegex(diagnostic.getvalue(), rf"shader gallery: {message}")
        self.assertNotIn("Keeping the first occurrence", diagnostic.getvalue())
        render.assert_not_called()

    def test_render_rejects_repeated_shader_ids_before_preflight(self):
        for catalog, field in (
            ({**self.catalog, "shaders": ["aurora", "aurora"]}, r"shaders\[1\]"),
            ({**self.catalog, "collections": [{**self.collection, "shaderIDs": ["aurora", "aurora"]}]},
             r"collections\[0\]\.shaderIDs\[1\]"),
        ):
            with self.subTest(field=field):
                self.index.write_text(json.dumps(catalog), encoding="utf-8")
                self.assert_render_rejects_catalog(rf"index\.json: {field}: duplicate shader ID 'aurora'")

    def test_render_dispatches_with_valid_catalog_and_selection(self):
        main = GALLERY["main"]
        render = mock.Mock()
        fixture = {"__file__": str(self.root / "tools/shader_gallery.py"), "render": render}
        with mock.patch.dict(main.__globals__, fixture):
            with mock.patch.object(sys, "argv", ["shader_gallery.py", "render", "--shader", "aurora"]):
                main()

        render.assert_called_once_with(self.root.resolve(), self.catalog, mock.ANY, cli=True)
        self.assertEqual(render.call_args.args[2].shader, ["aurora"])

    def test_invalid_id_diagnostic_is_bounded(self):
        self.index.write_text(json.dumps({**self.catalog, "shaders": ["a" * 10_000]}), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, r"index\.json: shaders\[0\].*\.\.\.") as caught:
            self.run_build()
        self.assertLess(len(str(caught.exception)), 200)

    def test_duplicate_key_diagnostic_is_bounded(self):
        valid_id = "x" * 100
        self.index.write_text(f'{{"{valid_id}": 0, "{valid_id}": 1}}', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, f"duplicate key '{valid_id}'"):
            self.run_build()

        key = "x" * 10_000
        self.index.write_text(f'{{"{key}": 0, "{key}": 1}}', encoding="utf-8")
        with self.assertRaisesRegex(ValueError, r"index\.json: duplicate key .*\.{3}") as caught:
            self.run_build()
        self.assertLess(len(str(caught.exception)), 200)

    def test_failed_backup_cleanup_warns_and_keeps_the_new_site(self):
        previous_page = self.site / "index.html"
        self.site.mkdir(parents=True)
        previous_page.write_text("previous gallery", encoding="utf-8")
        original_rmtree = shutil.rmtree

        def rmtree(path, *args, **kwargs):
            if Path(path).name.startswith(".gallery-backup-"):
                raise OSError("backup cleanup blocked")
            return original_rmtree(path, *args, **kwargs)

        with mock.patch.object(shutil, "rmtree", rmtree):
            self.run_build()

        backup, = self.site.parent.glob(".gallery-backup-*")
        self.assertEqual((backup / "index.html").read_text(encoding="utf-8"), "previous gallery")
        self.assertIn('id="aurora"', previous_page.read_text(encoding="utf-8"))
        summary = self.summary.read_text(encoding="utf-8")
        self.assertIn(f"Could not remove previous gallery backup at {backup}: backup cleanup blocked", summary)
        self.assertNotIn("Gallery build failed", summary)

    def test_failed_site_install_restores_or_retains_the_previous_site(self):
        original_replace = Path.replace
        for fail_restore in (False, True):
            with self.subTest(fail_restore=fail_restore):
                previous_page = self.site / "index.html"
                previous_page.parent.mkdir(parents=True, exist_ok=True)
                previous_page.write_text("previous gallery", encoding="utf-8")

                def replace(path, target):
                    if path.name == "site" and target == self.site:
                        raise OSError("install blocked")
                    if fail_restore and path.name.startswith(".gallery-backup-"):
                        raise OSError("restore blocked")
                    return original_replace(path, target)

                with mock.patch.object(Path, "replace", replace):
                    with self.assertRaisesRegex(OSError, "install blocked") as caught:
                        self.run_build()

                backups = list(self.site.parent.glob(".gallery-backup-*"))
                if fail_restore:
                    backup, = backups
                    self.assertFalse(self.site.exists())
                    self.assertIn(str(backup), str(caught.exception))
                    self.assertIn("restore blocked", str(caught.exception))
                    self.assertEqual((backup / "index.html").read_text(encoding="utf-8"), "previous gallery")
                else:
                    self.assertFalse(backups)
                    self.assertEqual(previous_page.read_text(encoding="utf-8"), "previous gallery")
                self.assertIn("Gallery build failed", self.summary.read_text(encoding="utf-8"))
                self.summary.unlink()

    def test_symlink_loop_writes_a_failure_summary(self):
        artifact = self.root / "loop.pyz"
        artifact.symlink_to(artifact.name)

        with self.assertRaises(OSError):
            self.run_build(checker_artifact=artifact)

        self.assertIn("Gallery build failed", self.summary.read_text(encoding="utf-8"))

    def test_early_failure_writes_an_incomplete_check_summary(self):
        self.index.write_text("{", encoding="utf-8")

        with self.assertRaisesRegex(ValueError, r"index\.json:"):
            self.run_build()

        content = self.summary.read_text(encoding="utf-8")
        self.assertIn("Gallery build failed. The preview check was incomplete.", content)
        self.assertNotIn("No gallery warnings.", content)

    def test_late_failure_keeps_collected_warnings_in_summary(self):
        (self.gallery / "style.css").unlink()

        with self.assertRaisesRegex(FileNotFoundError, r"gallery/style\.css"):
            self.run_build()

        content = self.summary.read_text(encoding="utf-8")
        self.assertIn("Gallery build failed. The preview check was incomplete.", content)
        self.assertIn("unknown indexed shaders: unlisted", content)


class NativeCommandOutputTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.scratch = Path(scratch.name)

    def run_command(self, script, *args, stdout):
        with contextlib.redirect_stdout(stdout):
            GALLERY["run_render_command"]([sys.executable, "-I", "-c", script, *map(str, args)], self.scratch)

    def test_stdout_forwarding_leaves_host_signal_settings_alone(self):
        def host_handler(signum, frame):
            pass

        self.addCleanup(signal.signal, signal.SIGUSR1, signal.signal(signal.SIGUSR1, host_handler))
        signal.siginterrupt(signal.SIGUSR1, False)
        with io.TextIOWrapper(io.BytesIO(), encoding="utf-8") as stdout, contextlib.ExitStack() as stack:
            calls = [
                stack.enter_context(mock.patch.object(signal, name, wraps=getattr(signal, name)))
                for name in ("getsignal", "signal", "siginterrupt", "pthread_sigmask")
            ]
            with contextlib.redirect_stdout(stdout):
                GALLERY["write_render_stdout"]("Starting\n", flush=True)
            self.run_command("print('Validated')", stdout=stdout)

            self.assertEqual(stdout.buffer.getvalue(), b"Starting\nValidated\n")
            for call in calls:
                call.assert_not_called()
        self.assertIs(signal.getsignal(signal.SIGUSR1), host_handler)

    def test_nested_stdout_forwarding_preserves_the_host_handler(self):
        delivered = []

        def host_handler(signum, frame):
            delivered.append(signum)

        class SignalingStdout(io.StringIO):
            def write(self, text):
                signal.raise_signal(signal.SIGUSR1)
                return super().write(text)

        inner = SignalingStdout()

        def write_to_inner(text):
            with contextlib.redirect_stdout(inner):
                GALLERY["write_render_stdout"](text)
            return len(text)

        self.addCleanup(signal.signal, signal.SIGUSR1, signal.signal(signal.SIGUSR1, host_handler))
        with contextlib.redirect_stdout(SimpleNamespace(write=write_to_inner)):
            GALLERY["write_render_stdout"]("Nested status\n")

        self.assertEqual(inner.getvalue(), "Nested status\n")
        self.assertEqual(delivered, [signal.SIGUSR1])
        self.assertIs(signal.getsignal(signal.SIGUSR1), host_handler)

    def test_stdout_forwarding_preserves_a_replacement_installed_by_a_handler(self):
        delivered = []

        def original(signum, frame):
            delivered.append("original")

        def replacement(signum, frame):
            delivered.append("replacement")

        def replace(signum, frame):
            signal.signal(signal.SIGUSR2, replacement)

        def write(text):
            signal.raise_signal(signal.SIGUSR1)
            signal.raise_signal(signal.SIGUSR2)
            return len(text)

        self.addCleanup(signal.signal, signal.SIGUSR1, signal.signal(signal.SIGUSR1, replace))
        self.addCleanup(signal.signal, signal.SIGUSR2, signal.signal(signal.SIGUSR2, original))
        with contextlib.redirect_stdout(SimpleNamespace(write=write)):
            GALLERY["write_render_stdout"]("Status\n")

        self.assertEqual(delivered, ["replacement"])
        self.assertIs(signal.getsignal(signal.SIGUSR2), replacement)

    def test_a_background_process_holding_stdout_does_not_delay_render(self):
        holder_pid = self.scratch / "holder.pid"
        script = (
            "import subprocess, sys\n"
            "holder = subprocess.Popen([sys.executable, '-I', '-c', 'import time; time.sleep(30)'])\n"
            "with open(sys.argv[1], 'w') as pid:\n"
            "    pid.write(str(holder.pid))\n"
            "print('done')\n"
        )

        def stop_holder():
            with contextlib.suppress(OSError, ValueError):
                os.kill(int(holder_pid.read_text()), signal.SIGKILL)

        self.addCleanup(stop_holder)
        stdout = io.TextIOWrapper(io.BytesIO(), write_through=True)
        started = time.monotonic()
        self.run_command(script, holder_pid, stdout=stdout)

        # A pipe would keep render waiting until the holder exits.
        self.assertLess(time.monotonic() - started, 10)
        self.assertEqual(stdout.buffer.getvalue(), b"done\n")
        self.assertEqual(list(self.scratch.iterdir()), [holder_pid])

    def test_background_writes_during_forwarding_preserve_the_snapshot(self):
        chunk_size = GALLERY["NATIVE_STDOUT_CHUNK_SIZE"]
        release = self.scratch / "release"
        wrote = self.scratch / "wrote"
        descendant = """
import os, sys, time
from pathlib import Path

release, wrote = map(Path, sys.argv[1:3])
deadline = time.monotonic() + 10
while not release.exists():
    # The test has finished, so stay quiet in later tests' output.
    if not release.parent.exists():
        raise SystemExit
    if time.monotonic() >= deadline:
        raise SystemExit('forwarding never started')
    time.sleep(0.01)
os.lseek(1, int(sys.argv[3]), os.SEEK_SET)
os.write(1, b'late diagnostics')
wrote.touch()
"""
        script = """
import subprocess, sys

chunk_size = int(sys.argv[1])
for letter in (b'A', b'B', b'C'):
    sys.stdout.buffer.write(letter * chunk_size)
sys.stdout.buffer.flush()
subprocess.Popen([sys.executable, '-I', '-c', *sys.argv[2:]])
"""

        class SynchronizedBuffer(io.BytesIO):
            def write(self, data):
                if self.tell() == 0:
                    release.touch()
                    deadline = time.monotonic() + 5
                    while not wrote.exists():
                        if time.monotonic() >= deadline:
                            raise AssertionError("background process did not write during forwarding")
                        time.sleep(0.01)
                return super().write(data)

        stdout = io.TextIOWrapper(SynchronizedBuffer())
        self.run_command(script, chunk_size, descendant, release, wrote, chunk_size, stdout=stdout)
        expected = b"".join(letter * chunk_size for letter in (b"A", b"B", b"C"))
        self.assertEqual(stdout.buffer.getvalue(), expected)

    def test_native_stdout_is_forwarded_unchanged(self):
        output = "Validated\n/Users/josé/frame.png\n".encode() + b"caf\xe9\n"
        script = "import sys\nsys.stdout.buffer.write(bytes.fromhex(sys.argv[1]))\n"
        # Native paths need not be valid in the stream's encoding.
        ascii_stdout = io.TextIOWrapper(io.BytesIO(), encoding="ascii")
        ascii_stdout.write("Using Holodeck shader tool\n")
        self.run_command(script, output.hex(), stdout=ascii_stdout)
        self.assertEqual(ascii_stdout.buffer.getvalue(), b"Using Holodeck shader tool\n" + output)

        # So does a subclass that keeps TextIOWrapper's write.
        class AsciiText(io.TextIOWrapper):
            pass

        subclass_stdout = AsciiText(io.BytesIO(), encoding="ascii")
        self.run_command(script, output.hex(), stdout=subclass_stdout)
        self.assertEqual(subclass_stdout.buffer.getvalue(), output)

        # A text-only stream gets decoded text.
        text_stdout = io.StringIO()
        self.run_command(script, output.hex(), stdout=text_stdout)
        self.assertEqual(text_stdout.getvalue(), "Validated\n/Users/josé/frame.png\ncaf�\n")

    def test_short_binary_writes_are_retried(self):
        class PartialCount(enum.IntEnum):
            ONE_BYTE = 1

        class ShortBuffer(io.BytesIO):
            def write(self, data):
                return super().write(data[:3])

        class EnumCountBuffer(io.BytesIO):
            def write(self, data):
                super().write(data[:1])
                return PartialCount.ONE_BYTE

        for buffer_type in (ShortBuffer, EnumCountBuffer):
            with self.subTest(buffer=buffer_type.__name__):
                stdout = io.TextIOWrapper(buffer_type())
                self.run_command("import sys\nsys.stdout.buffer.write(b'caf\\xe9 native output\\n')", stdout=stdout)
                self.assertEqual(stdout.buffer.getvalue(), b"caf\xe9 native output\n")

    def test_inherited_text_write_still_calls_the_wrapper_flush_after_forwarding(self):
        snapshots = []

        class CapturedText(io.TextIOWrapper):
            def flush(self):
                super().flush()
                snapshots.append(self.buffer.getvalue())

        stdout = CapturedText(io.BytesIO(), encoding="ascii")
        self.run_command("print('Validated 68')", stdout=stdout)
        self.assertEqual(snapshots, [b"", b"Validated 68\n"])

    def test_native_output_uses_a_tee_wrapper_write(self):
        primary = io.TextIOWrapper(io.BytesIO(), encoding="utf-8")
        mirror = io.StringIO()
        self.run_command("print('native output')", stdout=TeeStdout(primary, mirror))
        self.assertEqual(primary.buffer.getvalue(), b"native output\n")
        self.assertEqual(mirror.getvalue(), "native output\n")

    def test_text_forwarding_escapes_characters_the_stream_cannot_encode(self):
        script = "import sys\nsys.stdout.buffer.write(bytes.fromhex(sys.argv[1]))\n"
        for encoding, output, expected in (
            ("ascii", "/Users/josé/frame.png\nValidated 68\n", "/Users/jos\\xe9/frame.png\nValidated 68\n"),
            ("cp932", "/Users/\u301c\U0001f680/frame.png\nValidated 68\n",
             "/Users/\u301c\\U0001f680/frame.png\nValidated 68\n"),
        ):
            with self.subTest(encoding=encoding):
                primary = io.TextIOWrapper(io.BytesIO(), encoding=encoding)
                mirror = io.StringIO()
                self.run_command(script, output.encode().hex(), stdout=TeeStdout(primary, mirror))
                self.assertEqual(primary.buffer.getvalue(), expected.encode(encoding))
                self.assertEqual(mirror.getvalue(), expected)

    def test_buffer_writes_receive_bytes(self):
        class DecodingBuffer(io.BytesIO):
            def __init__(self):
                super().__init__()
                self.lines = []

            def write(self, data):
                self.lines.append(data.decode())
                return super().write(data)

        stdout = io.TextIOWrapper(DecodingBuffer())
        self.run_command("print('Validated 68')", stdout=stdout)
        self.assertEqual(stdout.buffer.lines, ["Validated 68\n"])

    def test_buffer_writes_that_do_not_return_a_count_are_complete(self):
        # TextIOWrapper ignores what its buffer's write returns, and custom buffers often return None.
        class NoneBuffer(io.BytesIO):
            def write(self, data):
                super().write(data)

        class SelfBuffer(io.BytesIO):
            def write(self, data):
                super().write(data)
                return self

        chunk_size = GALLERY["NATIVE_STDOUT_CHUNK_SIZE"]
        script = "import sys\nsys.stdout.buffer.write(b'A' * (3 * int(sys.argv[1])) + b'Validated\\n')"
        for buffer_type in (NoneBuffer, SelfBuffer):
            with self.subTest(buffer=buffer_type.__name__):
                stdout = io.TextIOWrapper(buffer_type())
                self.run_command(script, chunk_size, stdout=stdout)
                self.assertEqual(stdout.buffer.getvalue(), b"A" * (3 * chunk_size) + b"Validated\n")

    def test_a_full_non_blocking_raw_stdout_stops_forwarding(self):
        reader, writer = os.pipe()
        self.addCleanup(os.close, reader)
        os.set_blocking(writer, False)
        with os.fdopen(writer, "wb", buffering=0) as raw:
            while raw.write(b"x" * 65536) is not None:
                pass
            # A raw file returns None when a non-blocking descriptor would block, so nothing was written.
            self.assertFalse(GALLERY["write_binary_stdout"](raw, b"native output"))

    def test_a_raw_stdout_adapter_stops_at_the_first_would_block(self):
        reader, writer = os.pipe()
        self.addCleanup(os.close, reader)
        os.set_blocking(writer, False)
        attempts = []

        class RawAdapter(io.RawIOBase):
            def writable(self):
                return True

            def write(self, data):
                result = raw.write(data)
                attempts.append((data[:1], result))
                if result is None:
                    # Make room for the next chunk so the test detects accidental retries.
                    os.read(reader, 65536)
                return result

        with os.fdopen(writer, "wb", buffering=0) as raw:
            for proxied in (False, True):
                with self.subTest(proxied=proxied):
                    attempts.clear()
                    while raw.write(b"x" * 65536) is not None:
                        pass
                    adapter = RawAdapter()
                    buffer = weakref.proxy(adapter) if proxied else adapter
                    with io.TextIOWrapper(buffer) as stdout:
                        chunk_size = GALLERY["NATIVE_STDOUT_CHUNK_SIZE"]
                        script = "import os, sys\nos.write(1, b'A' * int(sys.argv[1]) + b'B')"
                        self.run_command(script, chunk_size, stdout=stdout)
                    self.assertEqual(attempts, [(b"A", None)])

    def test_binary_forwarding_reads_only_real_types(self):
        class MockCount(io.BytesIO):
            def write(self, data):
                io.BytesIO.write(self, data)
                # A test double can claim to be an int.
                return mock.Mock(spec=int)

        class DisguisedBuffer(io.BytesIO):
            type_error = RuntimeError("stream type is unavailable")

            @property
            def __class__(self):
                raise self.type_error

            def write(self, data):
                io.BytesIO.write(self, data)

        for buffer_type in (MockCount, DisguisedBuffer):
            with self.subTest(buffer=buffer_type.__name__):
                buffer = buffer_type()
                self.assertTrue(GALLERY["write_binary_stdout"](buffer, b"native output"))
                self.assertEqual(buffer.getvalue(), b"native output")

        # Behind a weak reference proxy, the type check reaches the target. An ordinary failed lookup stops
        # forwarding. Any other exception propagates, as it does from a write.
        for type_error, stops in ((TypeError("stream type is unavailable"), True), (DisguisedBuffer.type_error, False)):
            with self.subTest(proxied=type(type_error).__name__):
                buffer = DisguisedBuffer()
                buffer.type_error = type_error
                if stops:
                    self.assertFalse(GALLERY["write_binary_stdout"](weakref.proxy(buffer), b"native output"))
                else:
                    with self.assertRaises(RuntimeError):
                        GALLERY["write_binary_stdout"](weakref.proxy(buffer), b"native output")
                self.assertEqual(buffer.getvalue(), b"native output")

    def test_a_signal_handler_during_the_proxy_type_check(self):
        class SignalingBuffer(io.BytesIO):
            @property
            def __class__(self):
                signal.raise_signal(signal.SIGALRM)
                return io.BytesIO

            def write(self, data):
                io.BytesIO.write(self, data)

        for error, propagates in (
            (TimeoutError("host deadline elapsed"), True),
            (RuntimeError("host handler failed"), True),
            (OSError("output interrupted"), False),
        ):
            with self.subTest(error=type(error).__name__), contextlib.ExitStack() as cleanup:
                def handler(signum, frame, error=error):
                    raise error

                cleanup.callback(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, handler))
                buffer = SignalingBuffer()
                if propagates:
                    with self.assertRaises(type(error)):
                        GALLERY["write_binary_stdout"](weakref.proxy(buffer), b"native output")
                else:
                    self.assertFalse(GALLERY["write_binary_stdout"](weakref.proxy(buffer), b"native output"))
                self.assertEqual(buffer.getvalue(), b"native output")

    def test_text_forwarding_checks_the_real_stream_type(self):
        script = "import sys\nsys.stdout.buffer.write(b'Validated\\xff\\n')\n"
        expected = "Validated\ufffd\n"

        class DisguisedText(io.StringIO):
            @property
            def __class__(self):
                return io.TextIOWrapper

        # Neither stream can bind TextIOWrapper's own methods, so both receive text through write().
        wrapper = io.TextIOWrapper(io.BytesIO(), encoding="utf-8")
        self.run_command(script, stdout=weakref.proxy(wrapper))
        self.assertEqual(wrapper.buffer.getvalue(), expected.encode("utf-8"))

        disguised = DisguisedText()
        self.run_command(script, stdout=disguised)
        self.assertEqual(disguised.getvalue(), expected)

    def test_a_failed_read_of_native_output_skips_the_rest(self):
        chunk_size = GALLERY["NATIVE_STDOUT_CHUNK_SIZE"]
        script = "import sys\nsys.stdout.buffer.write(b'A' * int(sys.argv[1]) + b'B' * int(sys.argv[1]))"
        original_pread = os.pread

        def pread(descriptor, length, offset):
            if offset > 0:
                raise OSError(errno.EIO, os.strerror(errno.EIO))
            return original_pread(descriptor, length, offset)

        stdout = io.TextIOWrapper(io.BytesIO())
        with mock.patch.object(os, "pread", pread):
            self.run_command(script, chunk_size, stdout=stdout)
        self.assertEqual(stdout.buffer.getvalue(), b"A" * chunk_size)
        self.assertEqual(list(self.scratch.iterdir()), [])

    def test_a_host_deadline_while_reading_native_output_propagates(self):
        def expire(signum, frame):
            raise TimeoutError("host deadline elapsed")

        original_pread = os.pread

        def pread(descriptor, length, offset):
            signal.raise_signal(signal.SIGALRM)
            return original_pread(descriptor, length, offset)

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, expire))
        stdout = io.TextIOWrapper(io.BytesIO())
        with mock.patch.object(os, "pread", pread), self.assertRaisesRegex(TimeoutError, "host deadline elapsed"):
            self.run_command("print('Validated 68')", stdout=stdout)
        self.assertEqual(stdout.buffer.getvalue(), b"")
        self.assertEqual(list(self.scratch.iterdir()), [])

    def test_a_socket_timeout_propagates_only_when_raised_directly(self):
        # Before Python 3.10, socket.timeout is an OSError subclass but not a TimeoutError.
        def time_out():
            raise socket.timeout("stdout write timed out")

        def wrap_timeout():
            try:
                time_out()
            except socket.timeout as error:
                raise BrokenPipeError("stream write failed") from error

        with self.assertRaises(socket.timeout):
            GALLERY["try_forwarding_call"](time_out)
        # A stream that converts the timeout into another error has failed like any other stream.
        self.assertEqual(GALLERY["try_forwarding_call"](wrap_timeout), (False, None))

    def test_wrapping_a_timeout_in_a_worker_generator_keeps_it_best_effort(self):
        def forward():
            try:
                raise TimeoutError("worker deadline")
            except TimeoutError as error:
                raise BrokenPipeError("worker couldn't forward output") from error
            yield

        def worker(failures):
            try:
                next(forward())
            except BrokenPipeError as error:
                failures.append(error)

        def collector(failures):
            # A generator that catches the failure heads its traceback, with no caller link.
            try:
                next(forward())
            except BrokenPipeError as error:
                failures.append(error)
            yield

        for name, target in (("function", worker), ("generator", lambda failures: next(collector(failures)))):
            with self.subTest(catcher=name):
                failures = []
                thread = threading.Thread(target=target, args=(failures,))
                thread.start()
                thread.join()
                failure, = failures

                def write():
                    raise failure

                self.assertEqual(GALLERY["try_forwarding_call"](write), (False, None))

    def test_wrapping_a_timeout_in_a_worker_coroutine_keeps_it_best_effort(self):
        loop = asyncio.new_event_loop()
        thread = threading.Thread(target=loop.run_forever)
        thread.start()

        def stop_loop():
            loop.call_soon_threadsafe(loop.stop)
            thread.join()
            loop.close()

        self.addCleanup(stop_loop)

        async def send():
            try:
                raise TimeoutError("worker deadline")
            except TimeoutError as error:
                raise BrokenPipeError("worker couldn't forward output") from error

        def write():
            # The future raises the worker's failure again in this thread.
            return asyncio.run_coroutine_threadsafe(send(), loop).result()

        self.assertEqual(GALLERY["try_forwarding_call"](write), (False, None))

    def test_a_timeout_a_generator_kept_from_an_earlier_write_is_best_effort(self):
        def writer():
            # A generator reuses one frame for every write, so the saved timeout shares it.
            last = None
            while True:
                yield
                if last is None:
                    try:
                        raise TimeoutError("earlier deadline")
                    except TimeoutError as error:
                        last = error
                    continue
                raise BrokenPipeError("stdout is closed") from last

        stream = writer()
        next(stream)
        self.assertEqual(GALLERY["try_forwarding_call"](stream.send, "first"), (True, None))
        self.assertEqual(GALLERY["try_forwarding_call"](stream.send, "second"), (False, None))

    def test_text_forwarding_decodes_across_chunks_and_at_eof(self):
        chunk_size = GALLERY["NATIVE_STDOUT_CHUNK_SIZE"]
        output = b"a" * (chunk_size - 1) + "é".encode() + b"b" * chunk_size + b"\xf0\x9f"
        fixture = self.scratch / "native-output"
        fixture.write_bytes(output)
        writes = []
        stdout = SimpleNamespace(write=writes.append, flush=lambda: None)
        script = "from pathlib import Path\nimport sys\nsys.stdout.buffer.write(Path(sys.argv[1]).read_bytes())"
        self.run_command(script, fixture, stdout=stdout)
        self.assertGreater(len(writes), 1)
        self.assertLessEqual(max(map(len, writes)), chunk_size + 1)
        self.assertEqual("".join(writes), output.decode("utf-8", errors="replace"))

    def test_empty_native_output_does_not_write_or_flush(self):
        stdout = mock.Mock(spec=io.StringIO)
        self.run_command("pass", stdout=stdout)
        stdout.write.assert_not_called()
        stdout.flush.assert_not_called()

    def test_failed_command_forwards_its_output_before_raising(self):
        stdout = io.StringIO()
        with self.assertRaises(subprocess.CalledProcessError) as caught:
            self.run_command("print('partial summary')\nraise SystemExit(3)\n", stdout=stdout)
        self.assertEqual(caught.exception.returncode, 3)
        self.assertEqual(stdout.getvalue(), "partial summary\n")
        self.assertEqual(list(self.scratch.iterdir()), [])


class RenderRecoveryTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        gallery = self.root / "gallery"
        (gallery / "previews").mkdir(parents=True)
        (gallery / "preview-times.json").write_text("{}", encoding="utf-8")
        self.manifest = gallery / "preview-provenance.json"
        self.lock = gallery / ".render.lock"
        self.lock.touch()
        self.manifest.write_text("{", encoding="utf-8")
        self.preview = gallery / "previews/aurora.webp"
        self.preview.write_bytes(b"old still")
        self.index = {"shaders": ["aurora", "waves"]}
        self.render = GALLERY["render"]
        # Render restores the original handlers on every exit.
        stop_signals = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
        handlers = [signal.getsignal(signum) for signum in stop_signals]
        self.addCleanup(lambda: self.assertEqual([signal.getsignal(signum) for signum in stop_signals], handlers))
        signal_mask = signal.pthread_sigmask(signal.SIG_BLOCK, [])
        self.addCleanup(lambda: self.assertEqual(signal.pthread_sigmask(signal.SIG_BLOCK, []), signal_mask))

    def run_render(
        self, selected=None, *, omit_source=False, during_native=None, stdout=None, stderr=None, native_output=b"",
    ):
        def fake_run(command, *, stdout):
            # A file, unlike a pipe, lets run() wait for the child itself, with Python's grace
            # period after Ctrl-C, rather than for every process that inherits its stdout.
            self.assertIsNot(stdout, subprocess.PIPE)
            self.assertTrue(stat.S_ISREG(os.fstat(stdout.fileno()).st_mode))
            if during_native is not None:
                during_native()
            if command[1:3] == ["library", "validate"]:
                os.write(stdout.fileno(), native_output)
            if command[1:3] == ["library", "render"]:
                output = Path(command[command.index("--output-dir") + 1])
                output.mkdir()
                (output / "frame.png").write_bytes(b"rendered frame")
                if not omit_source:
                    (output / "source.metal").write_bytes(b"rendered Metal source")
            if command[0] == "/test/cwebp":
                Path(command[-1]).write_bytes(b"encoded still")
            return subprocess.CompletedProcess(command, 0)

        self.native = mock.Mock(side_effect=fake_run)
        if stdout is None:
            stdout = io.StringIO()
        self.stdout = stdout
        if stderr is None:
            stderr = io.StringIO()
        with mock.patch.object(GALLERY["shutil"], "which", side_effect=lambda name: f"/test/{name}"):
            with mock.patch.object(GALLERY["subprocess"], "run", self.native):
                with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
                    self.render(self.root, self.index, SimpleNamespace(shader=selected))

    @contextlib.contextmanager
    def simulate_link_outputs(self, *paths):
        original_stat = os.stat
        original_open = os.open
        names = {path.name for path in paths}

        def stat_entry(path, *, dir_fd=None, follow_symlinks=True):
            if dir_fd is not None and path in names:
                self.assertFalse(follow_symlinks)
                return SimpleNamespace(st_mode=stat.S_IFLNK)
            return original_stat(path, dir_fd=dir_fd, follow_symlinks=follow_symlinks)

        def open_entry(path, flags, *args, **kwargs):
            self.assertNotIn(path, names)
            return original_open(path, flags, *args, **kwargs)

        with mock.patch.object(os, "stat", side_effect=stat_entry), mock.patch.object(os, "open", side_effect=open_entry):
            yield

    def reset_render_outputs(self):
        """Restore setUp's corrupt provenance and old still, so each render has to rebuild them."""
        for still in self.preview.parent.glob("*.webp"):
            still.unlink()
        self.manifest.write_text("{", encoding="utf-8")
        self.preview.write_bytes(b"old still")

    def assert_cancelled_before_native(self, original):
        self.native.assert_not_called()
        self.assertEqual(self.gallery_snapshot(), original)
        self.assertFalse(self.temporary_outputs())

    def assert_provenance_rebuilt(self):
        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(set(manifest), set(self.index["shaders"]))
        self.assertFalse(list(self.manifest.parent.glob(f".{self.manifest.name}.*.tmp")))
        for shader_id, record in manifest.items():
            preview = self.preview.with_name(f"{shader_id}.webp")
            self.assertEqual(preview.read_bytes(), b"encoded still")
            self.assertEqual(record["previewSha256"], GALLERY["file_hash"](preview))
            self.assertEqual(record["timeSeconds"], GALLERY["DEFAULT_TIME"])

    def test_full_render_rebuilds_corrupt_provenance(self):
        self.run_render()
        self.assert_provenance_rebuilt()

    def test_explicit_full_selection_rebuilds_corrupt_provenance(self):
        self.run_render(["waves", "aurora"])
        self.assert_provenance_rebuilt()

    def test_partial_render_leaves_corrupt_provenance_intact(self):
        with self.assertRaisesRegex(ValueError, "Omit --shader or list every indexed ID"):
            self.run_render(["aurora"])
        self.assertEqual(self.preview.read_bytes(), b"old still")
        self.assertEqual(self.manifest.read_text(encoding="utf-8"), "{")

    def test_full_render_replaces_link_entries_through_the_verified_directories(self):
        self.preview.write_bytes(b"encoded still")
        destination_dirs = {
            self.preview.name: self.preview.parent.stat().st_ino,
            self.manifest.name: self.manifest.parent.stat().st_ino,
        }
        original_replace = os.replace
        replaced = set()

        def replace(source, name, *, src_dir_fd, dst_dir_fd):
            if name in destination_dirs:
                self.assertEqual(os.fstat(dst_dir_fd).st_ino, destination_dirs[name])
                replaced.add(name)
            if name == self.manifest.name:
                self.assertEqual(src_dir_fd, dst_dir_fd)
                self.assertEqual(Path(source), Path(Path(source).name))
            return original_replace(source, name, src_dir_fd=src_dir_fd, dst_dir_fd=dst_dir_fd)

        with self.simulate_link_outputs(self.preview, self.manifest):
            with mock.patch.object(os, "replace", side_effect=replace):
                self.run_render(["waves", "aurora"])

        self.assertEqual(replaced, set(destination_dirs))
        self.assert_provenance_rebuilt()

    def test_partial_render_rejects_a_provenance_link_before_native_work(self):
        with self.simulate_link_outputs(self.manifest):
            with self.assertRaisesRegex(ValueError, r"gallery/preview-provenance\.json: .*Omit --shader"):
                self.run_render(["aurora"])

        self.native.assert_not_called()
        self.assertEqual(self.preview.read_bytes(), b"old still")

    def temporary_outputs(self):
        return list((self.root / "gallery").glob("**/.*.tmp"))

    def test_unwritable_gallery_stops_render_before_native_work(self):
        original_provenance = self.manifest.read_bytes()
        gallery_info = self.manifest.parent.stat()
        original_open = os.open

        def open_entry(path, flags, *args, **kwargs):
            if str(path).startswith(".shader-gallery."):
                self.assertTrue(flags & os.O_CREAT)
                self.assertTrue(flags & os.O_EXCL)
                self.assertTrue(flags & os.O_NOFOLLOW)
                self.assertTrue(os.path.samestat(os.fstat(kwargs["dir_fd"]), gallery_info))
                raise PermissionError(errno.EACCES, "Permission denied", path)
            return original_open(path, flags, *args, **kwargs)

        with mock.patch.object(os, "open", side_effect=open_entry):
            with self.assertRaises(PermissionError) as caught:
                self.run_render()

        self.assertEqual(caught.exception.errno, errno.EACCES)
        self.assertIn("cannot create files in gallery/", str(caught.exception))
        self.native.assert_not_called()
        self.assertEqual(self.preview.read_bytes(), b"old still")
        self.assertEqual(self.manifest.read_bytes(), original_provenance)
        self.assertFalse(self.temporary_outputs())

    @contextlib.contextmanager
    def restrict_previews(self, *, allow_new_entries=False):
        """Deny every change in gallery/previews/, as a read-only filesystem does.

        With allow_new_entries, deny only removing, renaming, or replacing an existing entry,
        as an append-only or sticky directory, or one whose ACL denies deletion, does.
        """
        preview_info = self.preview.parent.stat()
        code = errno.EPERM if allow_new_entries else errno.EROFS
        names = ("open", "replace", "rename", "unlink", "remove", "rmdir", "link", "symlink",
                 "mkdir", "utime", "chmod", "access")
        original = {name: getattr(os, name) for name in names}
        original_stat = os.stat
        writes = os.O_WRONLY | os.O_RDWR | os.O_CREAT | os.O_TRUNC | os.O_APPEND

        def in_previews(path, dir_fd=None):
            if isinstance(path, int):
                return False
            try:
                if dir_fd is None:
                    parent = original_stat(os.path.dirname(os.path.abspath(path)))
                else:
                    parent = os.fstat(dir_fd)
            except OSError:
                return False
            return os.path.samestat(parent, preview_info)

        def exists(path, dir_fd):
            try:
                original_stat(path, dir_fd=dir_fd, follow_symlinks=False)
            except FileNotFoundError:
                return False
            return True

        def deny(path):
            raise OSError(code, os.strerror(code), path)

        def check_open(path, flags, *args, dir_fd=None, **kwargs):
            if not allow_new_entries and flags & writes and in_previews(path, dir_fd):
                deny(path)

        def check_move(source, destination, *, src_dir_fd=None, dst_dir_fd=None):
            if in_previews(source, src_dir_fd):
                deny(source)
            if in_previews(destination, dst_dir_fd) and (
                not allow_new_entries or exists(destination, dst_dir_fd)
            ):
                deny(destination)

        def check_removal(path, *, dir_fd=None):
            if in_previews(path, dir_fd):
                deny(path)

        def check_link(source, destination, *, dst_dir_fd=None, **kwargs):
            if not allow_new_entries and in_previews(destination, dst_dir_fd):
                deny(destination)

        def check_symlink(source, destination, *args, dir_fd=None):
            if not allow_new_entries and in_previews(destination, dir_fd):
                deny(destination)

        def check_change(path, *args, dir_fd=None, **kwargs):
            if not allow_new_entries and in_previews(path, dir_fd):
                deny(path)

        def guard(name, check):
            def guarded(*args, **kwargs):
                check(*args, **kwargs)
                return original[name](*args, **kwargs)
            return guarded

        def access(path, mode, *, dir_fd=None, **kwargs):
            if not allow_new_entries and mode & os.W_OK:
                try:
                    is_directory = os.path.samestat(original_stat(path, dir_fd=dir_fd), preview_info)
                except OSError:
                    is_directory = False
                if is_directory or in_previews(path, dir_fd):
                    return False
            return original["access"](path, mode, dir_fd=dir_fd, **kwargs)

        checks = {
            "open": check_open, "replace": check_move, "rename": check_move,
            "unlink": check_removal, "remove": check_removal, "rmdir": check_removal,
            "link": check_link, "symlink": check_symlink,
            "mkdir": check_change, "utime": check_change, "chmod": check_change,
        }
        with contextlib.ExitStack() as patches:
            for name, check in checks.items():
                patches.enter_context(mock.patch.object(os, name, guard(name, check)))
            patches.enter_context(mock.patch.object(os, "access", access))
            yield

    def test_identical_still_can_refresh_provenance_in_read_only_previews(self):
        self.manifest.write_text("{}", encoding="utf-8")
        self.preview.write_bytes(b"encoded still")
        original_still = self.preview.stat()
        warnings = []
        warnings_before_native = []

        with self.restrict_previews():
            with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                self.run_render(["aurora"], during_native=lambda: warnings_before_native.append(list(warnings)))

        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(manifest["aurora"]["previewSha256"], GALLERY["file_hash"](self.preview))
        self.assertEqual(self.preview.read_bytes(), b"encoded still")
        self.assertTrue(os.path.samestat(self.preview.stat(), original_still))
        self.assertEqual(self.preview.stat().st_mtime_ns, original_still.st_mtime_ns)
        self.assertFalse(self.temporary_outputs())
        self.assertTrue(any(
            message.startswith("gallery/previews/ is not writable") for message in warnings_before_native[0]
        ), warnings)

    def test_render_can_add_a_still_where_deletion_is_denied(self):
        self.manifest.write_text("{}", encoding="utf-8")

        with self.restrict_previews(allow_new_entries=True):
            self.run_render(["waves"])

        new_still = self.preview.with_name("waves.webp")
        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(new_still.read_bytes(), b"encoded still")
        self.assertEqual(manifest["waves"]["previewSha256"], GALLERY["file_hash"](new_still))
        self.assertEqual(self.preview.read_bytes(), b"old still")
        self.assertFalse(self.temporary_outputs())

    def test_denied_still_install_names_the_preview_and_preserves_provenance(self):
        self.manifest.write_text("{}", encoding="utf-8")
        original_provenance = self.manifest.read_bytes()

        with self.restrict_previews():
            with self.assertRaisesRegex(OSError, r"gallery/previews/aurora\.webp: .*Read-only file system"):
                self.run_render(["aurora"])

        self.native.assert_called()
        self.assertEqual(self.preview.read_bytes(), b"old still")
        self.assertEqual(self.manifest.read_bytes(), original_provenance)
        self.assertFalse(self.temporary_outputs())

    def prepare_partial_install(self):
        # Aurora is new, waves fails to replace, nebula is identical, and starfield is pending.
        self.index = {"shaders": ["aurora", "waves", "nebula", "starfield"]}
        self.preview.unlink(missing_ok=True)
        records = {}
        for shader_id, content in (
            ("waves", b"old waves"), ("nebula", b"encoded still"), ("starfield", b"old starfield"),
        ):
            still = self.preview.with_name(f"{shader_id}.webp")
            still.write_bytes(content)
            records[shader_id] = {
                "previewSha256": GALLERY["file_hash"](still), "sourceSha256": "a" * 64, "timeSeconds": 1,
            }
        self.manifest.write_text(json.dumps(records), encoding="utf-8")
        return records

    def test_partial_install_records_installed_stills_in_provenance(self):
        records = self.prepare_partial_install()
        warnings = []

        with self.restrict_previews(allow_new_entries=True):
            with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                with self.assertRaisesRegex(OSError, r"gallery/previews/waves\.webp: .*Operation not permitted"):
                    self.run_render()

        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(set(manifest), set(self.index["shaders"]))
        for shader_id in ("aurora", "nebula"):
            still = self.preview.with_name(f"{shader_id}.webp")
            self.assertEqual(still.read_bytes(), b"encoded still")
            self.assertEqual(manifest[shader_id]["previewSha256"], GALLERY["file_hash"](still))
            self.assertEqual(manifest[shader_id]["timeSeconds"], GALLERY["DEFAULT_TIME"])
        for shader_id in ("waves", "starfield"):
            still = self.preview.with_name(f"{shader_id}.webp")
            self.assertEqual(manifest[shader_id], records[shader_id])
            self.assertEqual(GALLERY["file_hash"](still), records[shader_id]["previewSha256"])
        self.assertFalse(self.temporary_outputs())
        self.assertTrue(any(
            message.startswith("Recorded installed stills in gallery/preview-provenance.json: "
                               "gallery/previews/aurora.webp.")
            and "gallery/previews/waves.webp and later pending new or changed stills were preserved" in message
            for message in warnings
        ), warnings)

    def test_failed_partial_provenance_warns_and_keeps_previous_provenance(self):
        self.prepare_partial_install()
        original_provenance = self.manifest.read_bytes()
        original_replace = os.replace
        warnings = []

        def replace(source, destination, **kwargs):
            if destination == self.manifest.name:
                raise OSError(errno.EIO, "I/O error", destination)
            return original_replace(source, destination, **kwargs)

        with mock.patch.object(os, "replace", replace), self.restrict_previews(allow_new_entries=True):
            with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                with self.assertRaisesRegex(OSError, r"gallery/previews/waves\.webp: .*Operation not permitted"):
                    self.run_render()

        self.assertEqual(self.preview.read_bytes(), b"encoded still")
        self.assertEqual(self.manifest.read_bytes(), original_provenance)
        self.assertFalse(self.temporary_outputs())
        self.assertTrue(any(
            message.startswith("Installed gallery/previews/aurora.webp but could not record them in "
                               "gallery/preview-provenance.json: ")
            and "I/O error" in message
            for message in warnings
        ), warnings)

    def test_partial_recovery_can_use_space_from_the_obsolete_manifest(self):
        records = self.prepare_partial_install()
        original_open = os.open

        def open_with_manifest_quota(path, flags, *args, **kwargs):
            if flags & os.O_CREAT and str(path).startswith(f".{self.manifest.name}.") and self.temporary_outputs():
                raise OSError(errno.ENOSPC, "Space for only one temporary provenance file", path)
            return original_open(path, flags, *args, **kwargs)

        with mock.patch.object(os, "open", open_with_manifest_quota), self.restrict_previews(allow_new_entries=True):
            with self.assertRaisesRegex(OSError, r"gallery/previews/waves\.webp: .*Operation not permitted"):
                self.run_render()

        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(manifest["aurora"]["previewSha256"], GALLERY["file_hash"](self.preview))
        self.assertEqual(manifest["waves"], records["waves"])
        self.assertFalse(self.temporary_outputs())

    def test_overlapping_renders_preserve_disjoint_records(self):
        original_flock = fcntl.flock

        def flock_without_waiting(descriptor, operation):
            # A lock taken too early would deadlock when the second render runs in this callback.
            return original_flock(descriptor, operation | fcntl.LOCK_NB)

        for deny_replacement in (False, True):
            with self.subTest(deny_replacement=deny_replacement):
                records = self.prepare_partial_install()
                self.index["shaders"].append("kaleidoscope")
                disjoint = self.preview.with_name("kaleidoscope.webp")
                disjoint.unlink(missing_ok=True)
                separate_record = None

                def publish_disjoint_render():
                    nonlocal separate_record
                    if separate_record is None:
                        self.run_render(["kaleidoscope"])
                        separate_record = json.loads(self.manifest.read_text(encoding="utf-8"))["kaleidoscope"]

                with mock.patch.object(fcntl, "flock", flock_without_waiting):
                    if deny_replacement:
                        with self.restrict_previews(allow_new_entries=True):
                            with self.assertRaisesRegex(OSError, r"gallery/previews/waves\.webp: .*Operation not permitted"):
                                self.run_render(["aurora", "waves"], during_native=publish_disjoint_render)
                    else:
                        self.run_render(["aurora", "waves"], during_native=publish_disjoint_render)

                manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
                self.assertEqual(manifest["kaleidoscope"], separate_record)
                self.assertEqual(manifest["kaleidoscope"]["previewSha256"], GALLERY["file_hash"](disjoint))
                self.assertEqual(manifest["aurora"]["previewSha256"], GALLERY["file_hash"](self.preview))
                if deny_replacement:
                    self.assertEqual(manifest["waves"], records["waves"])
                else:
                    self.assertEqual(manifest["waves"]["timeSeconds"], GALLERY["DEFAULT_TIME"])
                self.assertFalse(self.temporary_outputs())

    LOCK_BUSY_EXIT = 75
    LOCK_PROBE = """
import errno, fcntl, sys
with open(sys.argv[1], "r+b") as lock:
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except OSError as error:
        if error.errno not in (errno.EWOULDBLOCK, errno.EAGAIN):
            raise
        sys.exit(int(sys.argv[2]))
"""
    # run_render replaces subprocess.run, so keep the real one for the probe.
    run_process = staticmethod(subprocess.run)

    def probe_lock(self):
        """Try to take the lock at gallery/.render.lock from another process, as a parallel render would."""
        return self.run_process(
            [sys.executable, "-I", "-B", "-c", self.LOCK_PROBE, str(self.lock), str(self.LOCK_BUSY_EXIT)],
            capture_output=True, timeout=10,
        )

    def test_render_holds_publication_lock_through_recovery_and_releases_on_error(self):
        self.prepare_partial_install()
        original_replace = os.replace
        checked = []

        def replace(source, destination, **kwargs):
            if destination in (self.preview.name, self.manifest.name):
                probe = self.probe_lock()
                self.assertEqual(probe.returncode, self.LOCK_BUSY_EXIT, probe.stderr)
                checked.append(destination)
            return original_replace(source, destination, **kwargs)

        with mock.patch.object(os, "replace", replace), self.restrict_previews(allow_new_entries=True):
            with self.assertRaisesRegex(OSError, r"gallery/previews/waves\.webp: .*Operation not permitted"):
                self.run_render()

        self.assertEqual(checked, [self.preview.name, self.manifest.name])
        probe = self.probe_lock()
        self.assertEqual(probe.returncode, 0, probe.stderr)

    PUBLISHER = """
from pathlib import Path
import runpy
import sys
from types import SimpleNamespace

root, tool, shader_id = sys.argv[1:]
gallery = runpy.run_path(tool)
render = gallery["render"]

def stage(root, shader_ids, preview_times, records, scratch):
    for shader in shader_ids:
        still = scratch / f"{shader}.webp"
        still.write_bytes(shader.encode("utf-8"))
        records[shader] = {
            "sourceSha256": "a" * 64,
            "previewSha256": gallery["file_hash"](still),
            "timeSeconds": 3,
        }

render.__globals__["stage_render"] = stage
if shader_id == "aurora":
    stage_provenance = gallery["stage_render_provenance"]

    def pause_after_staging(*args):
        manifest = stage_provenance(*args)
        print("Manifest staged", flush=True)
        if sys.stdin.readline().strip() != "publish":
            raise RuntimeError("Publication was not released")
        return manifest

    render.__globals__["stage_render_provenance"] = pause_after_staging

render(Path(root), {"shaders": ["aurora", "waves"]}, SimpleNamespace(shader=[shader_id]))
"""

    def git_environment(self):
        # A git hook exports variables such as GIT_DIR and GIT_INDEX_FILE that would redirect git to another repository.
        environment = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        return dict(environment, LC_ALL="C", GIT_CEILING_DIRECTORIES=str(self.root.parent))

    def test_git_cleanup_cannot_split_active_publication_locks(self):
        self.manifest.write_text("{}", encoding="utf-8")
        shutil.copyfile(ROOT / ".gitignore", self.root / ".gitignore")
        shutil.copyfile(ROOT / "gallery/.render.lock", self.lock)
        lock_info = self.lock.stat()
        git_environment = self.git_environment()
        for args in (["init", "-q"], ["-c", "core.excludesFile=/dev/null", "add", "--", "gallery/.render.lock"]):
            self.run_process(
                ["git", *args], cwd=self.root, env=git_environment, check=True, capture_output=True, timeout=10,
            )

        with contextlib.ExitStack() as processes:
            def start(shader_id):
                process = processes.enter_context(subprocess.Popen(
                    [sys.executable, "-I", "-B", "-c", self.PUBLISHER, str(self.root),
                     str(ROOT / "tools/shader_gallery.py"), shader_id],
                    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
                ))
                processes.callback(process.kill)
                return process

            first = start("aurora")
            self.assertTrue(select.select([first.stdout], [], [], 10)[0], "First render did not stage its manifest")
            self.assertEqual(first.stdout.readline().strip(), "Manifest staged")

            self.run_process(
                ["git", "clean", "-fx", "--", "gallery/.render.lock"],
                cwd=self.root, env=git_environment, check=True, capture_output=True, timeout=10,
            )
            self.assertTrue(os.path.samestat(self.lock.stat(), lock_info))

            second = start("waves")
            self.assertTrue(select.select([second.stdout], [], [], 10)[0], "Second render did not report waiting")
            self.assertEqual(
                second.stdout.readline().strip(),
                "Waiting for another gallery render to finish publishing (gallery/.render.lock)",
            )
            self.assertEqual(self.manifest.read_text(encoding="utf-8"), "{}")

            _, error = first.communicate("publish\n", timeout=10)
            self.assertEqual(first.returncode, 0, error)
            output, error = second.communicate(timeout=10)
            self.assertEqual(second.returncode, 0, error)
            self.assertNotIn("Waiting", output)

        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(set(manifest), set(self.index["shaders"]))
        for shader_id, record in manifest.items():
            preview = self.preview.with_name(f"{shader_id}.webp")
            self.assertEqual(preview.read_bytes(), shader_id.encode("utf-8"))
            self.assertEqual(record["previewSha256"], GALLERY["file_hash"](preview))
        self.assertFalse(self.temporary_outputs())

    def test_render_rejects_a_lock_file_changed_during_staging(self):
        for replaced in (False, True):
            with self.subTest(replaced=replaced):
                original = self.gallery_snapshot()
                changed = False

                def change_lock():
                    nonlocal changed
                    if not changed:
                        self.lock.unlink()
                        if replaced:
                            self.lock.touch()
                        changed = True

                try:
                    with self.assertRaises(OSError) as caught:
                        self.run_render(during_native=change_lock)

                    if replaced:
                        self.assertRegex(str(caught.exception), r"^gallery/\.render\.lock: lock file was replaced while")
                        self.assertNotIn(GALLERY["RENDER_LOCK_RESTORE_INSTRUCTIONS"], str(caught.exception))
                    else:
                        self.assertRegex(
                            str(caught.exception),
                            r"^gallery/\.render\.lock: lock file was removed\. Wait for all gallery renders to exit, "
                            r"restore it from the checkout, then render again$",
                        )
                        del original[self.lock]
                    self.assertEqual(self.gallery_snapshot(), original)
                finally:
                    self.lock.touch(exist_ok=True)

    def test_render_rejects_a_lock_file_changed_while_waiting(self):
        original_flock = fcntl.flock
        # The first wait confirms the lock before native work. The second waits to publish.
        for wait_to_change, replaced in ((1, False), (1, True), (2, False), (2, True)):
            with self.subTest(wait_to_change=wait_to_change, replaced=replaced):
                original = self.gallery_snapshot()
                waits = 0

                def flock(descriptor, operation):
                    nonlocal waits
                    if operation == fcntl.LOCK_EX | fcntl.LOCK_NB:
                        raise BlockingIOError(errno.EWOULDBLOCK, "Resource temporarily unavailable")
                    if operation == fcntl.LOCK_EX:
                        waits += 1
                        if waits == wait_to_change:
                            self.lock.unlink()
                            if replaced:
                                self.lock.touch()
                    return original_flock(descriptor, operation)

                try:
                    with mock.patch.object(fcntl, "flock", flock):
                        with self.assertRaises(OSError) as caught:
                            self.run_render()

                    change = "replaced" if replaced else "removed"
                    self.assertRegex(str(caught.exception), rf"^gallery/\.render\.lock: lock file was {change}")
                    if replaced:
                        self.assertNotIn(GALLERY["RENDER_LOCK_RESTORE_INSTRUCTIONS"], str(caught.exception))
                    else:
                        self.assertIn(GALLERY["RENDER_LOCK_RESTORE_INSTRUCTIONS"], str(caught.exception))
                    self.assertEqual(waits, wait_to_change)
                    if wait_to_change == 1:
                        self.native.assert_not_called()
                    else:
                        self.native.assert_called()
                    if not replaced:
                        del original[self.lock]
                    self.assertEqual(self.gallery_snapshot(), original)
                    self.assertFalse(self.temporary_outputs())
                finally:
                    self.lock.touch(exist_ok=True)

    WAIT_NOTICE = "Waiting for another gallery render to finish publishing (gallery/.render.lock)"

    def test_render_reports_waiting_for_another_publication(self):
        self.run_render()
        self.assertNotIn(self.WAIT_NOTICE, self.stdout.getvalue())

        original_flock = fcntl.flock
        nonblocking = fcntl.LOCK_EX | fcntl.LOCK_NB
        # Some filesystems report a held lock as EACCES rather than EWOULDBLOCK.
        for code in (errno.EWOULDBLOCK, errno.EACCES):
            with self.subTest(errno=errno.errorcode[code]):
                self.reset_render_outputs()
                attempts = []

                def flock(descriptor, operation):
                    attempts.append(operation)
                    if operation == nonblocking:
                        raise OSError(code, os.strerror(code))
                    return original_flock(descriptor, operation)

                with mock.patch.object(fcntl, "flock", flock):
                    self.run_render()

                # Render waits once before native work to confirm the lock works, and once to publish.
                self.assertEqual(self.stdout.getvalue().count(self.WAIT_NOTICE), 2)
                self.assertEqual(attempts, [nonblocking, fcntl.LOCK_EX, fcntl.LOCK_UN, nonblocking, fcntl.LOCK_EX])
                self.assert_provenance_rebuilt()

    def test_render_succeeds_when_status_output_cannot_be_written(self):
        original_flock = fcntl.flock
        nonblocking = fcntl.LOCK_EX | fcntl.LOCK_NB

        def closed_pipe():
            reader, writer = os.pipe()
            os.close(reader)
            return io.TextIOWrapper(os.fdopen(writer, "wb", buffering=0), write_through=True)

        def closed_text():
            stream = io.StringIO()
            stream.close()
            return stream

        # A closed pipe raises BrokenPipeError and a closed stream raises ValueError. A Python
        # wrapper adds its own frames to the traceback, and its errors are stream failures too.
        for open_stdout, wrapped in itertools.product((closed_pipe, closed_text), (False, True)):
            with self.subTest(stdout=open_stdout.__name__, wrapped=wrapped):
                self.reset_render_outputs()
                attempts = []

                def flock(descriptor, operation):
                    attempts.append(operation)
                    if operation == nonblocking:
                        raise BlockingIOError(errno.EWOULDBLOCK, "Resource temporarily unavailable")
                    return original_flock(descriptor, operation)

                # Library callers get the same best-effort status output as the CLI. The tool path,
                # both lock waits, forwarded native output, and the final line all write to stdout.
                with contextlib.closing(open_stdout()) as stream, mock.patch.object(fcntl, "flock", flock):
                    stdout = DelegatingStdout(stream) if wrapped else stream
                    self.run_render(stdout=stdout, native_output=b"Validated fixture library\n")

                self.assertEqual(attempts, [nonblocking, fcntl.LOCK_EX, fcntl.LOCK_UN, nonblocking, fcntl.LOCK_EX])
                self.native.assert_called()
                self.assert_provenance_rebuilt()

    def test_closed_stdout_write_accessor_can_fail_quietly(self):
        class ClosedStdout(io.TextIOWrapper):
            @property
            def write(self):
                raise BrokenPipeError(errno.EPIPE, "Broken pipe")

        with ClosedStdout(io.BytesIO()) as stdout:
            self.run_render(stdout=stdout, native_output=b"Validated fixture library\n")
        self.assert_provenance_rebuilt()

    def test_busy_probe_confirms_a_read_only_descriptor_can_lock_before_native_work(self):
        original = self.gallery_snapshot()
        original_open = os.open
        original_flock = fcntl.flock
        nonblocking = fcntl.LOCK_EX | fcntl.LOCK_NB
        attempts = []

        def open_entry(path, flags, *args, **kwargs):
            if path == self.lock.name and flags & os.O_ACCMODE == os.O_RDWR:
                raise PermissionError(errno.EACCES, "Permission denied", path)
            return original_open(path, flags, *args, **kwargs)

        def flock(descriptor, operation):
            # This filesystem reports a held lock before it rejects a read-only descriptor.
            attempts.append(operation)
            if operation == nonblocking:
                raise BlockingIOError(errno.EWOULDBLOCK, "Resource temporarily unavailable")
            if operation & fcntl.LOCK_EX and fcntl.fcntl(descriptor, fcntl.F_GETFL) & os.O_ACCMODE == os.O_RDONLY:
                raise OSError(errno.EBADF, "Exclusive locking requires a write-capable descriptor")
            return original_flock(descriptor, operation)

        with mock.patch.object(os, "open", open_entry), mock.patch.object(fcntl, "flock", flock):
            with self.assertRaises(OSError) as caught:
                self.run_render()

        self.assertEqual(caught.exception.errno, errno.EBADF)
        self.assertEqual(caught.exception.filename, "gallery/.render.lock")
        self.assertEqual(attempts, [nonblocking, fcntl.LOCK_EX])
        self.assertEqual(self.stdout.getvalue().count(self.WAIT_NOTICE), 1)
        self.native.assert_not_called()
        self.assertEqual(self.gallery_snapshot(), original)

    def test_host_deadline_during_wait_notice_cancels_publication(self):
        original_flock = fcntl.flock
        nonblocking = fcntl.LOCK_EX | fcntl.LOCK_NB
        original = self.gallery_snapshot()
        main_thread = threading.main_thread().ident
        notice_frames = {"write_render_stdout", "wait_for_render_lock"}
        try_forwarding_call = GALLERY["try_forwarding_call"]
        source, first_line = inspect.getsourcelines(try_forwarding_call)
        stream_write_line = first_line + next(number for number, line in enumerate(source) if "operation(*args)" in line)
        # The handler runs in the frame whose write blocked: render's own, or a Python wrapper's.
        for wrapped in (False, True):
            with self.subTest(wrapped=wrapped), contextlib.ExitStack() as cleanup:
                attempts = []
                interrupted = []
                handled = threading.Event()
                reader, writer = os.pipe()
                pipe_reader = cleanup.enter_context(os.fdopen(reader, "rb"))
                stream = cleanup.enter_context(io.TextIOWrapper(os.fdopen(writer, "wb", buffering=0), write_through=True))
                stdout = DelegatingStdout(stream) if wrapped else stream

                def writing_notice(frame, wrapped=wrapped):
                    # The write cannot return before the handler closes the reader, so a signal sent once
                    # render reaches it is handled there.
                    if frame is None or not notice_frames <= set(stack_names(frame)):
                        return False
                    if wrapped:
                        return frame.f_code is DelegatingStdout.write.__code__
                    return frame.f_code is try_forwarding_call.__code__ and frame.f_lineno == stream_write_line

                def expire_during_notice():
                    # A signal that arrives just before the write blocks does not interrupt it, so repeat
                    # until the handler runs.
                    for _ in range(1000):
                        if handled.wait(0.01):
                            return
                        if writing_notice(sys._current_frames().get(main_thread)):
                            signal.pthread_kill(main_thread, signal.SIGALRM)
                    # Unblock the write so the test fails instead of hanging.
                    pipe_reader.close()

                deadline_thread = threading.Thread(target=expire_during_notice, daemon=True)

                def flock(descriptor, operation):
                    attempts.append(operation)
                    if attempts == [nonblocking, fcntl.LOCK_UN, nonblocking]:
                        self.fill_output_pipe(writer)
                        deadline_thread.start()
                        raise BlockingIOError(errno.EWOULDBLOCK, "Resource temporarily unavailable")
                    return original_flock(descriptor, operation)

                def deadline(signum, frame):
                    # A repeated signal can arrive after the first one cancelled the render.
                    if handled.is_set():
                        return
                    interrupted.append((writing_notice(frame), stack_names(frame)))
                    handled.set()
                    # Let a regressed render finish instead of blocking again on its final status write.
                    pipe_reader.close()
                    raise TimeoutError("host deadline elapsed")

                cleanup.callback(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, deadline))
                # Stop sending signals before the original handler comes back.
                cleanup.callback(lambda: deadline_thread.is_alive() and deadline_thread.join())
                cleanup.enter_context(mock.patch.object(fcntl, "flock", flock))
                with self.assertRaisesRegex(TimeoutError, "host deadline elapsed"):
                    self.run_render(stdout=stdout)

                self.assertEqual(len(interrupted), 1)
                at_notice_write, stack = interrupted[0]
                self.assertTrue(at_notice_write, stack)
                self.assertEqual(attempts, [nonblocking, fcntl.LOCK_UN, nonblocking])
                self.native.assert_called()
                self.assertEqual(self.gallery_snapshot(), original)
                self.assertFalse(self.temporary_outputs())
                self.assertEqual(list((self.root / ".cache/gallery").iterdir()), [])
                probe = self.probe_lock()
                self.assertEqual(probe.returncode, 0, probe.stderr)

    def test_host_deadline_in_stdout_generator_cancels_publication(self):
        original = self.gallery_snapshot()
        native_output = "Validated fixture library\n"

        def expire(signum, frame):
            raise TimeoutError("host deadline elapsed")

        def forward(text):
            try:
                signal.raise_signal(signal.SIGALRM)
            except TimeoutError:
                # A stream that handles the deadline and raises it again unchanged still stops render.
                raise
            yield text

        class GeneratorStdout(io.StringIO):
            def write(self, text):
                if text == native_output:
                    text = next(forward(text))
                return super().write(text)

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, expire))
        with self.assertRaisesRegex(TimeoutError, "host deadline elapsed"):
            self.run_render(stdout=GeneratorStdout(), native_output=native_output.encode())
        self.assertEqual(self.gallery_snapshot(), original)
        self.assertFalse(self.temporary_outputs())
        self.assertEqual(list((self.root / ".cache/gallery").iterdir()), [])
        probe = self.probe_lock()
        self.assertEqual(probe.returncode, 0, probe.stderr)

    def test_a_timeout_from_a_detached_generator_without_a_traceback_link_is_best_effort(self):
        native_output = "Validated fixture library\n"

        def expire(signum, frame):
            raise TimeoutError("host deadline elapsed")

        def capture_deadline():
            try:
                signal.raise_signal(signal.SIGALRM)
            except TimeoutError as error:
                yield error

        class GeneratorStdout(io.StringIO):
            def write(self, text):
                if text == native_output:
                    raise BrokenPipeError("stream write failed") from next(capture_deadline())
                return super().write(text)

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, expire))
        self.run_render(stdout=GeneratorStdout(), native_output=native_output.encode())
        self.assert_provenance_rebuilt()

    def test_deadline_installed_during_stdout_write_cancels_before_native_work(self):
        original = self.gallery_snapshot()
        writes = []

        def expire(signum, frame):
            raise TimeoutError("host deadline elapsed")

        class ArmingStdout(io.StringIO):
            def write(self, text):
                writes.append(text)
                signal.signal(signal.SIGALRM, expire)
                signal.raise_signal(signal.SIGALRM)
                return super().write(text)

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, signal.SIG_IGN))
        with self.assertRaisesRegex(TimeoutError, "host deadline elapsed"):
            self.run_render(stdout=ArmingStdout())

        self.assertEqual(len(writes), 1)
        self.assertTrue(writes[0].startswith("Using Holodeck shader tool:"))
        self.assertIs(signal.getsignal(signal.SIGALRM), expire)
        self.assert_cancelled_before_native(original)

    def test_forwarding_treats_other_handler_io_errors_as_best_effort(self):
        class SignalingStdout(io.StringIO):
            def write(self, text):
                signal.raise_signal(signal.SIGALRM)
                return super().write(text)

        for error_type in (OSError, ValueError):
            with self.subTest(error_type=error_type.__name__), contextlib.ExitStack() as cleanup:
                self.reset_render_outputs()

                def handler(signum, frame):
                    raise error_type("output interrupted")

                cleanup.callback(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, handler))
                self.run_render(stdout=SignalingStdout(), native_output=b"Validated fixture library\n")

                self.native.assert_called()
                self.assert_provenance_rebuilt()

    def test_a_stdout_that_converts_a_host_deadline_stays_best_effort(self):
        native_output = "Validated fixture library\n"

        def expire(signum, frame):
            raise TimeoutError("host deadline elapsed")

        def convert_in_generator(text):
            try:
                signal.raise_signal(signal.SIGALRM)
            except TimeoutError as error:
                raise OSError("stream write failed") from error
            yield text

        def interrupted_lookup(stream):
            try:
                signal.raise_signal(signal.SIGALRM)
            except TimeoutError as error:
                raise AttributeError("stream method lookup interrupted") from error

        class ConvertingStdout(io.StringIO):
            def __init__(self, conversion):
                super().__init__()
                self.conversion = conversion

            def write(self, text):
                if text != native_output:
                    return super().write(text)
                if self.conversion == "generator":
                    return super().write(next(convert_in_generator(text)))
                try:
                    signal.raise_signal(signal.SIGALRM)
                except TimeoutError as error:
                    if self.conversion == "suppressed cause":
                        # The timeout is still the new error's context.
                        raise OSError("stream write failed") from None
                    raise OSError("stream write failed") from error
                return super().write(text)

        class WriteLookupStdout(io.StringIO):
            write = property(interrupted_lookup)

        class FlushLookupStdout(io.StringIO):
            flush = property(interrupted_lookup)

        # Only a timeout that reaches render directly stops it. A converted one is an ordinary stdout failure.
        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, expire))
        for name, make_stream in (
            ("cause", lambda: ConvertingStdout("cause")),
            ("suppressed cause", lambda: ConvertingStdout("suppressed cause")),
            ("generator", lambda: ConvertingStdout("generator")),
            ("write lookup", WriteLookupStdout),
            ("flush lookup", FlushLookupStdout),
        ):
            with self.subTest(stream=name):
                self.reset_render_outputs()
                self.run_render(stdout=make_stream(), native_output=native_output.encode())
                self.native.assert_called()
                self.assert_provenance_rebuilt()

    def test_an_earlier_host_deadline_does_not_cancel_on_a_stdout_failure(self):
        def expire(signum, frame):
            raise TimeoutError("earlier deadline")

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, expire))
        closed = io.StringIO()
        closed.close()
        try:
            signal.raise_signal(signal.SIGALRM)
        except TimeoutError:
            # A stdout error raised while the host handles its deadline carries that deadline as its context.
            self.run_render(stdout=closed, native_output=b"Validated fixture library\n")
        self.assert_provenance_rebuilt()

    def test_a_callers_unraised_timeout_does_not_cancel_on_a_stdout_failure(self):
        closed = io.StringIO()
        closed.close()
        try:
            raise RuntimeError("earlier error") from TimeoutError("earlier deadline")
        except RuntimeError:
            self.run_render(stdout=closed, native_output=b"Validated fixture library\n")
        self.assert_provenance_rebuilt()

    def test_a_host_deadline_raised_again_during_render_cancels_publication(self):
        original = self.gallery_snapshot()
        # A host can raise one preallocated exception for every deadline.
        deadline = TimeoutError("host deadline elapsed")

        class SignalOnWrite(io.StringIO):
            def write(self, text):
                signal.raise_signal(signal.SIGALRM)
                return super().write(text)

        def expire(signum, frame):
            raise deadline

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, expire))
        try:
            signal.raise_signal(signal.SIGALRM)
        except TimeoutError:
            # Render runs while the host handles the first deadline, and the same exception arrives again.
            with self.assertRaises(TimeoutError) as raised:
                self.run_render(stdout=SignalOnWrite())
        self.assertIs(raised.exception, deadline)
        self.assert_cancelled_before_native(original)

    def test_a_stdout_timeout_cancels_render(self):
        original = self.gallery_snapshot()

        # Before Python 3.10, socket.timeout is an OSError subclass but not a TimeoutError.
        for timeout in (TimeoutError, socket.timeout):
            with self.subTest(timeout=timeout):
                class TimingOutStdout(io.StringIO):
                    def write(self, text):
                        raise timeout("stdout write timed out")

                with self.assertRaisesRegex(timeout, "stdout write timed out"):
                    self.run_render(stdout=TimingOutStdout())
                self.assert_cancelled_before_native(original)

    def test_a_timeout_a_stream_kept_from_an_earlier_failure_does_not_cancel(self):
        class FailingStdout(io.StringIO):
            def __init__(self, failure):
                super().__init__()
                self.failure = failure

            def write(self, text):
                raise BrokenPipeError("stdout is closed") from self.failure

        try:
            raise TimeoutError("earlier deadline")
        except TimeoutError as error:
            failure = error
        self.run_render(stdout=FailingStdout(failure), native_output=b"Validated fixture library\n")
        self.assert_provenance_rebuilt()

    def test_a_timeout_a_stdout_generator_kept_from_an_earlier_write_does_not_cancel(self):
        native_output = "Validated fixture library\n"
        timeouts = []

        def expire(signum, frame):
            raise TimeoutError("host deadline elapsed")

        def forward(stream):
            # One generator frame serves every write, including the one that caught the deadline.
            last = None
            written = None
            while True:
                text = yield written
                if last is None:
                    try:
                        signal.raise_signal(signal.SIGALRM)
                    except TimeoutError as error:
                        # Retry the write, but remember why it first failed.
                        timeouts.append(error)
                        last = error
                if text == native_output:
                    raise BrokenPipeError("stdout is closed") from last
                written = io.StringIO.write(stream, text)

        class GeneratorStdout(io.StringIO):
            def __init__(self):
                super().__init__()
                self.writer = forward(self)
                next(self.writer)

            def write(self, text):
                try:
                    return self.writer.send(text)
                except StopIteration:
                    raise ValueError("I/O operation on closed file") from None

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, expire))
        stdout = GeneratorStdout()
        self.run_render(stdout=stdout, native_output=native_output.encode())
        self.assert_provenance_rebuilt()
        self.assertEqual(len(timeouts), 1)
        self.assertTrue(stdout.getvalue().startswith("Using Holodeck shader tool:"))

    def test_a_stdout_generator_cannot_reuse_an_earlier_deadline_to_cancel_publication(self):
        native_output = "Validated fixture library\n"
        deadline = TimeoutError("host deadline elapsed")

        def expire(signum, frame):
            raise deadline

        def saved_wrapper():
            try:
                try:
                    signal.raise_signal(signal.SIGALRM)
                except TimeoutError:
                    raise BrokenPipeError("stdout is closed")
            except BrokenPipeError as error:
                saved = error
            yield
            raise saved

        def suspended_handler():
            try:
                signal.raise_signal(signal.SIGALRM)
            except TimeoutError as error:
                yield
                raise BrokenPipeError("stdout is closed") from error

        class GeneratorStdout(io.StringIO):
            def write(self, text):
                if text.startswith("Using Holodeck shader tool:") or text == native_output:
                    next(writer)
                return super().write(text)

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, expire))
        for resume in (saved_wrapper, suspended_handler):
            with self.subTest(writer=resume.__name__):
                self.reset_render_outputs()
                writer = resume()
                self.run_render(stdout=GeneratorStdout(), native_output=native_output.encode())
                self.assert_provenance_rebuilt()

    def test_a_completed_asyncio_task_with_a_worker_timeout_does_not_cancel_publication(self):
        native_output = "Validated fixture library\n"
        completed = []

        async def fail():
            try:
                raise TimeoutError("worker deadline")
            except TimeoutError as error:
                raise BrokenPipeError("worker couldn't forward output") from error

        async def finish_task():
            task = asyncio.create_task(fail())
            # Wait for completion without re-raising the worker's exception in Python.
            await asyncio.wait((task,))
            completed.append(task)

        thread = threading.Thread(target=lambda: asyncio.run(finish_task()))
        thread.start()
        thread.join()
        task, = completed

        class TaskStdout(io.StringIO):
            def write(self, text):
                if text == native_output:
                    return task.result()
                return super().write(text)

        self.run_render(stdout=TaskStdout(), native_output=native_output.encode())
        self.assert_provenance_rebuilt()

    def test_a_stdout_without_flush_still_receives_output(self):
        writes = []
        self.run_render(stdout=SimpleNamespace(write=writes.append), native_output=b"Validated fixture library\n")
        self.assert_provenance_rebuilt()
        output = "".join(writes)
        self.assertIn("Using Holodeck shader tool:", output)
        self.assertIn("Validated fixture library\n", output)
        self.assertIn("Rendered ", output)

    def test_a_stdout_without_write_can_still_publish(self):
        class NoWriteTextWrapper(io.TextIOWrapper):
            @property
            def write(self):
                raise AttributeError("write is unavailable")

        with NoWriteTextWrapper(io.BytesIO()) as wrapper:
            for stream in (SimpleNamespace(), wrapper):
                with self.subTest(stream=type(stream).__name__):
                    self.reset_render_outputs()
                    self.run_render(stdout=stream, native_output=b"Validated fixture library\n")
                    self.assert_provenance_rebuilt()

    def test_a_timeout_during_stdout_method_lookup_cancels_before_native_work(self):
        original = self.gallery_snapshot()
        timeout_types = list(dict.fromkeys((TimeoutError, socket.timeout)))
        for timeout in tuple(timeout_types):
            try:
                lookup_timeout = type(f"{timeout.__name__}DuringLookup", (timeout, AttributeError), {})
            except TypeError:
                # Newer Python versions give these exception bases incompatible instance layouts.
                continue
            timeout_types.append(lookup_timeout)

        for timeout, method in itertools.product(timeout_types, ("write", "flush")):
            with self.subTest(timeout=timeout.__name__, method=method):
                self.reset_render_outputs()
                deadline = timeout("stdout method lookup timed out")

                def lookup(stream):
                    raise deadline

                stdout_type = type("TimingOutStdout", (DelegatingStdout,), {method: property(lookup)})
                with self.assertRaises(timeout) as raised:
                    self.run_render(stdout=stdout_type(io.StringIO()))
                self.assertIs(raised.exception, deadline)
                self.assert_cancelled_before_native(original)

    def test_a_timeout_during_stdout_flush_cancels_before_native_work(self):
        original = self.gallery_snapshot()

        class TimingOutStdout(io.StringIO):
            def flush(self):
                raise TimeoutError("stdout flush timed out")

        with self.assertRaisesRegex(TimeoutError, "stdout flush timed out"):
            self.run_render(stdout=TimingOutStdout())
        self.assert_cancelled_before_native(original)

    def test_host_deadline_on_final_status_propagates_after_publication(self):
        class SignalOnFinalStatus(io.StringIO):
            def write(self, text):
                if text.startswith("Rendered "):
                    signal.raise_signal(signal.SIGALRM)
                return super().write(text)

        def expire(signum, frame):
            raise TimeoutError("host deadline elapsed")

        self.addCleanup(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, expire))
        with self.assertRaisesRegex(TimeoutError, "host deadline elapsed"):
            self.run_render(stdout=SignalOnFinalStatus())
        self.assert_provenance_rebuilt()
        self.assertFalse(self.temporary_outputs())

    def test_render_stops_publishing_when_the_lock_file_is_replaced(self):
        replaced_error = r"^gallery/\.render\.lock: lock file was replaced while this render was running"
        for replace_after in ("aurora.webp", "starfield.webp"):
            with self.subTest(replace_after=replace_after):
                records = self.prepare_partial_install()
                original_provenance = self.manifest.read_bytes()
                original_replace = os.replace
                warnings = []

                def replace(source, destination, **kwargs):
                    result = original_replace(source, destination, **kwargs)
                    if destination == replace_after:
                        self.lock.unlink()
                        self.lock.touch()
                    return result

                with mock.patch.object(os, "replace", replace):
                    with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                        with self.assertRaises(OSError) as caught:
                            self.run_render()

                self.assertRegex(str(caught.exception), replaced_error)
                self.assertEqual(self.manifest.read_bytes(), original_provenance)
                self.assertFalse(self.temporary_outputs())
                installed = ["aurora"]
                if replace_after == "starfield.webp":
                    installed.extend(("waves", "starfield"))

                for shader_id in self.index["shaders"]:
                    still = self.preview.with_name(f"{shader_id}.webp")
                    if shader_id in installed:
                        self.assertEqual(still.read_bytes(), b"encoded still")
                    else:
                        self.assertEqual(GALLERY["file_hash"](still), records[shader_id]["previewSha256"])
                names = ", ".join(f"gallery/previews/{shader_id}.webp" for shader_id in installed)
                self.assertEqual(len(warnings), 1, warnings)
                self.assertTrue(warnings[0].startswith(
                    f"Installed {names} but could not record them in gallery/preview-provenance.json: "
                    "gallery/.render.lock: lock file was replaced"
                ), warnings)

    def test_detected_lock_replacement_leaves_other_renders_provenance_intact(self):
        self.index = {"shaders": ["aurora", "waves", "kaleidoscope"]}
        self.manifest.write_text("{}", encoding="utf-8")
        saved_lock = self.lock.with_name(".render.lock.original")
        other_preview = self.preview.with_name("kaleidoscope.webp")
        original_replace = os.replace
        original_stat = os.stat
        other_provenance = None
        restored_lock = False
        warnings = []

        def replace(source, destination, **kwargs):
            nonlocal other_provenance
            original_replace(source, destination, **kwargs)
            if destination == self.preview.name:
                self.lock.rename(saved_lock)
                self.lock.touch()
                self.run_render(["kaleidoscope"])
                other_provenance = self.manifest.read_bytes()
                self.assertEqual(
                    json.loads(other_provenance)["kaleidoscope"]["previewSha256"],
                    GALLERY["file_hash"](other_preview),
                )

        def stat_entry(path, *, dir_fd=None, follow_symlinks=True):
            nonlocal restored_lock
            entry = original_stat(path, dir_fd=dir_fd, follow_symlinks=follow_symlinks)
            if path == self.lock.name and other_provenance is not None and not restored_lock:
                # The current check sees the replacement. The next check would see the restored inode.
                original_replace(saved_lock, self.lock)
                restored_lock = True
            return entry

        with mock.patch.object(os, "replace", replace), mock.patch.object(os, "stat", stat_entry):
            with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                with self.assertRaisesRegex(OSError, r"^gallery/\.render\.lock: lock file was replaced"):
                    self.run_render(["aurora", "waves"])

        self.assertTrue(restored_lock)
        self.assertEqual(self.manifest.read_bytes(), other_provenance)
        self.assertEqual(self.preview.read_bytes(), b"encoded still")
        self.assertFalse(self.preview.with_name("waves.webp").exists())
        self.assertFalse(self.temporary_outputs())
        self.assertEqual(len(warnings), 1, warnings)
        self.assertTrue(warnings[0].startswith(
            "Installed gallery/previews/aurora.webp but could not record them in gallery/preview-provenance.json: "
            "gallery/.render.lock: lock file was replaced"
        ), warnings)

    def test_failed_final_manifest_rename_names_installed_stills(self):
        original_replace = os.replace
        waves = self.preview.with_name("waves.webp")

        def replace(source, destination, **kwargs):
            if destination == self.manifest.name:
                raise OSError(errno.EIO, "I/O error", destination)
            return original_replace(source, destination, **kwargs)

        # A seeded waves still is byte-identical, so only aurora is installed and waves keeps its inode on rerun.
        for provenance, selected, seed_waves in (("{}", ["aurora"], False), ("{", None, True), ("{", None, False)):
            with self.subTest(provenance=provenance, seed_waves=seed_waves):
                self.preview.write_bytes(b"old still")
                waves.unlink(missing_ok=True)
                if seed_waves:
                    waves.write_bytes(b"encoded still")
                    waves_inode = waves.stat().st_ino
                self.manifest.write_text(provenance, encoding="utf-8")
                warnings = []

                with mock.patch.object(os, "replace", replace):
                    with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                        with self.assertRaisesRegex(OSError, r"^gallery/preview-provenance\.json: .*I/O error"):
                            self.run_render(selected)

                installed = [self.preview]
                if selected is None and not seed_waves:
                    installed.append(waves)
                for still in installed:
                    self.assertEqual(still.read_bytes(), b"encoded still")
                self.assertEqual(self.manifest.read_text(encoding="utf-8"), provenance)
                self.assertFalse(self.temporary_outputs())
                unrecorded = [message for message in warnings if message.startswith("Installed ")]
                self.assertEqual(len(unrecorded), 1, warnings)
                names = ", ".join(str(still.relative_to(self.root)) for still in installed)
                self.assertTrue(unrecorded[0].startswith(
                    f"Installed {names} but could not record them in gallery/preview-provenance.json:"
                ), warnings)
                self.assertTrue(
                    unrecorded[0].endswith("Run the same render again after resolving the error."), warnings,
                )

                if seed_waves:
                    with self.assertRaisesRegex(ValueError, "Rebuild preview provenance with a full render"):
                        self.run_render(["aurora"])
                    self.native.assert_not_called()
                    self.run_render()
                    self.assert_provenance_rebuilt()
                    self.assertEqual(waves.stat().st_ino, waves_inode)

    def test_interruption_raised_during_install_names_installed_stills(self):
        # Stop signals wait for publication, so this covers an interruption raised in place of a rename.
        original_replace = os.replace
        for interrupt_at, installed in (
            ("aurora.webp", ()),
            ("waves.webp", ("aurora",)),
            ("preview-provenance.json", ("aurora", "waves", "starfield")),
        ):
            with self.subTest(interrupt_at=interrupt_at):
                self.prepare_partial_install()
                original_provenance = self.manifest.read_bytes()
                expected_previews = {path.name: path.read_bytes() for path in self.preview.parent.glob("*.webp")}
                expected_previews.update({f"{shader_id}.webp": b"encoded still" for shader_id in installed})
                warnings = []

                def replace(source, destination, **kwargs):
                    if destination == interrupt_at:
                        raise KeyboardInterrupt
                    return original_replace(source, destination, **kwargs)

                with mock.patch.object(os, "replace", replace):
                    with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                        with self.assertRaises(KeyboardInterrupt):
                            self.run_render()

                self.assertEqual(
                    {path.name: path.read_bytes() for path in self.preview.parent.glob("*.webp")}, expected_previews,
                )
                self.assertEqual(self.manifest.read_bytes(), original_provenance)
                self.assertFalse(self.temporary_outputs())
                if installed:
                    names = ", ".join(f"gallery/previews/{shader_id}.webp" for shader_id in installed)
                    self.assertEqual(warnings, [
                        f"Installed {names}, then render was interrupted. "
                        "gallery/preview-provenance.json may not record them. Run the same render again."
                    ])
                else:
                    self.assertEqual(warnings, [])
                probe = self.probe_lock()
                self.assertEqual(probe.returncode, 0, probe.stderr)

    @contextlib.contextmanager
    def interrupting_handler(self, signum, events):
        """Log signum and raise KeyboardInterrupt, whatever handler the test runner installed."""
        def handler(received, frame):
            events.append(signal.Signals(received).name)
            raise KeyboardInterrupt

        previous = signal.signal(signum, handler)
        try:
            yield handler
        finally:
            signal.signal(signum, previous)

    def test_stop_signals_wait_for_publication(self):
        original_replace = os.replace
        for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            with self.subTest(signal=signum.name):
                self.prepare_partial_install()
                events = []
                warnings = []

                def replace(source, destination, **kwargs):
                    original_replace(source, destination, **kwargs)
                    events.append(destination)
                    if destination == self.preview.name:
                        signal.raise_signal(signum)

                with self.interrupting_handler(signum, events) as handler, mock.patch.object(os, "replace", replace):
                    with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                        with self.assertRaises(KeyboardInterrupt):
                            self.run_render()
                    self.assertIs(signal.getsignal(signum), handler)

                self.assertEqual(
                    events, ["aurora.webp", "waves.webp", "starfield.webp", self.manifest.name, signum.name],
                )
                self.assert_provenance_rebuilt()
                self.assertEqual(warnings, [])
                self.assertNotIn("Rendered ", self.stdout.getvalue())
                self.assertFalse(self.temporary_outputs())
                probe = self.probe_lock()
                self.assertEqual(probe.returncode, 0, probe.stderr)

    def test_stop_signals_are_not_held_outside_publication(self):
        original = self.gallery_snapshot()
        events = []

        with self.interrupting_handler(signal.SIGINT, events):
            with self.assertRaises(KeyboardInterrupt):
                self.run_render(during_native=lambda: signal.raise_signal(signal.SIGINT))

        self.assertEqual(events, ["SIGINT"])
        self.native.assert_called_once()
        self.assertNotIn("Rendered ", self.stdout.getvalue())
        self.assertEqual(self.gallery_snapshot(), original)

    def test_publication_preserves_ignored_and_custom_stop_handlers(self):
        original_replace = os.replace
        delivered = []

        def handler(signum, frame):
            delivered.append(signum)
            probe = self.probe_lock()
            self.assertEqual(probe.returncode, 0, probe.stderr)

        def replace(source, destination, **kwargs):
            original_replace(source, destination, **kwargs)
            if destination == self.preview.name:
                for signum in (signal.SIGHUP, signal.SIGTERM, signal.SIGINT, signal.SIGTERM):
                    signal.raise_signal(signum)

        with contextlib.ExitStack() as handlers:
            for signum, disposition in (
                (signal.SIGHUP, signal.SIG_IGN), (signal.SIGTERM, handler), (signal.SIGINT, handler),
            ):
                previous = signal.signal(signum, disposition)
                handlers.callback(signal.signal, signum, previous)
            with mock.patch.object(os, "replace", replace):
                self.run_render()
            self.assertEqual(signal.getsignal(signal.SIGHUP), signal.SIG_IGN)
            for signum in (signal.SIGTERM, signal.SIGINT):
                self.assertIs(signal.getsignal(signum), handler)

        # Held signals reach render's handler in signal-number order, so only check that each was delivered once.
        self.assertCountEqual(delivered, [signal.SIGTERM, signal.SIGINT])
        self.assert_provenance_rebuilt()

    def test_every_held_signal_is_delivered_when_a_handler_raises(self):
        original_replace = os.replace
        events = []

        def replace(source, destination, **kwargs):
            original_replace(source, destination, **kwargs)
            if destination == self.preview.name:
                signal.raise_signal(signal.SIGTERM)
                signal.raise_signal(signal.SIGINT)

        with self.interrupting_handler(signal.SIGINT, events), self.interrupting_handler(signal.SIGTERM, events):
            with mock.patch.object(os, "replace", replace):
                with self.assertRaises(KeyboardInterrupt):
                    self.run_render()

        self.assertCountEqual(events, ["SIGINT", "SIGTERM"])
        self.assert_provenance_rebuilt()

    def test_publication_blocks_stop_signals_in_the_main_thread(self):
        # Python does not retry an interrupted rename, stat or unlink, so stop signals must not interrupt them.
        deferred = {
            signum for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
            if signal.getsignal(signum) not in (None, signal.SIG_IGN)
        }
        original_replace = os.replace
        masks = []

        def replace(source, destination, **kwargs):
            masks.append((destination, signal.pthread_sigmask(signal.SIG_BLOCK, [])))
            return original_replace(source, destination, **kwargs)

        with mock.patch.object(os, "replace", replace):
            self.run_render()

        self.assertTrue(deferred)
        self.assertEqual([destination for destination, _ in masks], ["aurora.webp", "waves.webp", self.manifest.name])
        for _, mask in masks:
            self.assertLessEqual(deferred, mask)
        self.assert_provenance_rebuilt()

    def test_unrecorded_stills_are_reported_before_a_held_stop_signal(self):
        self.prepare_partial_install()
        original_replace = os.replace
        events = []
        warnings = []

        def replace(source, destination, **kwargs):
            if destination == self.manifest.name:
                raise OSError(errno.EIO, "I/O error", source)
            original_replace(source, destination, **kwargs)
            if destination == self.preview.name:
                signal.raise_signal(signal.SIGTERM)

        with self.interrupting_handler(signal.SIGTERM, events), mock.patch.object(os, "replace", replace):
            with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                with self.assertRaises(KeyboardInterrupt):
                    self.run_render()

        self.assertEqual(events, ["SIGTERM"])
        self.assertEqual(len(warnings), 1, warnings)
        self.assertTrue(warnings[0].startswith(
            "Installed gallery/previews/aurora.webp, gallery/previews/waves.webp, gallery/previews/starfield.webp "
            "but could not record them in gallery/preview-provenance.json: "
        ), warnings)
        self.assertFalse(self.temporary_outputs())

    RECOVERED_WARNING = (
        "shader gallery warning: gallery/previews/aurora.webp: rename reported an error after it took effect: "
    )

    def recovered_preview_rename(self, *, stop=None):
        """Make the aurora rename report an error after it takes effect, so publication warns and succeeds."""
        original_replace = os.replace

        def replace(source, destination, **kwargs):
            original_replace(source, destination, **kwargs)
            if destination == self.preview.name:
                if stop is not None:
                    signal.raise_signal(stop)
                raise FileNotFoundError(errno.ENOENT, "No such file or directory", source)

        return mock.patch.object(os, "replace", replace)

    def test_publication_warnings_reach_streams_without_a_descriptor(self):
        class CapturedText(io.StringIO):
            pass

        class CapturedBytes(io.TextIOWrapper):
            pass

        for stderr, captured in (
            (CapturedText(), lambda stream: stream.getvalue()),
            (io.TextIOWrapper(io.BytesIO(), encoding="utf-8"), lambda stream: stream.buffer.getvalue().decode()),
            (CapturedBytes(io.BytesIO(), encoding="utf-8"), lambda stream: stream.buffer.getvalue().decode()),
        ):
            with self.subTest(stream=type(stderr).__name__):
                self.prepare_partial_install()
                events = []
                signum = signal.SIGTERM
                with self.interrupting_handler(signum, events), self.recovered_preview_rename(stop=signum):
                    with self.assertRaises(KeyboardInterrupt):
                        self.run_render(stderr=stderr)
                self.assertEqual(events, ["SIGTERM"])
                stderr.flush()
                self.assertIn(self.RECOVERED_WARNING, captured(stderr))
                self.assert_provenance_rebuilt()

    def test_publication_warnings_are_written_in_process_when_the_writer_cannot_start(self):
        self.prepare_partial_install()
        failure = OSError(errno.EAGAIN, "Resource temporarily unavailable")
        with tempfile.TemporaryFile("w+", encoding="utf-8") as stderr:
            with self.recovered_preview_rename(), mock.patch.object(subprocess, "Popen", side_effect=failure) as popen:
                self.run_render(stderr=stderr)
            popen.assert_called_once()
            stderr.seek(0)
            self.assertIn(self.RECOVERED_WARNING, stderr.read())
        self.assert_provenance_rebuilt()

    def test_publication_warnings_follow_earlier_buffered_warnings(self):
        # setUp leaves corrupt provenance, so render warns before native work. A block-buffered stream holds it.
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / "stderr.log"
            with log.open("w", encoding="utf-8") as stderr, self.recovered_preview_rename():
                self.run_render(stderr=stderr)
            lines = log.read_text(encoding="utf-8").splitlines()

        self.assertEqual(len(lines), 2, lines)
        self.assertTrue(lines[0].endswith("Rebuilding preview provenance with a full render."), lines)
        self.assertTrue(lines[1].startswith(self.RECOVERED_WARNING), lines)
        self.assert_provenance_rebuilt()

    def test_publication_warnings_survive_a_handler_that_raises_when_the_mask_is_restored(self):
        self.prepare_partial_install()
        original_replace = os.replace
        warnings = []

        def raise_from_handler(signum, frame):
            raise RuntimeError("SIGUSR1 handler raised")

        def replace(source, destination, **kwargs):
            if destination == self.manifest.name:
                raise OSError(errno.EIO, "I/O error", source)
            original_replace(source, destination, **kwargs)
            if destination == self.preview.name:
                # Render unblocks SIGUSR1 when it restores the mask it started with.
                signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGUSR1})
                signal.raise_signal(signal.SIGUSR1)

        previous = signal.signal(signal.SIGUSR1, raise_from_handler)
        self.addCleanup(signal.signal, signal.SIGUSR1, previous)
        with mock.patch.object(os, "replace", replace):
            with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                with self.assertRaisesRegex(RuntimeError, "SIGUSR1 handler raised"):
                    self.run_render()

        self.assertEqual(len(warnings), 1, warnings)
        self.assertTrue(warnings[0].startswith(
            "Installed gallery/previews/aurora.webp, gallery/previews/waves.webp, gallery/previews/starfield.webp "
            "but could not record them in gallery/preview-provenance.json: "
        ), warnings)
        self.assertFalse(self.temporary_outputs())

    def test_publication_warnings_keep_the_writer_after_a_failed_flush(self):
        class FlakyFlush(io.TextIOWrapper):
            failed = False

            def flush(self):
                if not self.failed:
                    self.failed = True
                    raise OSError(errno.EAGAIN, "Resource temporarily unavailable")
                super().flush()

        self.prepare_partial_install()
        events = []
        with tempfile.TemporaryDirectory() as directory:
            log = Path(directory) / "stderr.log"
            # Render flushes stderr before taking the publication lock. Here that flush fails once.
            with FlakyFlush(log.open("wb"), encoding="utf-8") as stderr:
                with self.interrupting_handler(signal.SIGTERM, events):
                    with self.recovered_preview_rename(stop=signal.SIGTERM):
                        with self.assertRaises(KeyboardInterrupt):
                            self.run_render(stderr=stderr)
                self.assertTrue(stderr.failed)
            output = log.read_text(encoding="utf-8")

        self.assertEqual(events, ["SIGTERM"])
        self.assertIn(self.RECOVERED_WARNING, output)
        self.assert_provenance_rebuilt()

    def test_publication_warnings_follow_a_held_stop_only_where_stderr_cannot_block(self):
        class DescriptorlessStderr(io.TextIOBase):
            def __init__(self):
                super().__init__()
                self.text = []

            def write(self, text):
                self.text.append(text)
                return len(text)

        failure = OSError(errno.EAGAIN, "Resource temporarily unavailable")
        for target in ("regular-file", "replaced-in-memory", "descriptorless"):
            with self.subTest(target=target), contextlib.ExitStack() as stack:
                self.prepare_partial_install()
                delivered = []

                def handler(signum, frame):
                    # A host can note the stop and act on it after render returns.
                    delivered.append(signum)

                stack.callback(signal.signal, signal.SIGTERM, signal.signal(signal.SIGTERM, handler))
                stack.enter_context(self.recovered_preview_rename(stop=signal.SIGTERM))
                if target == "descriptorless":
                    stderr = output = DescriptorlessStderr()
                else:
                    stderr = stack.enter_context(tempfile.TemporaryFile("w+", encoding="utf-8"))
                    stack.enter_context(mock.patch.object(subprocess, "Popen", side_effect=failure))
                    output = stderr
                if target == "replaced-in-memory":
                    output = io.StringIO()
                    recovering_replace = os.replace

                    def replace(source, destination, **kwargs):
                        if destination == self.preview.name:
                            sys.stderr = output
                        return recovering_replace(source, destination, **kwargs)

                    stack.enter_context(mock.patch.object(os, "replace", replace))
                self.run_render(stderr=stderr)

                if target == "descriptorless":
                    text = "".join(output.text)
                elif target == "regular-file":
                    output.seek(0)
                    text = output.read()
                else:
                    text = output.getvalue()
                self.assertEqual(delivered, [signal.SIGTERM])
                if target == "descriptorless":
                    # Such a stream cannot show whether a write would block the caller.
                    self.assertNotIn(self.RECOVERED_WARNING, text)
                else:
                    self.assertIn(self.RECOVERED_WARNING, text)
                self.assert_provenance_rebuilt()

    def test_stop_signals_reach_their_handler_when_a_restore_fails(self):
        self.prepare_partial_install()
        original_signal = signal.signal
        report_warnings = self.render.__globals__["report_publication_warnings"]
        delivered = []

        def handle_term(signum, frame):
            delivered.append(signum)

        def handle_int(signum, frame):
            delivered.append(signum)
            # This arrives while another held callable is being replayed.
            signal.raise_signal(signal.SIGTERM)

        # Cleanups run in reverse, so this runs before setUp checks that the stop handlers are unchanged.
        self.addCleanup(original_signal, signal.SIGTERM, original_signal(signal.SIGTERM, handle_term))
        self.addCleanup(original_signal, signal.SIGINT, original_signal(signal.SIGINT, handle_int))
        def set_handler(signum, disposition):
            if (signum, disposition) == (signal.SIGTERM, handle_term):
                raise RuntimeError("restore refused")
            return original_signal(signum, disposition)

        def hold_term_before_replay(*args, **kwargs):
            # SIGINT is already collected when warning reporting begins.
            signal.raise_signal(signal.SIGTERM)
            return report_warnings(*args, **kwargs)

        with contextlib.ExitStack() as stack:
            stack.enter_context(mock.patch.object(signal, "signal", set_handler))
            stack.enter_context(self.recovered_preview_rename(stop=signal.SIGINT))
            stack.enter_context(mock.patch.dict(self.render.__globals__, {
                "report_publication_warnings": hold_term_before_replay,
            }))
            with self.assertRaisesRegex(RuntimeError, "restore refused"):
                self.run_render()
        self.assertEqual(delivered, [signal.SIGINT, signal.SIGTERM, signal.SIGTERM])

        # Render's collector is still installed, so a later stop has to pass through it.
        self.assertIsNot(signal.getsignal(signal.SIGTERM), handle_term)
        signal.raise_signal(signal.SIGTERM)
        self.assertEqual(delivered, [signal.SIGINT, signal.SIGTERM, signal.SIGTERM, signal.SIGTERM])
        self.assert_provenance_rebuilt()

    def test_stops_arriving_at_replay_setup_follow_the_held_stops(self):
        self.prepare_partial_install()
        delivered = []
        late_frame = None
        deliver = self.render.__globals__["deliver_render_signals"]

        def record(signum, frame):
            delivered.append((signum, frame))

        def deliver_with_new_stops(pending, dispositions, begin, finish, *, cli):
            def begin_with_new_stops(handlers):
                nonlocal late_frame
                begin(handlers)
                late_frame = sys._getframe()
                signal.raise_signal(signal.SIGHUP)
                signal.raise_signal(signal.SIGTERM)

            deliver(pending, dispositions, begin_with_new_stops, finish, cli=cli)

        with contextlib.ExitStack() as stack:
            for signum in (signal.SIGTERM, signal.SIGHUP):
                stack.callback(signal.signal, signum, signal.signal(signum, record))
            stack.enter_context(self.recovered_preview_rename(stop=signal.SIGTERM))
            stack.enter_context(mock.patch.dict(self.render.__globals__, {
                "deliver_render_signals": deliver_with_new_stops,
            }))
            self.run_render()

        self.assertEqual([signum for signum, _ in delivered], [signal.SIGTERM, signal.SIGHUP, signal.SIGTERM])
        self.assertIsNot(delivered[0][1], late_frame)
        self.assertIs(delivered[1][1], late_frame)
        self.assertIs(delivered[2][1], late_frame)
        self.assert_provenance_rebuilt()

    def test_host_deadline_during_replay_setup_still_restores_handlers(self):
        self.prepare_partial_install()
        delivered = []
        deliver = self.render.__globals__["deliver_render_signals"]

        def record(signum, frame):
            delivered.append(signum)

        def deadline(signum, frame):
            raise TimeoutError("host deadline elapsed")

        def deliver_with_deadline(pending, dispositions, begin, finish, *, cli):
            def begin_with_deadline(handlers):
                signal.raise_signal(signal.SIGALRM)

            deliver(pending, dispositions, begin_with_deadline, finish, cli=cli)

        with contextlib.ExitStack() as stack:
            stops = (signal.SIGINT, signal.SIGTERM, signal.SIGHUP)
            for signum in stops:
                stack.callback(signal.signal, signum, signal.signal(signum, record))
            stack.callback(signal.signal, signal.SIGALRM, signal.signal(signal.SIGALRM, deadline))
            stack.enter_context(self.recovered_preview_rename(stop=signal.SIGTERM))
            stack.enter_context(mock.patch.dict(self.render.__globals__, {
                "deliver_render_signals": deliver_with_deadline,
            }))
            with self.assertRaisesRegex(TimeoutError, "host deadline elapsed"):
                self.run_render()
            for signum in stops:
                self.assertIs(signal.getsignal(signum), record)

        self.assertEqual(delivered, [signal.SIGTERM])
        self.assert_provenance_rebuilt()

    def test_queued_stops_reach_their_handlers_when_a_queued_handler_raises(self):
        # Library mode: Python's SIGINT handler raises KeyboardInterrupt. Neither SIGINT nor SIGTERM can be restored.
        self.prepare_partial_install()
        original_signal = signal.signal
        delivered = []

        def handle_term(signum, frame):
            delivered.append(signum)

        def handle_hup(signum, frame):
            delivered.append(signum)
            # Both arrive while the held SIGHUP is replayed.
            signal.raise_signal(signal.SIGINT)
            signal.raise_signal(signal.SIGTERM)

        self.addCleanup(original_signal, signal.SIGTERM, original_signal(signal.SIGTERM, handle_term))
        self.addCleanup(original_signal, signal.SIGHUP, original_signal(signal.SIGHUP, handle_hup))
        self.addCleanup(original_signal, signal.SIGINT, original_signal(signal.SIGINT, signal.default_int_handler))
        def set_handler(signum, disposition):
            refused = ((signal.SIGTERM, handle_term), (signal.SIGINT, signal.default_int_handler))
            if (signum, disposition) in refused:
                raise RuntimeError("restore refused")
            return original_signal(signum, disposition)

        rename = self.recovered_preview_rename(stop=signal.SIGHUP)
        with mock.patch.object(signal, "signal", set_handler), rename:
            with self.assertRaises(KeyboardInterrupt):
                self.run_render()
        # SIGINT was queued first, and its handler raising did not skip SIGTERM.
        self.assertEqual(delivered, [signal.SIGHUP, signal.SIGTERM])

        # Render's collector is still installed for both, and forwards later stops.
        signal.raise_signal(signal.SIGTERM)
        self.assertEqual(delivered, [signal.SIGHUP, signal.SIGTERM, signal.SIGTERM])
        with self.assertRaises(KeyboardInterrupt):
            signal.raise_signal(signal.SIGINT)
        self.assert_provenance_rebuilt()

    def test_replay_runs_every_queued_handler_when_one_raises(self):
        replay = GALLERY["replay_render_handlers"]
        calls = []
        queue = {signal.SIGINT: "held", signal.SIGTERM: "held"}

        def interrupting(signum, frame):
            calls.append((signum, frame))
            if len(calls) == 1:
                # Stops that arrive meanwhile join the queue, including another of this one.
                queue[signal.SIGHUP] = "arrived"
                queue[signal.SIGINT] = "again"
                raise KeyboardInterrupt

        def record(signum, frame):
            calls.append((signum, frame))

        handlers = {signal.SIGINT: interrupting, signal.SIGTERM: record, signal.SIGHUP: record}
        with self.assertRaises(KeyboardInterrupt):
            replay(queue, handlers)
        self.assertEqual(calls, [
            (signal.SIGINT, "held"), (signal.SIGTERM, "held"), (signal.SIGHUP, "arrived"), (signal.SIGINT, "again"),
        ])
        self.assertEqual(queue, {})

    def test_fatal_handoff_restores_stop_handlers_when_a_signal_handler_raises(self):
        # In library mode, Python's SIGINT handler is back in place before render resets the fatal
        # defaults, so a SIGINT can raise from signal.signal or pthread_sigmask during the handoff.
        original_signal = signal.signal
        original_mask = signal.pthread_sigmask
        fatal = {signal.SIGTERM, signal.SIGHUP}
        starting_mask = original_mask(signal.SIG_BLOCK, [])
        for step in ("reset", "block"):
            with self.subTest(step=step), contextlib.ExitStack() as stack:
                for signum in fatal:
                    stack.callback(original_signal, signum, original_signal(signum, signal.SIG_DFL))
                events = []
                stack.enter_context(self.interrupting_handler(signal.SIGINT, events))
                interrupted = []

                def set_handler(signum, handler):
                    if step == "reset" and not interrupted and (signum, handler) == (signal.SIGTERM, signal.SIG_DFL):
                        interrupted.append(signum)
                        # A pending handler runs before signal.signal changes anything.
                        signal.raise_signal(signal.SIGINT)
                    return original_signal(signum, handler)

                def change_mask(how, mask):
                    previous = original_mask(how, mask)
                    if step == "block" and not interrupted and how == signal.SIG_BLOCK and set(mask) == fatal:
                        interrupted.append(how)
                        # A pending handler runs after pthread_sigmask changes the mask.
                        signal.raise_signal(signal.SIGINT)
                    return previous

                with mock.patch.object(signal, "signal", set_handler):
                    with mock.patch.object(signal, "pthread_sigmask", change_mask):
                        with self.assertRaises(KeyboardInterrupt):
                            self.run_render()

                self.assertTrue(interrupted)
                self.assertEqual(events, ["SIGINT"])
                for signum in fatal:
                    self.assertEqual(signal.getsignal(signum), signal.SIG_DFL, signal.Signals(signum).name)
                self.assertEqual(original_mask(signal.SIG_BLOCK, []), starting_mask)
                self.assert_provenance_rebuilt()

    def test_failed_collector_install_does_not_restore_an_unmodified_handler(self):
        original_signal = signal.signal
        previous_term = original_signal(signal.SIGTERM, signal.SIG_DFL)
        self.addCleanup(original_signal, signal.SIGTERM, previous_term)
        original_int = signal.getsignal(signal.SIGINT)
        term_calls = []

        def set_handler(signum, handler):
            if signum == signal.SIGTERM:
                term_calls.append(handler)
                if handler != signal.SIG_DFL:
                    raise ValueError("collector rejected")
            return original_signal(signum, handler)

        with mock.patch.object(signal, "signal", set_handler):
            with self.assertRaisesRegex(ValueError, "collector rejected"):
                self.run_render()

        self.assertEqual(len(term_calls), 1)
        self.assertIs(signal.getsignal(signal.SIGINT), original_int)
        self.assertEqual(signal.getsignal(signal.SIGTERM), signal.SIG_DFL)
        self.assertEqual(self.manifest.read_text(encoding="utf-8"), "{")
        self.assertFalse(self.temporary_outputs())

    @unittest.skipUnless(
        any(importlib.util.find_spec(name) for name in (
            "concurrent.interpreters", "_interpreters", "_xxsubinterpreters",
        )),
        "requires subinterpreter support",
    )
    def test_render_rejects_subinterpreters_before_native_work(self):
        probe = f"""
from pathlib import Path
import runpy
from types import SimpleNamespace

render = runpy.run_path({str(ROOT / 'tools/shader_gallery.py')!r})['render']

def reject_native(*args):
    raise AssertionError('render started native work in a subinterpreter')

render.__globals__['stage_render'] = reject_native
try:
    render(Path({str(self.root)!r}), {self.index!r}, SimpleNamespace(shader=None))
except ValueError as error:
    assert str(error) == 'render must run in the main interpreter so it can defer stop signals during publication'
else:
    raise AssertionError('render accepted a subinterpreter')
"""
        run_probe = f"""
try:
    from concurrent import interpreters
except ImportError:
    # Python 3.13 has _interpreters, and earlier versions _xxsubinterpreters.
    try:
        import _interpreters as interpreters
    except ImportError:
        import _xxsubinterpreters as interpreters
    interpreter = interpreters.create()
    try:
        # Python 3.13 returns a failure summary, and earlier versions raise.
        failure = interpreters.run_string(interpreter, {probe!r})
        if failure is not None:
            raise SystemExit(str(failure))
    finally:
        interpreters.destroy(interpreter)
else:
    interpreter = interpreters.create()
    try:
        interpreter.exec({probe!r})
    finally:
        interpreter.close()
"""
        result = self.run_process([sys.executable, "-I", "-B", "-c", run_probe], capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(self.manifest.read_text(encoding="utf-8"), "{")

    def test_render_requires_the_main_thread_before_native_work(self):
        errors = []

        def render_in_thread():
            try:
                self.run_render()
            except ValueError as error:
                errors.append(str(error))

        worker = threading.Thread(target=render_in_thread)
        worker.start()
        worker.join(10)

        self.assertFalse(worker.is_alive())
        self.assertEqual(errors, ["render must run in the main thread so it can defer stop signals during publication"])
        self.native.assert_not_called()
        self.assertEqual(self.manifest.read_text(encoding="utf-8"), "{")

    def test_render_ignores_a_closed_stderr_pipe_before_native_work(self):
        # setUp leaves corrupt provenance, so a full render warns before native work that it will rebuild it.
        reader, writer = os.pipe()
        os.close(reader)
        with io.TextIOWrapper(os.fdopen(writer, "wb", buffering=0), write_through=True) as stderr:
            self.run_render(stderr=stderr)

        self.native.assert_called()
        self.assert_provenance_rebuilt()

    @staticmethod
    def detached_text():
        stream = io.TextIOWrapper(io.BytesIO(), encoding="utf-8")
        stream.detach()
        return stream

    def test_stream_checks_treat_a_stderr_without_a_buffer_as_blocking(self):
        # Reading the buffer of either wrapper raises ValueError.
        for state, stream in (
            ("detached", self.detached_text()), ("uninitialized", io.TextIOWrapper.__new__(io.TextIOWrapper)),
        ):
            with self.subTest(stream=state):
                self.assertFalse(GALLERY["in_memory_stream"](stream))
                self.assertFalse(GALLERY["output_cannot_block"](stream))
                with mock.patch.object(sys, "stderr", stream):
                    self.assertEqual(GALLERY["prepare_publication_stderr"](), (stream, None, False))

    def test_render_succeeds_with_a_detached_stderr(self):
        # setUp leaves corrupt provenance, so a full render warns before native work that it will rebuild it.
        self.run_render(stderr=self.detached_text())

        self.native.assert_called()
        self.assert_provenance_rebuilt()

    def test_render_returns_after_a_stop_when_stderr_is_detached_during_publication(self):
        self.prepare_partial_install()
        delivered = []
        prepare = self.render.__globals__["prepare_publication_stderr"]

        def record(signum, frame):
            delivered.append(signum)

        def detach_after_prepare():
            warning_output = prepare()
            # Render now finds stderr replaced, so it checks whether a direct write could block.
            sys.stderr = self.detached_text()
            return warning_output

        with contextlib.ExitStack() as stack:
            stack.callback(signal.signal, signal.SIGTERM, signal.signal(signal.SIGTERM, record))
            stack.enter_context(self.recovered_preview_rename(stop=signal.SIGTERM))
            stack.enter_context(mock.patch.dict(self.render.__globals__, {
                "prepare_publication_stderr": detach_after_prepare,
            }))
            self.run_render()

        self.assertEqual(delivered, [signal.SIGTERM])
        self.assert_provenance_rebuilt()

    CLI_RENDER_PROBE = r"""
import argparse
import errno
import io
import os
from pathlib import Path
import runpy
import signal
import socket
import stat
import subprocess
import sys
import threading

path, checkout, descriptor, phase, signum = sys.argv[1:]
control = socket.socket(fileno=int(descriptor))
signum = signal.Signals(int(signum))
signal.signal(signum, signal.default_int_handler if signum == signal.SIGINT else signal.SIG_DFL)
main = runpy.run_path(path)["main"]
gallery = main.__globals__
gallery["__file__"] = str(Path(checkout) / "tools/shader_gallery.py")
returning_stop = phase.startswith("warning-fallback-returning-")

if phase in ("warning-buffered", "flush-blocked"):
    sys.stderr = open(2, "w", encoding="utf-8", closefd=False)
    sys.stderr.write("earlier buffered diagnostic\n")
    if phase == "flush-blocked":
        original_prepare = gallery["prepare_publication_stderr"]

        def prepare_after_marker():
            # Render flushes the buffered diagnostic next, before taking the publication lock.
            control.sendall(b"p")
            return original_prepare()

        gallery["prepare_publication_stderr"] = prepare_after_marker
elif phase.startswith("warning-fallback-"):
    if returning_stop:
        def handle_sigterm(received, frame):
            control.sendall(b"s")

        signal.signal(signal.SIGTERM, handle_sigterm)
    if phase.endswith(("-spawn", "-tee")):
        def reject_warning_writer(*args, **kwargs):
            raise OSError(errno.EAGAIN, "Resource temporarily unavailable")

        subprocess.Popen = reject_warning_writer
    else:
        class DescriptorlessStderr(io.TextIOBase):
            def write(self, text):
                return sys.__stderr__.write(text)

            def flush(self):
                sys.__stderr__.flush()

        sys.stderr = DescriptorlessStderr()

    if phase.endswith("-tee"):
        class TeeStderr(io.TextIOBase):
            def fileno(self):
                return sys.__stderr__.fileno()

            def write(self, text):
                sys.__stderr__.write(text)
                os.write(1, text.encode("utf-8"))
                return len(text)

        sys.stderr = TeeStderr()

    original_warn = gallery["warn"]

    def warn_from_fallback(message):
        control.sendall(b"f")
        original_warn(message)

    gallery["warn"] = warn_from_fallback
elif phase == "render-error":
    (Path(checkout) / "index.json").write_text("{", encoding="utf-8")
    original_print_message = argparse.ArgumentParser._print_message

    def announce_error(parser, message, file=None):
        if message and message.startswith("shader gallery:"):
            control.sendall(b"e")
        return original_print_message(parser, message, file)

    argparse.ArgumentParser._print_message = announce_error
elif phase.startswith("stdout-flush"):
    class AnnouncedFlush(io.TextIOWrapper):
        announced = False

        def flush(self):
            if not self.announced:
                self.announced = True
                control.sendall(b"o")
            super().flush()

    unbuffered = phase.endswith("-unbuffered")
    sys.stdout = AnnouncedFlush(
        open(1, "wb", buffering=0 if unbuffered else -1, closefd=False), encoding="utf-8",
        write_through=unbuffered, line_buffering=phase.endswith("-line-buffered"),
    )
elif phase == "warning-mask-raises":
    def raise_from_handler(received, frame):
        raise RuntimeError("mask restore interrupted")

    signal.signal(signal.SIGUSR1, raise_from_handler)
elif phase in ("warning", "warning-slow"):
    if phase == "warning-slow":
        # Shorten the time render allows after a stop, so the test can outlast it quickly.
        gallery["STOP_WARNING_TIMEOUT"] = 0.1
    original_popen = subprocess.Popen

    def pause_warning_writer(command, **kwargs):
        # Pause in the real child before it writes to the renderer's stderr pipe.
        fd = control.fileno()
        pause = f"import os\nos.write({fd}, b'w')\nassert os.read({fd}, 1) == b'g'\n"
        return original_popen([*command[:-1], pause + command[-1]], pass_fds=(fd,), **kwargs)

    subprocess.Popen = pause_warning_writer
elif phase == "sigterm-handoff-reset-error":
    original_signal = signal.signal
    original_signal(signal.SIGINT, signal.default_int_handler)
    original_signal(signal.SIGHUP, signal.SIG_DFL)
    original_mask = signal.pthread_sigmask(signal.SIG_BLOCK, [])
    restore_attempts = []

    def reject_term_reset(received, handler):
        if received == signal.SIGTERM and handler == signal.SIG_DFL:
            restore_attempts.append(received)
            raise RuntimeError(f"failed SIGTERM reset {len(restore_attempts)}")
        return original_signal(received, handler)

    def reject_replay(received):
        raise AssertionError("replayed a signal whose handler was not reset")

    signal.signal = reject_term_reset
    signal.raise_signal = reject_replay
elif phase == "fatal-handoff-partial-reset":
    original_signal = signal.signal
    original_signal(signal.SIGHUP, signal.SIG_DFL)

    def reject_hup_reset(received, handler):
        if received == signal.SIGHUP and handler == signal.SIG_DFL:
            raise RuntimeError("failed SIGHUP reset")
        return original_signal(received, handler)

    signal.signal = reject_hup_reset
elif phase.startswith("sigint-handoff"):
    original_signal = signal.signal

    def send_sigint_during_handoff(received, handler):
        if received == signal.SIGINT and handler == signal.SIG_DFL:
            signal.raise_signal(signal.SIGINT)
        return original_signal(received, handler)

    signal.signal = send_sigint_during_handoff
elif phase.startswith("mixed-handlers"):
    def handle_sigterm(received, frame):
        os.write(1, b"custom SIGTERM handler ran\n")
        if phase == "mixed-handlers-raising":
            raise RuntimeError("SIGTERM handler raised")

    signal.signal(signal.SIGTERM, handle_sigterm)

def pause():
    control.sendall(b"r")
    if control.recv(1) != b"g":
        raise RuntimeError("render probe lost its control connection")

def stage(root, shader_ids, preview_times, records, scratch):
    # CPython leaves sys.stderr None when descriptor 2 is closed at startup.
    if sys.stderr is None and not (
        os.path.samestat(os.fstat(2), os.stat(os.devnull)) and os.get_inheritable(2)
    ):
        raise RuntimeError("native tools would not inherit the null device as stderr")
    if phase in ("native", "lock", "recover", "flush-blocked") or phase.startswith("stdout-flush"):
        pause()
    for shader_id in shader_ids:
        preview = scratch / f"{shader_id}.webp"
        preview.write_bytes(b"encoded still")
        records[shader_id] = {
            "sourceSha256": "a" * 64,
            "previewSha256": gallery["file_hash"](preview),
            "timeSeconds": gallery["DEFAULT_TIME"],
        }

gallery["stage_render"] = stage
if phase in ("rename", "unrecorded", "sync", "sigint-handoff-blocked"):
    # While paused, only the worker can receive the parent's process-directed signal.
    if phase == "sigint-handoff-blocked":
        signal.pthread_sigmask(signal.SIG_BLOCK, {signum})
    worker_ready = threading.Event()
    worker_exit = threading.Event()

    def worker():
        signal.pthread_sigmask(signal.SIG_UNBLOCK, {signum})
        worker_ready.set()
        worker_exit.wait()

    threading.Thread(target=worker, daemon=True).start()
    if not worker_ready.wait(5):
        raise RuntimeError("render probe worker did not start")

    def pause_publication():
        old_mask = signal.pthread_sigmask(signal.SIG_BLOCK, {signum})
        try:
            pause()
        finally:
            signal.pthread_sigmask(signal.SIG_SETMASK, old_mask)

if phase in (
    "rename", "unrecorded", "sigterm-handoff-reset-error", "fatal-handoff-partial-reset",
) or phase.startswith(("warning", "sigint-handoff", "mixed-handlers")):
    original_replace = os.replace

    def replace(source, destination, **kwargs):
        fail_provenance = phase == "unrecorded" or (phase.startswith("warning") and not returning_stop)
        if fail_provenance and destination == "preview-provenance.json":
            raise OSError(errno.EIO, "I/O error", source)
        original_replace(source, destination, **kwargs)
        if destination == "aurora.webp":
            if phase == "sigint-handoff-repeat":
                signal.raise_signal(signal.SIGINT)
            elif phase == "warning-mask-raises":
                signal.pthread_sigmask(signal.SIG_BLOCK, {signal.SIGUSR1})
                signal.raise_signal(signal.SIGUSR1)
            elif phase.startswith("mixed-handlers") or phase == "fatal-handoff-partial-reset":
                signal.raise_signal(signal.SIGTERM)
                signal.raise_signal(signal.SIGHUP)
            if phase in ("rename", "unrecorded"):
                pause_publication()
            else:
                pause()
            if returning_stop:
                raise FileNotFoundError(errno.ENOENT, "No such file or directory", source)

    os.replace = replace
elif phase == "recover":
    original_replace = os.replace

    def replace(source, destination, **kwargs):
        original_replace(source, destination, **kwargs)
        if destination == "aurora.webp":
            raise FileNotFoundError(errno.ENOENT, "No such file or directory", source)

    os.replace = replace
elif phase == "sync":
    original_sync = gallery["sync_descriptor"]

    def sync(descriptor):
        if not stat.S_ISDIR(os.fstat(descriptor).st_mode):
            return original_sync(descriptor)
        pause_publication()
        original_sync(descriptor)
        control.sendall(b"s")

    gallery["sync_descriptor"] = sync
elif phase == "lock":
    original_wait = gallery["wait_for_render_lock"]

    def wait(descriptor):
        control.sendall(b"w")
        original_wait(descriptor)

    gallery["wait_for_render_lock"] = wait

sys.argv = [path, "render"]
if phase == "render-error":
    pause()
try:
    main()
except RuntimeError as error:
    if phase == "warning-mask-raises" and str(error) == "mask restore interrupted":
        raise SystemExit(17)
    if phase != "sigterm-handoff-reset-error" or str(error) != "failed SIGTERM reset 1":
        raise
    assert restore_attempts == [signal.SIGTERM] * 3
    assert signal.getsignal(signal.SIGHUP) == signal.SIG_DFL
    assert signal.getsignal(signal.SIGINT) is signal.default_int_handler
    assert signal.pthread_sigmask(signal.SIG_BLOCK, []) == original_mask
    raise SystemExit(18)
"""

    @staticmethod
    def fill_output_pipe(writer):
        previous = os.get_blocking(writer)
        os.set_blocking(writer, False)
        try:
            for chunk in (b"x" * 4096, b"x"):
                with contextlib.suppress(BlockingIOError):
                    while True:
                        os.write(writer, chunk)
        finally:
            os.set_blocking(writer, previous)

    @contextlib.contextmanager
    def paused_render_cli(
        self, phase, signum, *, full_output=False, capture_stdout=False, stdout=None, stderr=None,
    ):
        """Run the CLI until it pauses.

        Stdout can be "closed". Stderr can be a descriptor, "pipe", "closed" or "absent".
        """
        (self.root / "index.json").write_text(
            json.dumps({**self.index, "defaultShaderID": self.index["shaders"][0]}), encoding="utf-8",
        )
        with contextlib.ExitStack() as connections:
            parent, child = socket.socketpair()
            connections.enter_context(parent)
            connections.enter_context(child)
            parent.settimeout(5)
            output = subprocess.DEVNULL
            if full_output:
                reader, output = os.pipe()
                connections.callback(os.close, reader)
                connections.callback(os.close, output)
                self.fill_output_pipe(output)
            error_output = stderr if isinstance(stderr, int) else output
            if stderr == "pipe":
                error_output = subprocess.PIPE
            elif stderr == "closed":
                reader, error_output = os.pipe()
                os.close(reader)
                connections.callback(os.close, error_output)
            standard_output = subprocess.PIPE if capture_stdout else output
            if stdout == "closed":
                reader, standard_output = os.pipe()
                os.close(reader)
                connections.callback(os.close, standard_output)

            command = [
                sys.executable, "-I", "-B", "-c", self.CLI_RENDER_PROBE,
                str(ROOT / "tools/shader_gallery.py"), str(self.root), str(child.fileno()), phase, str(int(signum)),
            ]
            if stderr == "absent":
                # CPython must see fd 2 closed at startup to initialize sys.stderr to None.
                command = [
                    sys.executable, "-I", "-B", "-c",
                    "import os, sys\nos.close(2)\nos.execv(sys.executable, sys.argv[1:])",
                    *command,
                ]
            process = subprocess.Popen(
                command, pass_fds=(child.fileno(),), stdout=standard_output, stderr=error_output,
            )
            child.close()
            try:
                self.assertEqual(parent.recv(1), b"r", process.poll())
                yield process, parent
            finally:
                if process.poll() is None:
                    process.kill()
                process.wait(timeout=5)
                if process.stderr is not None:
                    process.stderr.close()
                if process.stdout is not None:
                    process.stdout.close()

    def test_cli_finishes_publication_before_stopping_with_full_output_pipes(self):
        for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            with self.subTest(signal=signum.name):
                self.prepare_partial_install()
                with self.paused_render_cli("rename", signum, full_output=True) as (process, control):
                    process.send_signal(signum)
                    with self.assertRaises(subprocess.TimeoutExpired):
                        process.wait(timeout=0.1)
                    control.sendall(b"g")
                    self.assertEqual(process.wait(timeout=5), -signum)
                self.assert_provenance_rebuilt()
                self.assertEqual(list((self.root / ".cache/gallery").iterdir()), [])
                probe = self.probe_lock()
                self.assertEqual(probe.returncode, 0, probe.stderr)

    def test_cli_waits_for_final_directory_sync_before_stopping(self):
        self.prepare_partial_install()
        with self.paused_render_cli("sync", signal.SIGTERM) as (process, control):
            process.send_signal(signal.SIGTERM)
            with self.assertRaises(subprocess.TimeoutExpired):
                process.wait(timeout=0.1)
            self.assert_provenance_rebuilt()
            probe = self.probe_lock()
            self.assertEqual(probe.returncode, self.LOCK_BUSY_EXIT, probe.stderr)
            control.sendall(b"g")
            self.assertEqual(control.recv(1), b"s")
            self.assertEqual(process.wait(timeout=5), -signal.SIGTERM)
        self.assertEqual(list((self.root / ".cache/gallery").iterdir()), [])
        probe = self.probe_lock()
        self.assertEqual(probe.returncode, 0, probe.stderr)

    def test_cli_stops_promptly_during_native_work_and_publication_lock_wait(self):
        self.prepare_partial_install()
        original = self.gallery_snapshot()
        with self.paused_render_cli("native", signal.SIGINT) as (process, _):
            process.send_signal(signal.SIGINT)
            self.assertEqual(process.wait(timeout=5), -signal.SIGINT)
        self.assertEqual(self.gallery_snapshot(), original)

        # Taking the lock after native work makes render wait for it in publication, not in its earlier check.
        with self.paused_render_cli("lock", signal.SIGINT) as (process, control):
            with self.lock.open("r+b") as lock:
                fcntl.flock(lock, fcntl.LOCK_EX)
                control.sendall(b"g")
                self.assertEqual(control.recv(1), b"w")
                with self.assertRaises(subprocess.TimeoutExpired):
                    process.wait(timeout=0.1)
                process.send_signal(signal.SIGINT)
                self.assertEqual(process.wait(timeout=5), -signal.SIGINT)
        self.assertEqual(self.gallery_snapshot(), original)

    UNRECORDED_WARNING = (
        "shader gallery warning: Installed gallery/previews/aurora.webp, gallery/previews/waves.webp, "
        "gallery/previews/starfield.webp but could not record them in gallery/preview-provenance.json: "
    )

    def test_cli_reports_unrecorded_stills_before_stopping(self):
        warning = self.UNRECORDED_WARNING
        for signum in (signal.SIGINT, signal.SIGTERM, signal.SIGHUP):
            # With full output pipes, render gives up on the warning rather than delaying the stop.
            for full_output in (False, True):
                with self.subTest(signal=signum.name, full_output=full_output):
                    self.prepare_partial_install()
                    stderr = None if full_output else "pipe"
                    with self.paused_render_cli(
                        "unrecorded", signum, full_output=full_output, stderr=stderr,
                    ) as (process, control):
                        process.send_signal(signum)
                        with self.assertRaises(subprocess.TimeoutExpired):
                            process.wait(timeout=0.1)
                        control.sendall(b"g")
                        self.assertEqual(process.wait(timeout=5), -signum)
                        if not full_output:
                            self.assertIn(warning, process.stderr.read().decode())
                    self.assertFalse(self.temporary_outputs())
                    self.assertEqual(list((self.root / ".cache/gallery").iterdir()), [])
                    probe = self.probe_lock()
                    self.assertEqual(probe.returncode, 0, probe.stderr)

    def test_cli_exit_status_ignores_a_closed_stderr_pipe(self):
        # The recovered rename warns, and the warning cannot be written.
        self.prepare_partial_install()
        with self.paused_render_cli("recover", signal.SIGINT, stderr="closed") as (process, control):
            control.sendall(b"g")
            self.assertEqual(process.wait(timeout=5), 0)
        self.assert_provenance_rebuilt()
        self.assertFalse(self.temporary_outputs())

    def test_cli_exit_status_ignores_a_closed_stdout_pipe(self):
        for mode in ("block-buffered", "line-buffered", "unbuffered"):
            with self.subTest(mode=mode):
                self.prepare_partial_install()
                with self.paused_render_cli(
                    f"stdout-flush-{mode}", signal.SIGINT, stdout="closed", stderr="pipe",
                ) as (process, control):
                    control.sendall(b"g")
                    self.assertEqual(control.recv(1), b"o")
                    self.assertEqual(process.wait(timeout=5), 0)
                    self.assertEqual(process.stderr.read(), b"")
                self.assert_provenance_rebuilt()
                self.assertFalse(self.temporary_outputs())

    def test_cli_status_ignores_a_stdout_pipe_closed_before_the_publication_lock_wait(self):
        # The wait notice is the first stdout write, after native work. A replaced lock then fails the render.
        for replace_lock in (False, True):
            with self.subTest(replace_lock=replace_lock):
                self.prepare_partial_install()
                original = self.gallery_snapshot()
                with self.paused_render_cli("lock", signal.SIGINT, stdout="closed", stderr="pipe") as (process, control):
                    try:
                        with self.lock.open("r+b") as lock:
                            fcntl.flock(lock, fcntl.LOCK_EX)
                            control.sendall(b"g")
                            self.assertEqual(control.recv(1), b"w")
                            if replace_lock:
                                self.lock.unlink()
                                self.lock.touch()
                        self.assertEqual(process.wait(timeout=5), 1 if replace_lock else 0)
                        error_output = process.stderr.read().decode()
                    finally:
                        self.lock.touch(exist_ok=True)
                if replace_lock:
                    # Text left buffered by the failed notice must not turn status 1 into 120 at exit.
                    self.assertIn("lock file was replaced", error_output)
                    self.assertNotIn("Exception ignored", error_output)
                    # The replacement lock file is empty too, so nothing in gallery/ changed.
                    self.assertEqual(self.gallery_snapshot(), original)
                else:
                    self.assertEqual(error_output, "")
                    self.assert_provenance_rebuilt()
                self.assertFalse(self.temporary_outputs())

    NATIVE_STDOUT_PROBE = """
import os
from pathlib import Path
import sys

args = sys.argv[1:]
if Path(sys.argv[0]).name == "cwebp":
    Path(args[args.index("-o") + 1]).write_bytes(b"encoded still")
elif args[:2] == ["library", "validate"]:
    assert "--compile" in args
    mode = os.environ["GALLERY_TEST_STDOUT"]
    if mode == "closes-during-native":
        print("Validation ready", file=sys.stderr, flush=True)
        if sys.stdin.buffer.read(1) != b"g":
            raise RuntimeError("Validation was not released")
    if mode == "native-failure":
        print("Native compiler failed", file=sys.stderr)
        raise SystemExit(2)
    # Native output need not be valid UTF-8.
    sys.stdout.buffer.write(b"Validated caf\\xe9 fixture library\\n")
elif args[:2] == ["library", "render"]:
    output = Path(args[args.index("--output-dir") + 1])
    output.mkdir()
    (output / "source.metal").write_bytes(b"rendered Metal source")
    (output / "frame.png").write_bytes(b"rendered frame")
    print(output / "frame.png")
else:
    raise SystemExit(f"Unexpected native arguments: {args}")
"""

    def test_cli_native_stdout_is_best_effort(self):
        self.index = {"shaders": ["aurora"], "defaultShaderID": "aurora"}
        (self.root / "index.json").write_text(json.dumps(self.index), encoding="utf-8")
        tools = self.root / "tools"
        tools.mkdir()
        gallery_cli = tools / "shader_gallery.py"
        shutil.copyfile(ROOT / "tools/shader_gallery.py", gallery_cli)
        (tools / "checker_bootstrap.py").write_text(
            'import sys\nassert sys.argv[1] == "verify-native"\n', encoding="utf-8",
        )
        for name in ("holodeck-shader-tool", "cwebp"):
            tool = tools / name
            tool.write_text(f"#!{sys.executable}\n{self.NATIVE_STDOUT_PROBE}", encoding="utf-8")
            tool.chmod(0o755)

        for mode in ("readable", "already-closed", "closes-during-native", "native-failure"):
            with self.subTest(stdout=mode), contextlib.ExitStack() as cleanup:
                self.manifest.write_text("{}", encoding="utf-8")
                self.preview.write_bytes(b"old still")
                original = self.gallery_snapshot()
                stdout = subprocess.PIPE
                if mode in ("already-closed", "native-failure"):
                    reader, writer = os.pipe()
                    os.close(reader)
                    stdout = cleanup.enter_context(os.fdopen(writer, "wb"))
                env = dict(os.environ, PATH=os.pathsep.join((str(tools), os.environ.get("PATH", ""))),
                           GALLERY_TEST_STDOUT=mode)
                process = cleanup.enter_context(subprocess.Popen(
                    [sys.executable, "-I", "-B", str(gallery_cli), "render"], env=env,
                    stdin=subprocess.PIPE, stdout=stdout, stderr=subprocess.PIPE,
                ))
                cleanup.callback(process.kill)
                release = None
                if mode == "closes-during-native":
                    self.assertTrue(select.select([process.stderr], [], [], 5)[0], "Native command did not start")
                    self.assertEqual(process.stderr.readline(), b"Validation ready\n")
                    process.stdout.close()
                    release = b"g"
                output, error = process.communicate(release, timeout=10)

                if mode == "native-failure":
                    self.assertEqual(process.returncode, 1, error)
                    self.assertIn(b"Native compiler failed", error)
                    self.assertIn(b"returned non-zero exit status 2", error)
                    self.assertNotIn(b"Exception ignored", error)
                    self.assertEqual(self.gallery_snapshot(), original)
                else:
                    self.assertEqual(process.returncode, 0, error)
                    self.assertEqual(error, b"")
                    self.assert_provenance_rebuilt()
                    if mode == "readable":
                        tool_path, validated, frame_path, rendered = output.splitlines()
                        self.assertEqual(
                            tool_path, os.fsencode(f"Using Holodeck shader tool: {tools / 'holodeck-shader-tool'}"),
                        )
                        self.assertEqual(validated, b"Validated caf\xe9 fixture library")
                        self.assertTrue(frame_path.endswith(b"/aurora/frame.png"))
                        self.assertEqual(
                            rendered, os.fsencode(f"Rendered 1 gallery stills in {self.preview.parent.resolve()}"),
                        )
                self.assertFalse(self.temporary_outputs())
                self.assertEqual(list((self.root / ".cache/gallery").iterdir()), [])

    def test_cli_exits_on_ctrl_c_while_flushing_a_full_stdout(self):
        # Python's flush at exit would ignore Ctrl-C, so the CLI flushes stdout itself.
        self.prepare_partial_install()
        with self.paused_render_cli(
            "stdout-flush", signal.SIGINT, full_output=True, stderr=subprocess.DEVNULL,
        ) as (process, control):
            control.sendall(b"g")
            self.assertEqual(control.recv(1), b"o")
            with self.assertRaises(subprocess.TimeoutExpired):
                process.wait(timeout=0.1)
            process.send_signal(signal.SIGINT)
            self.assertEqual(process.wait(timeout=2.5), -signal.SIGINT)
        self.assert_provenance_rebuilt()
        self.assertFalse(self.temporary_outputs())

    def test_cli_succeeds_with_stderr_descriptor_absent_at_startup(self):
        # Corrupt initial provenance warns before native work, and the recovered rename warns after publication.
        with self.paused_render_cli(
            "recover", signal.SIGINT, capture_stdout=True, stderr="absent",
        ) as (process, control):
            control.sendall(b"g")
            self.assertEqual(process.wait(timeout=5), 0)
            self.assertEqual(process.stdout.read().decode().splitlines(), [
                f"Rendered {len(self.index['shaders'])} gallery stills in {self.preview.parent.resolve()}",
            ])
        self.assert_provenance_rebuilt()
        self.assertFalse(self.temporary_outputs())

    def test_cli_stops_when_a_competing_writer_fills_stderr(self):
        for already_pending in (False, True):
            with self.subTest(already_pending=already_pending), contextlib.ExitStack() as pipe:
                self.prepare_partial_install()
                reader, writer = os.pipe()
                pipe.callback(os.close, reader)
                pipe.callback(os.close, writer)
                with self.paused_render_cli("warning", signal.SIGTERM, stderr=writer) as (process, control):
                    if already_pending:
                        process.send_signal(signal.SIGTERM)
                    control.sendall(b"g")
                    self.assertEqual(control.recv(1), b"w")
                    self.assertTrue(os.get_blocking(writer))
                    self.fill_output_pipe(writer)
                    if not already_pending:
                        process.send_signal(signal.SIGTERM)
                    control.sendall(b"g")
                    # Leave the pipe full until after exit. Allow scheduling overhead on CI.
                    self.assertEqual(process.wait(timeout=2.5), -signal.SIGTERM)
                    self.assertTrue(os.get_blocking(writer))
                self.assertFalse(self.temporary_outputs())
                self.assertEqual(list((self.root / ".cache/gallery").iterdir()), [])
                probe = self.probe_lock()
                self.assertEqual(probe.returncode, 0, probe.stderr)

    def test_cli_waits_for_slow_warning_output_without_a_stop(self):
        # The probe shortens the time render allows after a stop. Without a stop, render waits past it.
        self.prepare_partial_install()
        with self.paused_render_cli("warning-slow", signal.SIGTERM, stderr="pipe") as (process, control):
            control.sendall(b"g")
            self.assertEqual(control.recv(1), b"w")
            with self.assertRaises(subprocess.TimeoutExpired):
                process.wait(timeout=0.3)
            control.sendall(b"g")
            # The failed provenance rename makes render exit with status 1 after reporting the stills.
            self.assertEqual(process.wait(timeout=5), 1)
            self.assertIn(self.UNRECORDED_WARNING, process.stderr.read().decode())
        self.assertFalse(self.temporary_outputs())

    def test_cli_does_not_flush_buffered_stderr_while_deferring_a_stop(self):
        self.prepare_partial_install()
        with contextlib.ExitStack() as pipe:
            reader, writer = os.pipe()
            pipe.callback(os.close, reader)
            pipe.callback(os.close, writer)
            with self.paused_render_cli("warning-buffered", signal.SIGTERM, stderr=writer) as (process, control):
                self.fill_output_pipe(writer)
                process.send_signal(signal.SIGTERM)
                control.sendall(b"g")
                self.assertEqual(process.wait(timeout=2.5), -signal.SIGTERM)
            self.assertTrue(os.read(reader, 128).startswith(b"earlier buffered diagnostic\n"))
        self.assertFalse(self.temporary_outputs())

    def test_cli_warning_fallback_does_not_hold_a_stop(self):
        # With a full stderr, Ctrl-C must not leave a traceback blocked on the same pipe.
        for signum in (signal.SIGINT, signal.SIGTERM):
            for fallback in ("spawn", "descriptorless"):
                for already_pending in (False, True):
                    with self.subTest(signal=signum.name, fallback=fallback, already_pending=already_pending):
                        self.prepare_partial_install()
                        with self.paused_render_cli(
                            f"warning-fallback-{fallback}", signum, full_output=True,
                        ) as (process, control):
                            if already_pending:
                                process.send_signal(signum)
                            control.sendall(b"g")
                            if not already_pending:
                                self.assertEqual(control.recv(1), b"f")
                                with self.assertRaises(subprocess.TimeoutExpired):
                                    process.wait(timeout=0.1)
                                process.send_signal(signum)
                            self.assertEqual(process.wait(timeout=2.5), -signum)
                        self.assertFalse(self.temporary_outputs())

    def test_cli_warning_fallback_does_not_block_after_a_returning_stop_handler(self):
        for fallback in ("spawn", "descriptorless"):
            with self.subTest(fallback=fallback):
                self.prepare_partial_install()
                with self.paused_render_cli(
                    f"warning-fallback-returning-{fallback}", signal.SIGTERM, full_output=True,
                ) as (process, control):
                    process.send_signal(signal.SIGTERM)
                    control.sendall(b"g")
                    self.assertEqual(control.recv(1), b"s")
                    self.assertEqual(process.wait(timeout=2.5), 0)
                self.assert_provenance_rebuilt()
                self.assertFalse(self.temporary_outputs())

    def test_cli_warning_fallback_skips_a_stderr_tee_after_a_returning_stop_handler(self):
        self.prepare_partial_install()
        # The tee reports the log's descriptor, but also writes to the full stdout pipe.
        with tempfile.TemporaryFile("w+", encoding="utf-8") as log:
            with self.paused_render_cli(
                "warning-fallback-returning-tee", signal.SIGTERM, full_output=True, stderr=log.fileno(),
            ) as (process, control):
                process.send_signal(signal.SIGTERM)
                control.sendall(b"g")
                self.assertEqual(control.recv(1), b"s")
                self.assertEqual(process.wait(timeout=2.5), 0)
            log.seek(0)
            self.assertNotIn(self.RECOVERED_WARNING, log.read())
        self.assert_provenance_rebuilt()
        self.assertFalse(self.temporary_outputs())

    def test_cli_exits_on_ctrl_c_while_reporting_a_render_error(self):
        with self.paused_render_cli("render-error", signal.SIGINT, full_output=True) as (process, control):
            control.sendall(b"g")
            self.assertEqual(control.recv(1), b"e")
            with self.assertRaises(subprocess.TimeoutExpired):
                process.wait(timeout=0.1)
            process.send_signal(signal.SIGINT)
            self.assertEqual(process.wait(timeout=2.5), -signal.SIGINT)

        with self.paused_render_cli("render-error", signal.SIGINT, stderr="pipe") as (process, control):
            control.sendall(b"g")
            self.assertEqual(control.recv(1), b"e")
            self.assertEqual(process.wait(timeout=2.5), 1)
            self.assertIn(b"shader gallery: index.json:", process.stderr.read())

    def test_cli_reports_a_render_error_with_status_1_when_stderr_is_closed(self):
        # argparse ignores the failed write, but its text stays buffered for the flush at exit.
        with self.paused_render_cli("render-error", signal.SIGINT, stderr="closed") as (process, control):
            control.sendall(b"g")
            self.assertEqual(control.recv(1), b"e")
            self.assertEqual(process.wait(timeout=5), 1)

    def test_cli_exits_on_ctrl_c_while_flushing_buffered_stderr_before_publication(self):
        self.prepare_partial_install()
        original = self.gallery_snapshot()
        with contextlib.ExitStack() as pipe:
            reader, writer = os.pipe()
            pipe.callback(os.close, reader)
            pipe.callback(os.close, writer)
            with self.paused_render_cli("flush-blocked", signal.SIGINT, stderr=writer) as (process, control):
                self.fill_output_pipe(writer)
                control.sendall(b"g")
                self.assertEqual(control.recv(1), b"p")
                with self.assertRaises(subprocess.TimeoutExpired):
                    process.wait(timeout=0.1)
                process.send_signal(signal.SIGINT)
                self.assertEqual(process.wait(timeout=2.5), -signal.SIGINT)
        self.assertEqual(self.gallery_snapshot(), original)
        self.assertEqual(list((self.root / ".cache/gallery").iterdir()), [])

    def test_cli_delivers_a_held_fatal_signal_whose_reset_succeeded(self):
        # Held signals are collected in signal-number order, so SIGHUP comes first. Its reset always fails.
        self.prepare_partial_install()
        with self.paused_render_cli("fatal-handoff-partial-reset", signal.SIGTERM) as (process, control):
            control.sendall(b"g")
            self.assertEqual(process.wait(timeout=5), -signal.SIGTERM)
        self.assert_provenance_rebuilt()
        self.assertFalse(self.temporary_outputs())

    def test_mask_restore_exception_propagates_even_when_warning_output_is_blocked(self):
        for full_output in (False, True):
            with self.subTest(full_output=full_output):
                self.prepare_partial_install()
                with self.paused_render_cli(
                    "warning-mask-raises", signal.SIGTERM, full_output=full_output,
                    stderr=None if full_output else "pipe",
                ) as (process, control):
                    control.sendall(b"g")
                    self.assertEqual(process.wait(timeout=2.5), 17)
                    if not full_output:
                        self.assertIn(self.UNRECORDED_WARNING, process.stderr.read().decode())
                self.assertFalse(self.temporary_outputs())

    def test_cli_finishes_signal_cleanup_when_a_fatal_reset_keeps_failing(self):
        self.prepare_partial_install()
        with self.paused_render_cli("sigterm-handoff-reset-error", signal.SIGTERM) as (process, control):
            process.send_signal(signal.SIGTERM)
            control.sendall(b"g")
            self.assertEqual(process.wait(timeout=2.5), 18)
        self.assert_provenance_rebuilt()
        self.assertFalse(self.temporary_outputs())

    def test_cli_exits_by_first_or_repeated_sigint_during_handoff(self):
        for phase in ("sigint-handoff-first", "sigint-handoff-repeat", "sigint-handoff-blocked"):
            with self.subTest(phase=phase):
                self.prepare_partial_install()
                with self.paused_render_cli(phase, signal.SIGINT, full_output=True) as (process, control):
                    if phase == "sigint-handoff-blocked":
                        process.send_signal(signal.SIGINT)
                        with self.assertRaises(subprocess.TimeoutExpired):
                            process.wait(timeout=0.1)
                    control.sendall(b"g")
                    self.assertEqual(process.wait(timeout=2.5), -signal.SIGINT)
                self.assert_provenance_rebuilt()
                self.assertFalse(self.temporary_outputs())

    def test_cli_delivers_callable_before_fatal_default(self):
        for phase in ("mixed-handlers", "mixed-handlers-raising"):
            with self.subTest(phase=phase):
                self.prepare_partial_install()
                with self.paused_render_cli(phase, signal.SIGHUP, capture_stdout=True) as (process, control):
                    control.sendall(b"g")
                    self.assertEqual(process.wait(timeout=5), -signal.SIGHUP)
                    self.assertEqual(process.stdout.read(), b"custom SIGTERM handler ran\n")
                self.assert_provenance_rebuilt()
                self.assertFalse(self.temporary_outputs())

    def test_rename_reporting_an_error_after_taking_effect_continues(self):
        original_replace = os.replace
        for name, path in (
            ("aurora.webp", "gallery/previews/aurora.webp"),
            ("preview-provenance.json", "gallery/preview-provenance.json"),
        ):
            with self.subTest(destination=name):
                self.prepare_partial_install()
                warnings = []

                def replace(source, destination, **kwargs):
                    original_replace(source, destination, **kwargs)
                    if destination == name:
                        # A retried network request finds the staged file already moved.
                        raise FileNotFoundError(errno.ENOENT, "No such file or directory", source)

                with mock.patch.object(os, "replace", replace):
                    with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                        self.run_render()

                self.assert_provenance_rebuilt()
                self.assertFalse(self.temporary_outputs())
                self.assertEqual(len(warnings), 1, warnings)
                self.assertTrue(
                    warnings[0].startswith(f"{path}: rename reported an error after it took effect: "), warnings,
                )

    def test_rename_recovery_succeeds_with_a_closed_stderr_pipe(self):
        original_replace = os.replace
        for name in (self.preview.name, self.manifest.name):
            with self.subTest(destination=name):
                self.prepare_partial_install()

                def replace(source, destination, **kwargs):
                    original_replace(source, destination, **kwargs)
                    if destination == name:
                        raise FileNotFoundError(errno.ENOENT, "No such file or directory", source)

                reader, writer = os.pipe()
                os.close(reader)
                with io.TextIOWrapper(os.fdopen(writer, "wb", buffering=0), write_through=True) as stderr:
                    with mock.patch.object(os, "replace", replace):
                        self.run_render(stderr=stderr)

                self.assert_provenance_rebuilt()
                self.assertFalse(self.temporary_outputs())

    def test_rename_error_is_raised_when_the_destination_cannot_be_checked(self):
        self.prepare_partial_install()
        original_provenance = self.manifest.read_bytes()
        original_replace = os.replace
        original_stat = os.stat
        failed = False

        def replace(source, destination, **kwargs):
            nonlocal failed
            original_replace(source, destination, **kwargs)
            if destination == self.preview.name:
                failed = True
                raise FileNotFoundError(errno.ENOENT, "No such file or directory", source)

        def stat_entry(path, *, dir_fd=None, follow_symlinks=True):
            if failed and path == self.preview.name and dir_fd is not None:
                raise OSError(errno.EIO, "I/O error", path)
            return original_stat(path, dir_fd=dir_fd, follow_symlinks=follow_symlinks)

        with mock.patch.object(os, "replace", replace), mock.patch.object(os, "stat", stat_entry):
            with self.assertRaisesRegex(OSError, r"^gallery/previews/aurora\.webp: .*No such file or directory"):
                self.run_render()

        self.assertTrue(failed)
        self.assertEqual(self.manifest.read_bytes(), original_provenance)
        self.assertFalse(self.temporary_outputs())

    def test_render_rejects_a_missing_or_invalid_publication_lock_before_native_work(self):
        self.lock.unlink()
        for entry_type in ("missing", "symlink", "fifo", "directory"):
            with self.subTest(entry_type=entry_type):
                if entry_type == "symlink":
                    self.lock.symlink_to(self.preview)
                elif entry_type == "fifo":
                    os.mkfifo(self.lock)
                elif entry_type == "directory":
                    self.lock.mkdir()
                try:
                    original = self.gallery_snapshot()

                    with self.assertRaisesRegex(OSError, r"gallery/\.render\.lock") as caught:
                        self.run_render()

                    if entry_type == "missing":
                        self.assertIn(
                            "Wait for all gallery renders to exit, restore it from the checkout, then render again",
                            str(caught.exception),
                        )
                    self.native.assert_not_called()
                    self.assertEqual(self.gallery_snapshot(), original)
                finally:
                    if entry_type == "directory":
                        self.lock.rmdir()
                    else:
                        self.lock.unlink(missing_ok=True)

    def test_exclusive_lock_failure_stops_render_before_native_work(self):
        original = self.gallery_snapshot()
        original_flock = fcntl.flock
        for code in (errno.ENOTSUP, errno.ENOLCK, errno.EACCES):
            with self.subTest(errno=errno.errorcode[code]):
                def flock(descriptor, operation):
                    if operation & fcntl.LOCK_EX:
                        raise OSError(code, os.strerror(code))
                    return original_flock(descriptor, operation)

                with mock.patch.object(fcntl, "flock", flock):
                    with self.assertRaises(OSError) as caught:
                        self.run_render()

                self.assertEqual(caught.exception.errno, code)
                self.assertEqual(caught.exception.filename, "gallery/.render.lock")
                self.native.assert_not_called()
                self.assertEqual(self.gallery_snapshot(), original)

    def test_render_reuses_one_descriptor_with_the_required_access(self):
        original_open = os.open
        original_flock = fcntl.flock
        nonblocking = fcntl.LOCK_EX | fcntl.LOCK_NB
        for deny_write, require_write in ((False, True), (True, False), (True, True)):
            with self.subTest(deny_write=deny_write, require_write=require_write):
                opens = []
                attempts = []
                original = self.gallery_snapshot()

                def open_entry(path, flags, *args, **kwargs):
                    if path == self.lock.name:
                        self.assertFalse(flags & (os.O_CREAT | os.O_TRUNC))
                        opens.append(flags & os.O_ACCMODE)
                        if deny_write and opens[-1] == os.O_RDWR:
                            raise PermissionError(errno.EACCES, "Permission denied", path)
                    return original_open(path, flags, *args, **kwargs)

                def flock(descriptor, operation):
                    attempts.append((descriptor, operation))
                    access = fcntl.fcntl(descriptor, fcntl.F_GETFL) & os.O_ACCMODE
                    if require_write and access == os.O_RDONLY and operation & fcntl.LOCK_EX:
                        raise OSError(errno.EBADF, "Exclusive locking requires a write-capable descriptor")
                    return original_flock(descriptor, operation)

                with mock.patch.object(os, "open", open_entry), mock.patch.object(fcntl, "flock", flock):
                    if deny_write and require_write:
                        with self.assertRaisesRegex(OSError, r"gallery/\.render\.lock"):
                            self.run_render()
                        self.native.assert_not_called()
                        self.assertEqual(self.gallery_snapshot(), original)
                        self.assertEqual([operation for _, operation in attempts], [nonblocking])
                    else:
                        self.run_render()
                        self.assert_provenance_rebuilt()
                        self.assertEqual([operation for _, operation in attempts], [
                            nonblocking, fcntl.LOCK_UN, nonblocking,
                        ])
                        self.assertEqual(len({descriptor for descriptor, _ in attempts}), 1)

                self.assertEqual(opens, [os.O_RDWR, os.O_RDONLY] if deny_write else [os.O_RDWR])

    def test_full_render_warns_before_native_work_when_rebuilding_provenance(self):
        rebuild = "Rebuilding preview provenance with a full render."
        for changed_during_native in (False, True):
            with self.subTest(changed_during_native=changed_during_native):
                self.manifest.write_text("{", encoding="utf-8")
                warnings = []
                before_native = []

                def native_work():
                    if before_native:
                        return
                    before_native.append(list(warnings))
                    if changed_during_native:
                        self.manifest.write_text('{"aurora": 1, "aurora": 2}', encoding="utf-8")

                with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                    self.run_render(during_native=native_work)

                self.assertEqual([message for message in before_native[0] if rebuild in message], [
                    "preview-provenance.json: Expecting property name enclosed in double quotes: "
                    f"line 1 column 2 (char 1). {rebuild}",
                ])
                rebuilds = [message for message in warnings if rebuild in message]
                if changed_during_native:
                    self.assertEqual(len(rebuilds), 2, warnings)
                    self.assertEqual(rebuilds[1], f"preview-provenance.json: duplicate key 'aurora'. {rebuild}")
                else:
                    self.assertEqual(len(rebuilds), 1, warnings)
                self.assert_provenance_rebuilt()

    def test_partial_install_names_pending_stills_without_records(self):
        prefix = "Recorded installed stills in gallery/preview-provenance.json: gallery/previews/aurora.webp. "
        cases = {
            "corrupt provenance": (
                "Missing or invalid provenance for gallery/previews/waves.webp, gallery/previews/starfield.webp. "
                "Render them again."
            ),
            "one record missing": (
                "Missing or invalid provenance for gallery/previews/starfield.webp. Render it again. "
                "Previous records for the other pending new or changed stills were preserved."
            ),
        }
        for case, outcome in cases.items():
            with self.subTest(case=case):
                records = self.prepare_partial_install()
                if case == "corrupt provenance":
                    self.manifest.write_text("{", encoding="utf-8")
                else:
                    del records["starfield"]
                    self.manifest.write_text(json.dumps(records), encoding="utf-8")
                warnings = []

                with self.restrict_previews(allow_new_entries=True):
                    with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                        with self.assertRaisesRegex(OSError, r"gallery/previews/waves\.webp: .*Operation not permitted"):
                            self.run_render()

                manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
                self.assertNotIn("starfield", manifest)
                if case == "corrupt provenance":
                    self.assertEqual(set(manifest), {"aurora", "nebula"})
                else:
                    self.assertEqual(manifest["waves"], records["waves"])
                recovery = [message for message in warnings if message.startswith("Recorded installed stills")]
                self.assertEqual(recovery, [prefix + outcome])

    def test_partial_install_names_pending_stills_with_malformed_records(self):
        records = self.prepare_partial_install()
        self.index["shaders"].extend(["kaleidoscope", "spectrum"])
        records["starfield"] = None
        records["kaleidoscope"] = {**records["waves"], "previewSha256": "malformed"}
        self.manifest.write_text(json.dumps(records), encoding="utf-8")
        warnings = []

        with self.restrict_previews(allow_new_entries=True):
            with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                with self.assertRaisesRegex(OSError, r"gallery/previews/waves\.webp: .*Operation not permitted"):
                    self.run_render()

        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(manifest["aurora"]["previewSha256"], GALLERY["file_hash"](self.preview))
        for shader_id in ("waves", "starfield", "kaleidoscope"):
            self.assertEqual(manifest[shader_id], records[shader_id])
        self.assertNotIn("spectrum", manifest)
        self.assertEqual([message for message in warnings if message.startswith("Recorded installed stills")], [
            "Recorded installed stills in gallery/preview-provenance.json: gallery/previews/aurora.webp. "
            "Missing or invalid provenance for gallery/previews/starfield.webp, gallery/previews/kaleidoscope.webp, "
            "gallery/previews/spectrum.webp. Render them again. Previous records for the other pending new or "
            "changed stills were preserved."
        ])

    def test_undeletable_staged_manifest_is_reported_once(self):
        self.prepare_partial_install()
        original_unlink = os.unlink
        warnings = []

        def unlink(path, *, dir_fd=None):
            if str(path).startswith(f".{self.manifest.name}."):
                try:
                    os.stat(path, dir_fd=dir_fd, follow_symlinks=False)
                except FileNotFoundError:
                    pass
                else:
                    raise PermissionError(errno.EPERM, "Operation not permitted", path)
            return original_unlink(path, dir_fd=dir_fd)

        # restrict_previews wraps the os.unlink it finds, so patch os.unlink first.
        with mock.patch.object(os, "unlink", unlink), self.restrict_previews(allow_new_entries=True):
            with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                with self.assertRaisesRegex(OSError, r"gallery/previews/waves\.webp: .*Operation not permitted"):
                    self.run_render()

        removals = [message for message in warnings if message.startswith("Could not remove temporary provenance file")]
        self.assertEqual(len(removals), 1, warnings)
        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(manifest["aurora"]["previewSha256"], GALLERY["file_hash"](self.preview))

    def test_no_temporary_output_exists_during_native_work(self):
        self.run_render(during_native=lambda: self.assertFalse(self.temporary_outputs()))

        self.assert_provenance_rebuilt()
        self.assertFalse(self.temporary_outputs())

    def test_provenance_reaches_disk_before_stills_and_its_directory_after_rename(self):
        gallery_inode = self.manifest.parent.stat().st_ino
        original_replace = os.replace
        events = []

        def sync(descriptor):
            info = os.fstat(descriptor)
            if stat.S_ISREG(info.st_mode):
                self.assertGreater(info.st_size, 0)
                events.append("sync provenance file")
            else:
                self.assertEqual(info.st_ino, gallery_inode)
                events.append("sync gallery")

        def replace(source, name, *, src_dir_fd, dst_dir_fd):
            events.append(f"replace {name}")
            return original_replace(source, name, src_dir_fd=src_dir_fd, dst_dir_fd=dst_dir_fd)

        with mock.patch.dict(self.render.__globals__, {"sync_descriptor": sync}):
            with mock.patch.object(os, "replace", side_effect=replace):
                self.run_render()

        self.assertEqual(events, [
            "sync provenance file",
            "replace aurora.webp",
            "replace waves.webp",
            f"replace {self.manifest.name}",
            "sync gallery",
        ])
        self.assert_provenance_rebuilt()

    def test_directory_sync_failure_warns_after_installing_outputs(self):
        warnings = []
        original_fcntl = fcntl.fcntl

        def full_sync(descriptor, command, *args):
            if command != fcntl.F_FULLFSYNC:
                return original_fcntl(descriptor, command, *args)
            if stat.S_ISDIR(os.fstat(descriptor).st_mode):
                raise OSError(errno.EIO, "I/O error")

        with mock.patch.object(fcntl, "F_FULLFSYNC", 51, create=True), mock.patch.object(fcntl, "fcntl", full_sync):
            with mock.patch.dict(self.render.__globals__, {"warn": warnings.append}):
                self.run_render()

        self.assert_provenance_rebuilt()
        self.assertTrue(any(
            message.startswith("Could not flush gallery/ to disk") and "I/O error" in message
            for message in warnings
        ), warnings)

    def test_sync_prefers_a_full_drive_flush(self):
        sync = GALLERY["sync_descriptor"]
        fcntl_module = SimpleNamespace(F_FULLFSYNC=51, fcntl=mock.Mock())

        with mock.patch.dict(sync.__globals__, {"fcntl": fcntl_module}):
            with mock.patch.object(os, "fsync") as fsync:
                sync(7)

        fcntl_module.fcntl.assert_called_once_with(7, 51)
        fsync.assert_not_called()

    def test_sync_retries_an_interrupted_full_drive_flush(self):
        sync = GALLERY["sync_descriptor"]
        full_sync = mock.Mock(side_effect=[InterruptedError(errno.EINTR, "Interrupted system call"), 0])
        fcntl_module = SimpleNamespace(F_FULLFSYNC=51, fcntl=full_sync)

        with mock.patch.dict(sync.__globals__, {"fcntl": fcntl_module}):
            with mock.patch.object(os, "fsync") as fsync:
                sync(7)

        fsync.assert_not_called()
        self.assertEqual(full_sync.call_args_list, [mock.call(7, 51), mock.call(7, 51)])

    def test_sync_falls_back_only_when_full_drive_flush_is_unavailable(self):
        sync = GALLERY["sync_descriptor"]

        with mock.patch.dict(sync.__globals__, {"fcntl": SimpleNamespace()}):
            with mock.patch.object(os, "fsync") as fsync:
                sync(7)
        fsync.assert_called_once_with(7)

        for error_name in ("ENOTSUP", "EOPNOTSUPP", "EINVAL", "ENOTTY", "ENOSYS"):
            with self.subTest(error=error_name):
                unsupported = OSError(getattr(errno, error_name), "unsupported")
                fcntl_module = SimpleNamespace(F_FULLFSYNC=51, fcntl=mock.Mock(side_effect=unsupported))
                with mock.patch.dict(sync.__globals__, {"fcntl": fcntl_module}):
                    with mock.patch.object(os, "fsync") as fsync:
                        sync(7)

                fcntl_module.fcntl.assert_called_once_with(7, 51)
                fsync.assert_called_once_with(7)

    def test_sync_propagates_full_drive_flush_errors(self):
        sync = GALLERY["sync_descriptor"]

        for error_code in (errno.EIO, errno.ENOSPC):
            with self.subTest(errno=error_code):
                error = OSError(error_code, os.strerror(error_code))
                fcntl_module = SimpleNamespace(F_FULLFSYNC=51, fcntl=mock.Mock(side_effect=error))
                with mock.patch.dict(sync.__globals__, {"fcntl": fcntl_module}):
                    with mock.patch.object(os, "fsync") as fsync:
                        with self.assertRaises(OSError) as caught:
                            sync(7)

                self.assertIs(caught.exception, error)
                fcntl_module.fcntl.assert_called_once_with(7, 51)
                fsync.assert_not_called()

    def test_provenance_write_flush_sync_or_close_failure_preserves_installed_stills(self):
        original_entries = set(self.manifest.parent.iterdir())
        original_provenance = self.manifest.read_bytes()
        original_fcntl = fcntl.fcntl

        def open_provenance(*args, **kwargs):
            stream = open(*args, **kwargs)
            target = mock.Mock(wraps=stream)

            def fail_close():
                stream.close()
                raise OSError(errno.ENOSPC, "disk full")

            if operation == "write":
                target.write.side_effect = OSError(errno.ENOSPC, "disk full")
            elif operation == "flush":
                target.flush.side_effect = OSError(errno.ENOSPC, "disk full")
            elif operation == "close":
                target.close.side_effect = fail_close
            return target

        def full_sync(descriptor, command, *args):
            if command != fcntl.F_FULLFSYNC:
                return original_fcntl(descriptor, command, *args)
            # Fail only the provenance file's sync, so this subtest cannot pass on another flush.
            if operation == "sync" and stat.S_ISREG(os.fstat(descriptor).st_mode):
                raise OSError(errno.ENOSPC, "disk full")

        for operation in ("write", "flush", "sync", "close"):
            with self.subTest(operation=operation):
                with mock.patch.object(fcntl, "F_FULLFSYNC", 51, create=True), mock.patch.object(fcntl, "fcntl", full_sync):
                    with mock.patch.dict(self.render.__globals__, {"open": open_provenance}):
                        with self.assertRaises(OSError) as caught:
                            self.run_render()

                self.assertRegex(caught.exception.filename, r"^gallery/\.preview-provenance\.json\.[0-9a-f]{16}\.tmp$")
                self.assertEqual(caught.exception.errno, errno.ENOSPC)
                self.assertEqual(self.preview.read_bytes(), b"old still")
                self.assertFalse(self.preview.with_name("waves.webp").exists())
                self.assertEqual(self.manifest.read_bytes(), original_provenance)
                self.assertEqual(set(self.manifest.parent.iterdir()), original_entries)

    def test_render_rejects_a_linked_preview_directory_before_native_work(self):
        original_open = os.open

        def open_entry(path, flags, *args, **kwargs):
            if path == "previews":
                self.assertTrue(flags & os.O_NOFOLLOW)
                self.assertTrue(flags & os.O_DIRECTORY)
                self.assertIn("dir_fd", kwargs)
                raise OSError(errno.ELOOP, "linked directory", path)
            return original_open(path, flags, *args, **kwargs)

        with mock.patch.object(os, "open", side_effect=open_entry):
            with self.assertRaisesRegex(OSError, r"gallery/previews"):
                self.run_render()

        self.native.assert_not_called()

    def test_invalid_second_preview_stops_render_before_native_work(self):
        original_provenance = self.manifest.read_bytes()
        self.preview.with_name("waves.webp").mkdir()

        with self.assertRaisesRegex(OSError, r"gallery/previews/waves\.webp: expected a regular file or symlink"):
            self.run_render()

        self.native.assert_not_called()
        self.assertEqual(self.preview.read_bytes(), b"old still")
        self.assertEqual(self.manifest.read_bytes(), original_provenance)

    @contextlib.contextmanager
    def simulate_other_filesystem(self, path):
        original_fstat = os.fstat
        destination_stat = path.stat()

        def fstat(descriptor):
            info = original_fstat(descriptor)
            if (info.st_dev, info.st_ino) == (destination_stat.st_dev, destination_stat.st_ino):
                return SimpleNamespace(st_dev=info.st_dev + 1)
            return info

        with mock.patch.object(os, "fstat", side_effect=fstat):
            yield

    def gallery_snapshot(self):
        return {
            path: path.read_bytes() if path.is_file() else None
            for path in (self.root / "gallery").rglob("*")
        }

    def test_render_rejects_a_filesystem_mismatch_before_native_work(self):
        for relative_path in ("gallery/previews", "gallery"):
            with self.subTest(relative_path=relative_path):
                if relative_path == "gallery":
                    # gallery/ must match only when render has to create gallery/previews/ in it.
                    self.preview.unlink()
                    self.preview.parent.rmdir()
                original = self.gallery_snapshot()

                with self.simulate_other_filesystem(self.root / relative_path):
                    with self.assertRaisesRegex(OSError, rf"\.cache/gallery.*different filesystem from {relative_path}/"):
                        self.run_render()

                self.native.assert_not_called()
                self.assertEqual(self.gallery_snapshot(), original)

    def test_render_allows_gallery_on_another_filesystem_when_previews_matches(self):
        with self.simulate_other_filesystem(self.manifest.parent):
            self.run_render()

        self.assert_provenance_rebuilt()

    def test_render_creates_a_missing_preview_directory_after_staging(self):
        self.preview.unlink()
        self.preview.parent.rmdir()

        self.run_render(during_native=lambda: self.assertFalse(self.preview.parent.exists()))

        self.assert_provenance_rebuilt()

    def test_failed_staging_leaves_a_missing_preview_directory_absent(self):
        self.preview.unlink()
        self.preview.parent.rmdir()
        original_entries = set(self.manifest.parent.iterdir())
        original_provenance = self.manifest.read_bytes()

        with self.assertRaisesRegex(ValueError, "aurora: native renderer did not produce source.metal"):
            self.run_render(omit_source=True)

        self.assertFalse(self.preview.parent.exists())
        self.assertEqual(self.manifest.read_bytes(), original_provenance)
        self.assertEqual(set(self.manifest.parent.iterdir()), original_entries)

    def test_missing_staged_preview_is_reported_before_replacing_any_still(self):
        original_provenance = self.manifest.read_bytes()
        stage_render = GALLERY["stage_render"]

        def stage_without_one_preview(root, shader_ids, preview_times, provenance, scratch):
            stage_render(root, shader_ids, preview_times, provenance, scratch)
            (scratch / "waves.webp").unlink()

        with mock.patch.dict(self.render.__globals__, {"stage_render": stage_without_one_preview}):
            with self.assertRaisesRegex(OSError, r"Could not read staged preview .*\.cache/gallery/.*/waves\.webp"):
                self.run_render()

        self.assertEqual(self.preview.read_bytes(), b"old still")
        self.assertEqual(self.manifest.read_bytes(), original_provenance)

    def test_missing_source_leaves_existing_outputs_intact(self):
        with self.assertRaisesRegex(ValueError, "aurora: native renderer did not produce source.metal"):
            self.run_render(omit_source=True)
        self.assertEqual(self.preview.read_bytes(), b"old still")
        self.assertEqual(self.manifest.read_text(encoding="utf-8"), "{")


class StaleStillTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.gallery = self.root / "gallery"
        self.previews = self.gallery / "previews"
        self.previews.mkdir(parents=True)
        (self.gallery / ".render.lock").touch()
        self.provenance = self.gallery / "preview-provenance.json"
        self.times = self.gallery / "preview-times.json"
        self.times.write_text('{"waves": 7.5}', encoding="utf-8")
        self.sources = {shader_id: f"{shader_id} source".encode() for shader_id in ("aurora", "waves", "plasma")}
        for shader_id in self.sources:
            (self.root / "shaders" / shader_id).mkdir(parents=True)
            (self.root / "shaders" / shader_id / "metadata.json").write_text("{}", encoding="utf-8")
        self.write_index("aurora", "waves")
        self.artifact = self.root / "checker.pyz"
        self.artifact.write_bytes(b"prepared checker")
        self.summary = self.root / "step-summary.md"
        # Start with a current still for each indexed shader.
        self.render_stale()
        self.assertEqual(self.rendered, ["aurora", "waves"])

    def write_index(self, *shader_ids):
        index = {"shaders": list(shader_ids), "defaultShaderID": shader_ids[0]}
        (self.root / "index.json").write_text(json.dumps(index), encoding="utf-8")

    def add_leftovers(self, shader_id):
        (self.previews / f"{shader_id}.webp").write_bytes(b"leftover still")
        self.edit(self.provenance, lambda records: records.update({shader_id: records["aurora"]}))
        self.edit(self.times, lambda times: times.update({shader_id: 4}))

    def edit(self, path, change):
        contents = json.loads(path.read_text(encoding="utf-8"))
        change(contents)
        path.write_text(json.dumps(contents), encoding="utf-8")

    def read(self, path):
        return json.loads(path.read_text(encoding="utf-8"))

    def snapshot(self):
        return {path: path.read_bytes() for path in self.gallery.rglob("*") if path.is_file()}

    def run_command(self, command, **options):
        if "assemble" in command:
            shader_id = command[command.index("shader") + 1]
            Path(command[command.index("--output") + 1]).write_bytes(self.sources[shader_id])
        elif command[1:3] == ["library", "render"]:
            shader_id = command[command.index("shader") + 1]
            self.rendered.append(shader_id)
            output = Path(command[command.index("--output-dir") + 1])
            output.mkdir()
            (output / "frame.png").write_bytes(b"frame")
            (output / "source.metal").write_bytes(self.sources[shader_id])
        elif command[0] == "/test/cwebp":
            still = Path(command[-1])
            still.write_bytes(b"still of " + self.sources[still.stem])
        return subprocess.CompletedProcess(command, 0)

    def render_stale(self):
        self.rendered = []
        self.stdout, self.stderr = io.StringIO(), io.StringIO()
        with contextlib.ExitStack() as stack:
            stack.enter_context(mock.patch.object(shutil, "which", side_effect=lambda name: f"/test/{name}"))
            stack.enter_context(mock.patch.object(subprocess, "run", side_effect=self.run_command))
            stack.enter_context(contextlib.redirect_stdout(self.stdout))
            stack.enter_context(contextlib.redirect_stderr(self.stderr))
            GALLERY["render_stale"](self.root)

    def check(self, *, assembly=None):
        def assemble(command, shader_id):
            self.run_command(command)

        self.stdout, self.stderr = io.StringIO(), io.StringIO()
        with contextlib.ExitStack() as stack:
            stack.enter_context(mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": str(self.summary)}))
            stack.enter_context(mock.patch.object(subprocess, "run", side_effect=self.run_command))
            stack.enter_context(mock.patch.dict(GALLERY["check"].__globals__, {"run_assembly": assembly or assemble}))
            stack.enter_context(contextlib.redirect_stdout(self.stdout))
            stack.enter_context(contextlib.redirect_stderr(self.stderr))
            GALLERY["check"](self.root, checker_artifact=self.artifact)

    def test_current_stills_are_not_rendered_again(self):
        original = self.snapshot()
        self.render_stale()
        self.assertEqual(self.rendered, [])
        self.assertEqual(self.snapshot(), original)
        self.assertIn("All 2 gallery stills are current", self.stdout.getvalue())

    def test_renders_only_missing_and_outdated_stills(self):
        aurora = (self.previews / "aurora.webp").stat()
        changes = {
            "preview source differs": lambda: self.sources.update(waves=b"edited source"),
            "preview timestamp changed": lambda: self.edit(self.times, lambda times: times.update(waves=9)),
            "preview image differs": lambda: (self.previews / "waves.webp").write_bytes(b"swapped still"),
            "preview provenance is missing": lambda: self.edit(self.provenance, lambda records: records.pop("waves")),
            "preview is missing": (self.previews / "waves.webp").unlink,
        }
        for issue, change in changes.items():
            with self.subTest(issue=issue):
                change()
                with self.assertRaisesRegex(ValueError, "^1 gallery problem found"):
                    self.check()
                self.assertIn(f"waves: {issue}", self.stderr.getvalue())
                self.render_stale()
                self.assertEqual(self.rendered, ["waves"])
                self.assertIn(f"waves: {issue}", self.stdout.getvalue())
                self.check()
        self.assertTrue(os.path.samestat(aurora, (self.previews / "aurora.webp").stat()))

    def test_linked_still_is_replaced(self):
        target = self.root / "elsewhere.webp"
        still = self.previews / "waves.webp"
        still.rename(target)
        still.symlink_to(target)
        self.render_stale()
        self.assertEqual(self.rendered, ["waves"])
        self.assertFalse(still.is_symlink())

    def test_unreadable_provenance_is_rebuilt(self):
        original = self.read(self.provenance)
        self.provenance.write_text("{", encoding="utf-8")
        self.render_stale()
        self.assertEqual(self.rendered, ["aurora", "waves"])
        self.assertEqual(self.read(self.provenance), original)

    def test_removes_only_what_unindexed_shaders_left_behind(self):
        original = self.snapshot()
        self.add_leftovers("plasma")
        unrelated = self.previews / "my notes.webp"
        unrelated.write_bytes(b"unrelated")
        with self.assertRaisesRegex(ValueError, "^2 gallery problems found"):
            self.check()

        self.render_stale()

        self.assertEqual(self.rendered, [])
        self.assertEqual(unrelated.read_bytes(), b"unrelated")
        self.assertIn("'my notes'", self.stderr.getvalue())
        self.assertIn("Removed gallery/previews/plasma.webp", self.stdout.getvalue())
        self.assertIn("Removed plasma from gallery/preview-times.json", self.stdout.getvalue())
        unrelated.unlink()
        self.assertEqual(set(self.snapshot()), set(original))
        self.assertEqual(self.read(self.times), {"waves": 7.5})
        self.assertEqual(set(self.read(self.provenance)), {"aurora", "waves"})
        self.check()

    def test_misspelled_timestamp_is_kept_and_rejected(self):
        self.edit(self.times, lambda times: times.update(wavse=times.pop("waves")))
        original = self.snapshot()
        with self.assertRaisesRegex(ValueError, "unknown indexed shaders: wavse"):
            self.render_stale()
        self.assertEqual(self.rendered, [])
        self.assertEqual(self.snapshot(), original)

    def test_misspelled_rename_in_the_index_keeps_the_still(self):
        self.write_index("aurora", "wavse")
        original = self.snapshot()
        with self.assertRaisesRegex(ValueError, "index.json lists shaders without metadata.json: wavse"):
            self.render_stale()
        self.assertEqual(self.rendered, [])
        self.assertEqual(self.snapshot(), original)

    def test_failed_removal_can_be_repeated(self):
        self.add_leftovers("plasma")
        original_unlink = os.unlink

        def unlink(path, *args, **kwargs):
            if path == "plasma.webp":
                raise PermissionError(errno.EACCES, "Permission denied", path)
            return original_unlink(path, *args, **kwargs)

        with mock.patch.object(os, "unlink", side_effect=unlink):
            with self.assertRaisesRegex(PermissionError, "gallery/previews/plasma.webp"):
                self.render_stale()
        # The removal that finished is still reported.
        self.assertIn("Removed plasma from gallery/preview-times.json", self.stdout.getvalue())
        self.assertNotIn("Removed gallery/previews/plasma.webp", self.stdout.getvalue())
        self.render_stale()
        self.check()

    def test_keeps_a_still_published_while_waiting_for_the_lock(self):
        acquire = GALLERY["acquire_render_lock"]

        def publish_then_acquire(gallery, descriptor):
            if not (self.previews / "plasma.webp").exists():
                self.write_index("aurora", "waves", "plasma")
                self.add_leftovers("plasma")
            acquire(gallery, descriptor)

        with mock.patch.dict(GALLERY["render_stale"].__globals__, {"acquire_render_lock": publish_then_acquire}):
            self.render_stale()
        self.assertNotIn("Removed", self.stdout.getvalue())
        self.assertEqual(self.read(self.times), {"waves": 7.5, "plasma": 4})
        self.assertEqual(self.rendered, ["plasma"])

    def test_check_reports_every_problem_without_changing_the_gallery(self):
        (self.previews / "aurora.webp").unlink()
        self.edit(self.times, lambda times: times.update(waves=-1))
        self.add_leftovers("plasma")
        original = self.snapshot()
        with self.assertRaisesRegex(ValueError, "^4 gallery problems found.* render --stale"):
            self.check()
        summary = self.summary.read_text(encoding="utf-8")
        self.assertIn("### Shader gallery still check", summary)
        for problem in (
            "aurora: preview is missing", "timestamp for &#x27;waves&#x27; must be", "unknown indexed shaders: plasma",
            "Remove preview files or provenance for unindexed shaders: plasma",
        ):
            self.assertIn(problem, summary)
        self.assertNotIn("check failed", summary)
        self.assertEqual(self.snapshot(), original)

    def test_check_reports_success_and_incomplete_runs(self):
        self.check()
        self.assertIn("All 2 gallery stills are current", self.stdout.getvalue())
        self.assertIn("No gallery warnings.", self.summary.read_text(encoding="utf-8"))
        self.summary.unlink()

        def fail(command, shader_id):
            raise GALLERY["AssemblyError"](shader_id, "exit status 1", "missing snippet")

        with self.assertRaisesRegex(ValueError, "Could not assemble shader 'aurora'"):
            self.check(assembly=fail)
        summary = self.summary.read_text(encoding="utf-8")
        self.assertIn("Gallery check failed. The preview check was incomplete.", summary)
        self.assertIn("missing snippet", summary)

    def test_shader_tool_on_path_precedes_the_installed_app(self):
        find = GALLERY["find_render_tools"]
        app_tool = "/Applications/HolodeckMac.app/Contents/Resources/Tools/holodeck-shader-tool"
        user_tool = os.path.expanduser(f"~{app_tool}")
        for installed, expected in (
            ({"holodeck-shader-tool": "/dev-build/holodeck-shader-tool", app_tool: app_tool},
             "/dev-build/holodeck-shader-tool"),
            ({app_tool: app_tool, user_tool: user_tool}, app_tool),
            ({user_tool: user_tool}, user_tool),
        ):
            with self.subTest(expected=expected):
                available = {**installed, "cwebp": "/test/cwebp"}
                with mock.patch.object(shutil, "which", side_effect=available.get):
                    self.assertEqual(find()[:2], (expected, "/test/cwebp"))
        for available, message in (({"cwebp": "/test/cwebp"}, "Install HolodeckMac"), ({app_tool: app_tool}, "cwebp")):
            with mock.patch.object(shutil, "which", side_effect=available.get):
                with self.assertRaisesRegex(ValueError, message):
                    find()

    def run_main(self, *arguments):
        main = GALLERY["main"]
        self.commands = {name: mock.Mock() for name in ("render", "render_stale", "build", "check")}
        self.commands["check"].side_effect = ValueError("1 gallery problem found")
        fixture = {"__file__": str(self.root / "tools/shader_gallery.py"), **self.commands}
        self.stderr = io.StringIO()
        with mock.patch.dict(main.__globals__, fixture), contextlib.redirect_stderr(self.stderr):
            with mock.patch.object(sys, "argv", ["shader_gallery.py", *arguments]):
                main()

    def test_cli_dispatches_stale_renders_and_checks(self):
        root = self.root.resolve()
        self.run_main("render", "--stale")
        self.commands["render_stale"].assert_called_once_with(root, cli=True)
        self.commands["render"].assert_not_called()

        with self.assertRaises(SystemExit) as caught:
            self.run_main("check", "--checker-artifact", str(self.artifact))
        self.assertEqual(caught.exception.code, 1)
        self.commands["check"].assert_called_once_with(root, checker_artifact=self.artifact)
        self.assertEqual(self.stderr.getvalue(), "shader gallery: 1 gallery problem found\n")

        with self.assertRaises(SystemExit) as caught:
            self.run_main("render", "--stale", "--shader", "aurora")
        self.assertEqual(caught.exception.code, 2)
