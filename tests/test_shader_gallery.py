import contextlib
import io
import json
import os
from pathlib import Path
import runpy
import tempfile
from types import SimpleNamespace
import unittest
from unittest import mock


GALLERY = runpy.run_path(str(Path(__file__).resolve().parents[1] / "tools/shader_gallery.py"))


class PreviewTimesTests(unittest.TestCase):
    def test_reads_optional_overrides(self):
        with tempfile.TemporaryDirectory() as directory:
            gallery = Path(directory)
            (gallery / "preview-times.json").write_text('{"aurora": 2.5}', encoding="utf-8")

            times = GALLERY["read_preview_times"](gallery, ["aurora", "waves"])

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
            gallery = Path(directory)
            path = gallery / "preview-times.json"
            for content, diagnostic in samples:
                with self.subTest(diagnostic=diagnostic):
                    path.write_text(content, encoding="utf-8")
                    with self.assertRaisesRegex(ValueError, rf"preview-times\.json: {diagnostic}"):
                        GALLERY["read_preview_times"](gallery, ["aurora"])


    def test_build_keeps_valid_times_when_some_entries_are_bad(self):
        with tempfile.TemporaryDirectory() as directory:
            gallery = Path(directory)
            (gallery / "preview-times.json").write_text(
                '{"aurora": 1, "aurora": 2, "waves": 4, "plasma": -1, "unlisted": 3}',
                encoding="utf-8",
            )
            warnings = []

            times = GALLERY["read_preview_times"](gallery, ["aurora", "waves", "plasma"], warn=warnings.append)

            self.assertEqual(times, {"aurora": None, "waves": 4, "plasma": None})
            self.assertEqual(len(warnings), 3)
            self.assertIn("unknown indexed shaders: unlisted", warnings[0])
            self.assertIn("Skipping the frame time check for aurora", warnings[1])
            self.assertIn("Skipping the frame time check for plasma", warnings[2])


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


class BuildSummaryTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        self.index = self.root / "index.json"
        self.index.write_text('{"shaders": []}', encoding="utf-8")
        self.gallery = self.root / "gallery"
        self.gallery.mkdir()
        (self.gallery / "preview-times.json").write_text('{"unlisted": 3}', encoding="utf-8")
        (self.gallery / "style.css").write_text("body {}", encoding="utf-8")
        (self.gallery / "gallery.js").write_text("", encoding="utf-8")
        self.summary = self.root / "step-summary.md"

    def run_build(self):
        outputs = ["revision", '{"artifactPath": "checker.pyz"}', b""]
        with mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": str(self.summary)}):
            with mock.patch.object(GALLERY["subprocess"], "check_output", side_effect=outputs):
                with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                    GALLERY["build"](self.root)

    def test_preview_warnings_allow_the_build_to_succeed(self):
        self.run_build()

        self.assertTrue((self.root / "dist/HolodeckShaders/index.html").is_file())
        content = self.summary.read_text(encoding="utf-8")
        self.assertIn("unknown indexed shaders: unlisted", content)
        self.assertNotIn("Gallery build failed", content)

    def test_build_verifies_a_prepared_checker_without_downloading(self):
        artifact = self.root / "prepared checker.pyz"
        with mock.patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": str(self.summary)}):
            with mock.patch.object(GALLERY["subprocess"], "check_output", side_effect=["revision", b""]) as lookup:
                with mock.patch.object(GALLERY["subprocess"], "run") as verify:
                    with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                        GALLERY["build"](self.root, checker_artifact=artifact)

        verify.assert_called_once_with(
            [GALLERY["sys"].executable, "-I", str(self.root / "tools/checker_bootstrap.py"),
             "verify-artifact", "--artifact", str(artifact.resolve())],
            check=True,
        )
        self.assertEqual([call.args[0][0] for call in lookup.call_args_list], ["git", "git"])
        self.assertTrue((self.root / "dist/HolodeckShaders/index.html").is_file())

    def test_early_failure_writes_an_incomplete_check_summary(self):
        self.index.write_text("{", encoding="utf-8")

        with self.assertRaises(json.JSONDecodeError):
            self.run_build()

        content = self.summary.read_text(encoding="utf-8")
        self.assertIn("Gallery build failed. The preview check was incomplete.", content)
        self.assertNotIn("No gallery warnings.", content)

    def test_late_failure_keeps_collected_warnings_in_summary(self):
        (self.gallery / "style.css").unlink()

        with self.assertRaisesRegex(FileNotFoundError, r"style\.css"):
            self.run_build()

        content = self.summary.read_text(encoding="utf-8")
        self.assertIn("Gallery build failed. The preview check was incomplete.", content)
        self.assertIn("unknown indexed shaders: unlisted", content)


class RenderRecoveryTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        gallery = self.root / "gallery"
        (gallery / "previews").mkdir(parents=True)
        (gallery / "preview-times.json").write_text("{}", encoding="utf-8")
        self.manifest = gallery / "preview-provenance.json"
        self.manifest.write_text("{", encoding="utf-8")
        self.preview = gallery / "previews/aurora.webp"
        self.preview.write_bytes(b"old still")
        self.index = {"shaders": ["aurora", "waves"]}
        self.render = GALLERY["render"]

    def run_render(self, selected=None, *, omit_source=False):
        def fake_run(command, *, check):
            if command[1:3] == ["library", "render"]:
                output = Path(command[command.index("--output-dir") + 1])
                output.mkdir()
                (output / "frame.png").write_bytes(b"rendered frame")
                if not omit_source:
                    (output / "source.metal").write_bytes(b"rendered Metal source")
            if command[0] == "/test/cwebp":
                Path(command[-1]).write_bytes(b"encoded still")

        with mock.patch.object(GALLERY["shutil"], "which", side_effect=lambda name: f"/test/{name}"):
            with mock.patch.object(GALLERY["subprocess"], "run", side_effect=fake_run):
                with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
                    self.render(self.root, self.index, SimpleNamespace(shader=selected))

    def assert_provenance_rebuilt(self):
        manifest = json.loads(self.manifest.read_text(encoding="utf-8"))
        self.assertEqual(set(manifest), set(self.index["shaders"]))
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

    def test_missing_source_leaves_existing_outputs_intact(self):
        with self.assertRaisesRegex(ValueError, "aurora: native renderer did not produce source.metal"):
            self.run_render(omit_source=True)
        self.assertEqual(self.preview.read_bytes(), b"old still")
        self.assertEqual(self.manifest.read_text(encoding="utf-8"), "{")
