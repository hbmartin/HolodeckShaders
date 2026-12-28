import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

LIBRARY = Path(__file__).resolve().parents[1]
SCRIPT = LIBRARY / "tools/shader_lab.py"
spec = importlib.util.spec_from_file_location("shader_lab", SCRIPT)
lab = importlib.util.module_from_spec(spec)
spec.loader.exec_module(lab)

INPUT_SHADERS = ("ripple-light", "gingerbread-lane", "lattice-drop", "grand-tour", "conway-reef")
ENVIRONMENT_SHADERS = ("solar-inlet", "saguaro-sunrise")

# Stands in for the gallery renderer. The still depends on the body, so an edit makes it change.
GALLERY = r'''
import json, pathlib, sys
root = pathlib.Path(__file__).resolve().parents[1]
shader_id = sys.argv[sys.argv.index("--shader") + 1]
body = (root / "shaders" / shader_id / "body.metal").read_bytes()
if b"broken" in body:
    sys.exit("error: broken body")
(root / "gallery/previews").mkdir(exist_ok=True)
(root / f"gallery/previews/{shader_id}.webp").write_bytes(b"still of " + body)
path = root / "gallery/preview-provenance.json"
records = json.loads(path.read_text())
times = json.loads((root / "gallery/preview-times.json").read_text())
records[shader_id] = {"timeSeconds": times.get(shader_id, 3.0)}
path.write_text(json.dumps(records))
'''
# Stands in for the preflight and records that it ran.
BOOTSTRAP = r'''
import os, pathlib, sys
assert sys.argv[1] == "verify-native", sys.argv
if os.environ.get("FIXTURE_PREFLIGHT") == "fail":
    sys.exit("the native tool does not match the lock")
pathlib.Path(__file__).with_name("preflight-ran").touch()
'''
# Stands in for the native tool. It rejects a library that contains an unfinished scene.
TOOL = r'''
import pathlib, sys
assert sys.argv[1:3] == ["library", "validate"], sys.argv
assert (pathlib.Path(sys.argv[3]) / "tools/preflight-ran").exists(), "GPU validation started before the preflight"
for body in pathlib.Path(sys.argv[3]).glob("shaders/*/body.metal"):
    if b"unfinished" in body.read_bytes():
        sys.exit(f"error: {body} is unfinished")
'''


class SourceTests(unittest.TestCase):
    def test_every_indexed_shader_can_be_measured(self):
        for shader_id in lab.read_json(LIBRARY / lab.INDEX)["shaders"]:
            with self.subTest(shader=shader_id):
                source, body_start = lab.assemble(LIBRARY, shader_id)
                wrapped = lab.wrap_entry(source, repeats=4)
                body = (LIBRARY / lab.body_path(shader_id)).read_text(encoding="utf-8").splitlines()
                self.assertEqual(source.splitlines()[body_start:body_start + len(body)], body)
                self.assertIn("static float4 labScene(", wrapped)
                self.assertIn("count = 5;", wrapped)

    def test_wrapping_keeps_every_line_of_the_source_in_place(self):
        source, _ = lab.assemble(LIBRARY, "grand-tour")
        original = source.splitlines()
        wrapped = lab.wrap_entry(source).splitlines()
        moved = [number for number, line in enumerate(original) if wrapped[number] != line]
        self.assertLessEqual(len(moved), 6)
        self.assertIn("fragmentShaderWithInput", original[moved[0]])

    def test_simulated_input_reaches_the_entry_point_the_player_uses(self):
        overrides = lab.input_overrides((0.2, 0.3), (0.4, 0.6, 1.5))
        for shader_id in (*INPUT_SHADERS, *ENVIRONMENT_SHADERS):
            with self.subTest(shader=shader_id):
                source, _ = lab.assemble(LIBRARY, shader_id)
                wrapped = lab.wrap_entry(source, overrides=overrides)
                entry = wrapped[wrapped.rindex("fragment float4 "):]
                name = "WithEnvironment" if shader_id in ENVIRONMENT_SHADERS else "WithInput"
                self.assertIn(f"fragment float4 fragmentShader{name}(", entry)
                self.assertIn(".position = float2(0.2, 0.3);", entry)
                self.assertIn(".rippleOrigin = float2(0.4, 0.6);", entry)
                self.assertIn(".rippleStartTime = float(1.5);", entry)
        source, _ = lab.assemble(LIBRARY, "plasma")
        with self.assertRaisesRegex(lab.LabError, "does not take Siri Remote input"):
            lab.wrap_entry(source, overrides=overrides)

    def test_compiler_message_counts_lines_from_the_body(self):
        output = ('Error Domain=MTL Code=3 "program_source:14:2: error: unknown type\n'
                  'program_source:3:1: note: declared here\n" UserInfo={NSLocalizedDescription=again}')
        message = lab.compiler_message(output, 10)
        self.assertIn("body.metal:4:2: error: unknown type", message)
        self.assertIn("program_source:3:1: note", message)
        self.assertNotIn("again", message)

    def test_finds_jumps_but_not_steady_or_gradual_motion(self):
        self.assertEqual(lab.find_jumps([2.0] * 30), [])
        self.assertEqual(lab.find_jumps([1 + i / 4 for i in range(30)]), [])
        self.assertEqual(lab.find_jumps([2.0] * 10 + [40.0] + [2.0] * 10), [10])
        self.assertEqual(lab.find_jumps([0.0] * 10 + [0.5] + [0.0] * 10), [])


class ToolSelectionTests(unittest.TestCase):
    def test_explicit_choices_never_fall_back(self):
        with tempfile.TemporaryDirectory() as directory:
            tool = Path(directory) / lab.TOOL_NAME
            tool.write_text("#!/bin/sh\n")
            tool.chmod(0o755)
            with mock.patch.dict(os.environ, {"HOLODECK_SHADER_TOOL": str(tool)}):
                self.assertEqual(lab.find_tool(), str(tool))
                for wrong in ("", "holodeck-shader-tool", directory, str(tool) + "-missing"):
                    with self.assertRaisesRegex(lab.LabError, "not an absolute executable"):
                        lab.find_tool(wrong)

    def test_installed_app_is_the_last_resort(self):
        app = f"/Applications/{lab.APP_TOOLS}/{lab.TOOL_NAME}"
        environment = {key: value for key, value in os.environ.items() if key != "HOLODECK_SHADER_TOOL"}
        with mock.patch.dict(os.environ, environment, clear=True):
            for installed, expected in (({lab.TOOL_NAME: "/dev/tool", app: app}, "/dev/tool"), ({app: app}, app)):
                with mock.patch.object(lab.shutil, "which", side_effect=installed.get):
                    self.assertEqual(lab.find_tool(), expected)
            with mock.patch.object(lab.shutil, "which", return_value=None):
                with self.assertRaisesRegex(lab.LabError, "Install HolodeckMac"):
                    lab.find_tool()

    def test_arguments_are_checked_before_any_work(self):
        parse = lab.parser().parse_args
        self.assertEqual(parse(["sheet", "aurora", "--press", "0.4,0.6@2"]).press, (0.4, 0.6, 2.0))
        self.assertEqual(parse(["cost", "aurora@3,9.5", "plasma"]).shaders, [("aurora", (3.0, 9.5)), ("plasma", (3.0,))])
        for wrong in (["sheet", "../aurora"], ["sheet", "aurora", "--crop", "0.5,0,0.6,1"], ["sheet", "aurora", "--times", "nan"],
                      ["sheet", "aurora", "--size", "0x10"], ["new", "Aurora", "--name", "Aurora"]):
            with self.subTest(arguments=wrong), contextlib.redirect_stderr(io.StringIO()):
                with self.assertRaises(SystemExit):
                    parse(wrong)


class ContinuousIntegrationTests(unittest.TestCase):
    def wait(self, *responses):
        results = [subprocess.CompletedProcess([], 0, json.dumps(runs), "") for runs in responses]
        self.output = io.StringIO()
        with mock.patch.object(lab.subprocess, "run", side_effect=results), mock.patch.object(lab.time, "sleep"):
            with contextlib.redirect_stdout(self.output):
                return lab.wait_for_ci(LIBRARY, "a" * 40)

    def run_record(self, conclusion, status="completed"):
        return {"name": "Validate", "status": status, "conclusion": conclusion, "url": "https://example.invalid"}

    def test_waits_for_runs_to_start_and_finish(self):
        self.assertEqual(self.wait([], [self.run_record("", "in_progress")], [self.run_record("success")]), 0)
        self.assertEqual(self.wait([self.run_record("success"), self.run_record("failure")]), 1)
        self.assertIn("failure: Validate", self.output.getvalue())
        self.assertEqual(self.wait([self.run_record("cancelled")]), 1)

    def test_reports_runs_that_never_finish(self):
        with mock.patch.object(lab.time, "monotonic", side_effect=[0, 1, 9999]):
            with self.assertRaisesRegex(lab.LabError, "Validate is queued"):
                self.wait([self.run_record("", "queued")])


class SceneTests(unittest.TestCase):
    """Run new and finish in a small library that has its own Git remote."""

    def setUp(self):
        scratch = tempfile.TemporaryDirectory(prefix="shader lab ")
        self.addCleanup(scratch.cleanup)
        base = Path(scratch.name).resolve()
        self.root = base / "library"
        self.tool = base / lab.TOOL_NAME
        self.tool.write_text(f"#!{sys.executable}\n{TOOL}")
        self.tool.chmod(0o755)
        for name in ("templates/shader/body.metal", "templates/shader/metadata.json"):
            self.write(name, (LIBRARY / name).read_text(encoding="utf-8"))
        for name in ("common", "fragment"):
            self.write(f"shared/{name}.metal", "// shared\n")
        self.write("tools/shader_gallery.py", GALLERY)
        self.write("tools/checker_bootstrap.py", BOOTSTRAP)
        self.write(".gitignore", "/.cache/\n")
        self.write("gallery/.render.lock", "")
        for shader_id in ("aurora", "waves"):
            self.write(lab.body_path(shader_id), f"// {shader_id}\n")
            self.write(f"shaders/{shader_id}/metadata.json", "{}\n")
            self.write(lab.still_path(shader_id), shader_id)
        self.write_json(lab.INDEX, {
            "collections": [{"id": "calm", "name": "Calm", "shaderIDs": ["aurora"]},
                            {"id": "bright", "name": "Bright", "shaderIDs": ["waves"]}],
            "defaultShaderID": "aurora", "shaders": ["waves", "aurora"],
        })
        self.write_json(lab.AUTHORING, {
            "sourceRequirements": {"snippets/fog/fog.metal": [], lab.body_path("aurora"): [], lab.body_path("waves"): []},
            "upstreamRequirements": {"noise-mit": {"license": "MIT"}},
        })
        self.write_json(lab.TIMES, {"waves": 7})
        self.write_json(lab.PROVENANCE, {"aurora": {"timeSeconds": 3.0}, "waves": {"timeSeconds": 7}})
        environment = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
        environment.update(GIT_CONFIG_GLOBAL=os.devnull, GIT_CONFIG_NOSYSTEM="1", HOLODECK_SHADER_TOOL=str(self.tool))
        patcher = mock.patch.dict(os.environ, environment, clear=True)
        patcher.start()
        self.addCleanup(patcher.stop)
        self.git("init", "--quiet", "--initial-branch=main")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.invalid")
        self.git("add", ".")
        self.git("commit", "--quiet", "-m", "fixture")
        subprocess.run(["git", "init", "--quiet", "--bare", str(base / "origin.git")], check=True)
        self.git("remote", "add", "origin", str(base / "origin.git"))
        self.git("push", "--quiet", "origin", "main")

    def write(self, name, text):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")

    def write_json(self, name, document):
        self.write(name, lab.dump_json(name, document))

    def git(self, *arguments):
        return lab.git(self.root, *arguments)

    def lab(self, *arguments):
        self.output, self.errors = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(self.output), contextlib.redirect_stderr(self.errors):
            return lab.main(["--root", str(self.root), *arguments])

    def add_scene(self, shader_id="ember-field", body="// embers\n"):
        self.assertEqual(self.lab("new", shader_id, "--name", "Ember Field"), 0)
        self.write(lab.body_path(shader_id), body)
        path = f"shaders/{shader_id}/metadata.json"
        metadata = lab.read_json(self.root / path)
        metadata.update(description="Embers drift over a dark field.", colors=[[0, 0, 0], [1, 0.5, 0]])
        self.write_json(path, metadata)

    def committed(self, name):
        return json.loads(self.git("show", f"HEAD:{name}"))

    def test_new_fills_in_the_template_and_registers_in_order(self):
        self.assertEqual(self.lab("new", "ember-field", "--name", "Ember Field", "--material", "--upstream", "noise-mit"), 0)
        metadata = lab.read_json(self.root / "shaders/ember-field/metadata.json")
        self.assertEqual((metadata["id"], metadata["name"]), ("ember-field", "Ember Field"))
        self.assertEqual(metadata["shared"], ["common", "material", "fragment"])
        self.assertNotIn("__", (self.root / lab.body_path("ember-field")).read_text(encoding="utf-8"))
        sources = lab.read_json(self.root / lab.AUTHORING)["sourceRequirements"]
        self.assertEqual(list(sources), ["snippets/fog/fog.metal", *map(lab.body_path, ("aurora", "ember-field", "waves"))])
        self.assertEqual(sources[lab.body_path("ember-field")], ["noise-mit"])

    def test_new_never_overwrites_or_follows_a_link(self):
        (self.root / "shaders/linked").symlink_to(self.root / "missing")
        before = (self.root / lab.AUTHORING).read_bytes()
        for shader_id in ("aurora", "linked"):
            self.assertEqual(self.lab("new", shader_id, "--name", "Again"), 2)
            self.assertIn("already exists", self.errors.getvalue())
        self.assertEqual(self.lab("new", "ember-field", "--name", "Ember", "--upstream", "unknown"), 2)
        self.assertFalse((self.root / "shaders/ember-field").exists())
        self.assertEqual((self.root / lab.AUTHORING).read_bytes(), before)

    def test_finish_rejects_a_scene_that_is_not_ready(self):
        before = (self.root / lab.INDEX).read_bytes()
        self.lab("new", "ember-field", "--name", "Ember Field")
        self.assertEqual(self.lab("finish", "ember-field", "--collection", "calm"), 2)
        self.assertIn("description and colors and body.metal", self.errors.getvalue())
        self.add_scene("other-field", "// broken\n")
        for arguments, message in (((), "is in no collection"), (("--collection", "loud"), "Unknown collection loud"),
                                   (("--collection", "calm"), "error: broken body")):
            self.assertEqual(self.lab("finish", "other-field", *arguments), 2)
            self.assertIn(message, self.errors.getvalue())
        self.assertEqual((self.root / lab.INDEX).read_bytes(), before)
        self.assertFalse((self.root / lab.still_path("other-field")).exists())

    def test_finish_commits_one_scene_after_its_still_is_reviewed(self):
        self.add_scene()
        # Another session has an unfinished scene, a staged file, and its own index entry in the same checkout.
        self.assertEqual(self.lab("new", "tide-pool", "--name", "Tide Pool"), 0)
        self.write(lab.body_path("tide-pool"), "// unfinished\n")
        index = lab.read_json(self.root / lab.INDEX)
        index["shaders"].append("tide-pool")
        index["collections"][0]["shaderIDs"].append("tide-pool")
        self.write_json(lab.INDEX, index)
        self.write("notes.txt", "staged elsewhere\n")
        self.git("add", "notes.txt")
        head = self.git("rev-parse", "HEAD")

        command = ("finish", "ember-field", "--collection", "calm", "--still-time", "4", "--message", "Add Ember Field")
        self.assertEqual(self.lab(*command), 3)
        self.assertIn("Review it", self.output.getvalue())
        self.assertEqual(self.git("rev-parse", "HEAD"), head)
        self.assertEqual(self.lab(*command), 0, self.errors.getvalue())

        self.assertEqual(self.git("rev-parse", "HEAD^"), head)
        self.assertEqual(self.git("show", "--format=", "--name-only", "HEAD").splitlines(), sorted([
            lab.AUTHORING, lab.INDEX, lab.PROVENANCE, lab.TIMES, lab.still_path("ember-field"),
            lab.body_path("ember-field"), "shaders/ember-field/metadata.json",
        ]))
        self.assertEqual(self.committed(lab.INDEX)["shaders"], ["waves", "aurora", "ember-field"])
        self.assertEqual(self.committed(lab.INDEX)["collections"][0]["shaderIDs"], ["aurora", "ember-field"])
        self.assertNotIn(lab.body_path("tide-pool"), self.committed(lab.AUTHORING)["sourceRequirements"])
        self.assertEqual(self.committed(lab.TIMES), {"ember-field": 4, "waves": 7})
        self.assertEqual(self.committed(lab.PROVENANCE)["ember-field"], {"timeSeconds": 4})
        # The other session's work is still there, and it is still uncommitted.
        self.assertEqual(self.git("status", "--short").splitlines(), [
            f" M {lab.AUTHORING}", f" M {lab.INDEX}", "A  notes.txt", "?? shaders/tide-pool/",
        ])
        self.assertEqual(lab.read_json(self.root / lab.INDEX)["shaders"], ["waves", "aurora", "ember-field", "tide-pool"])
        self.assertEqual(self.lab(*command), 2)
        self.assertIn("Nothing to commit", self.errors.getvalue())

    def test_push_publishes_only_the_finished_scene(self):
        self.add_scene()
        command = ("finish", "ember-field", "--collection", "calm", "--message", "Add Ember Field", "--push")
        with mock.patch.object(lab, "wait_for_ci", return_value=1) as wait:
            self.assertEqual(self.lab(*command), 3)
            self.assertEqual(self.lab(*command), 1, self.errors.getvalue())
        head = self.git("rev-parse", "HEAD")
        wait.assert_called_once_with(self.root, head)
        self.assertEqual(self.git("ls-remote", "origin", "refs/heads/main").split()[0], head)

        self.write("notes.txt", "someone else's commit\n")
        self.git("add", "notes.txt")
        self.git("commit", "--quiet", "-m", "Not pushed")
        self.assertEqual(self.lab(*command), 2)
        self.assertIn("Not pushed", self.errors.getvalue())
        self.git("push", "--quiet", "origin", "main")
        self.git("reset", "--quiet", "--hard", "HEAD~1")
        self.assertEqual(self.lab(*command), 2)
        self.assertIn("1 commits behind origin", self.errors.getvalue())

    def test_a_commit_made_during_the_checks_is_not_lost(self):
        self.add_scene()
        command = ("finish", "ember-field", "--collection", "calm", "--message", "Add Ember Field")
        self.assertEqual(self.lab(*command), 3)
        with self.after_the_checks(lambda: self.git("commit", "--quiet", "--allow-empty", "-m", "Another session")):
            self.assertEqual(self.lab(*command), 2)
        self.assertIn("update-ref failed", self.errors.getvalue())
        self.assertEqual(self.git("log", "-1", "--format=%s"), "Another session")

    def test_an_edit_made_during_the_checks_is_not_committed(self):
        self.add_scene()
        self.write("shaders/ember-field/notes.txt", "checked\n")
        command = ("finish", "ember-field", "--collection", "calm", "--message", "Add Ember Field")
        self.assertEqual(self.lab(*command), 3)

        def edit():
            self.write(lab.body_path("ember-field"), "// not checked\n")
            self.write("shaders/ember-field/notes.txt", "not checked\n")

        with self.after_the_checks(edit):
            self.assertEqual(self.lab(*command), 0, self.errors.getvalue())
        self.assertEqual(self.git("show", f"HEAD:{lab.body_path('ember-field')}"), "// embers")
        self.assertEqual(self.git("show", "HEAD:shaders/ember-field/notes.txt"), "checked")
        self.assertEqual((self.root / lab.body_path("ember-field")).read_text(encoding="utf-8"), "// not checked\n")
        self.assertIn(f" M {lab.body_path('ember-field')}", self.output.getvalue())

    def after_the_checks(self, action):
        run_together = lab.run_together

        def run(*arguments):
            run_together(*arguments)
            action()

        return mock.patch.object(lab, "run_together", side_effect=run)

    def test_failed_preflight_stops_before_native_work(self):
        self.add_scene()
        with mock.patch.dict(os.environ, {"FIXTURE_PREFLIGHT": "fail"}), mock.patch.object(lab, "run_together") as run:
            self.assertEqual(self.lab("finish", "ember-field", "--collection", "calm"), 2)
        self.assertIn("does not match the lock", self.errors.getvalue())
        run.assert_not_called()

    def test_sessions_that_register_scenes_together_keep_every_entry(self):
        names = [f"scene-{number}" for number in range(12)]
        commands = [[sys.executable, "-I", str(SCRIPT), "--root", str(self.root), "new", name, "--name", name]
                    for name in names]
        processes = [subprocess.Popen(command, stdout=subprocess.DEVNULL) for command in commands]
        self.assertEqual([process.wait() for process in processes], [0] * len(names))
        sources = lab.read_json(self.root / lab.AUTHORING)["sourceRequirements"]
        self.assertLessEqual(set(map(lab.body_path, names)), set(sources))

    def test_shared_files_and_push_options_are_checked_first(self):
        self.add_scene()
        self.assertEqual(self.lab("finish", "ember-field", "--include", lab.INDEX), 2)
        self.assertIn("Remove it from --include", self.errors.getvalue())
        self.assertEqual(self.lab("finish", "ember-field", "--push"), 2)
        self.assertIn("--push needs --message", self.errors.getvalue())


if __name__ == "__main__":
    unittest.main()
