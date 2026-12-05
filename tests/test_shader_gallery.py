import contextlib
import io
from pathlib import Path
import runpy
import tempfile
import unittest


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


class PreviewProvenanceTests(unittest.TestCase):
    def test_warns_for_stale_or_unverified_previews(self):
        with tempfile.TemporaryDirectory() as directory:
            assembled = Path(directory) / "aurora.metal"
            assembled.write_bytes(b"assembled source\n")
            record = {"sourceSha256": GALLERY["source_hash"](assembled), "timeSeconds": 3}
            examples = [
                (record, 3, ""),
                (record, None, ""),
                (record, 5, "preview timestamp changed"),
                ({**record, "sourceSha256": "0" * 64}, 3, "preview source differs"),
                (None, 3, "preview provenance is missing or invalid"),
                ({**record, "timeSeconds": True}, 3, "preview provenance is missing or invalid"),
            ]
            for provenance, expected_time, message in examples:
                with self.subTest(provenance=provenance, expected_time=expected_time):
                    stderr = io.StringIO()
                    with contextlib.redirect_stderr(stderr):
                        GALLERY["warn_if_stale"]("aurora", assembled, provenance, expected_time)
                    if message:
                        self.assertIn(f"aurora: {message}", stderr.getvalue())
                    else:
                        self.assertEqual(stderr.getvalue(), "")
