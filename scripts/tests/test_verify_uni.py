import json
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch

from scripts import verify_uni


class EvidenceTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name) / "attachments"
        self.folder.mkdir()
        self.cases: list[dict[str, object]] = []
        self.manifest = []
        self.populate(verify_uni.JOURNEYS["recipe-import"])

    def populate(self, expected):
        self.expected = expected
        self.cases.clear()
        self.manifest.clear()
        for index, (test, name) in enumerate(self.expected.items()):
            identifier = f"{test}()"
            self.cases.append({"nodeType": "Test Case", "nodeIdentifier": identifier, "result": "Passed"})
            if name:
                filename = f"{index}.png"
                (self.folder / filename).write_bytes(b"attachment")
                self.manifest.append({"testIdentifier": identifier, "attachments": [{
                    "exportedFileName": filename,
                    "suggestedHumanReadableName": f"{name}_0.png",
                    "isAssociatedWithFailure": False,
                }]})

    def read(self, valid_png=True):
        (self.folder / "manifest.json").write_text(json.dumps(self.manifest))
        with patch.object(verify_uni, "is_png", return_value=valid_png):
            return verify_uni.read_evidence({"testNodes": [{"nodeType": "Test Suite", "children": self.cases}]}, self.folder, self.expected)

    def test_pass_preserves_test_and_artifact_names(self):
        result = self.read()
        self.assertEqual(len(result["tests"]), 3)
        self.assertEqual(result["screenshots"]["cancel-library-unchanged"], "attachments/1.png")

    def test_skipped_or_failed_test_is_not_evidence(self):
        for status in ("Skipped", "Failed", "Expected Failure"):
            with self.subTest(status=status), self.assertRaisesRegex(ValueError, "mapped test"):
                self.cases[0]["result"] = status
                self.read()

    def test_no_tests_is_not_evidence(self):
        self.cases.clear()
        with self.assertRaisesRegex(ValueError, "mapped test"):
            self.read()

    def test_duplicate_test_is_not_evidence(self):
        self.cases.append(self.cases[0])
        with self.assertRaisesRegex(ValueError, "mapped test"):
            self.read()

    def test_retry_pass_is_not_evidence(self):
        self.cases[0] = {**self.cases[0], "children": [
            {"nodeType": "Repetition", "name": "First Run", "result": "Failed"},
            {"nodeType": "Repetition", "name": "Retry 1", "result": "Passed"},
        ]}
        with self.assertRaisesRegex(ValueError, "retried"):
            self.read()

    def test_screenshot_must_belong_to_its_test(self):
        self.manifest[0]["testIdentifier"] = str(self.cases[0]["nodeIdentifier"])
        with self.assertRaisesRegex(ValueError, "Missing screenshot"):
            self.read()

    def test_manifest_does_not_substitute_for_an_artifact(self):
        (self.folder / "1.png").rename(self.folder / "unexported.png")
        with self.assertRaisesRegex(ValueError, "Missing screenshot"):
            self.read()

    def test_all_requires_attachments_attributed_to_cases_across_suites(self):
        self.populate(verify_uni.mapped_tests("all"))
        self.assertEqual(set(self.read()["tests"]), set(self.expected))
        self.manifest[-1]["testIdentifier"] = self.cases[0]["nodeIdentifier"]
        with self.assertRaisesRegex(ValueError, "Missing screenshot"):
            self.read()

    def test_unreadable_screenshot_is_not_evidence(self):
        with self.assertRaisesRegex(ValueError, "Missing screenshot"):
            self.read(valid_png=False)


class JourneyTests(unittest.TestCase):
    def test_all_selects_every_mapped_test_with_unique_artifacts(self):
        mapped = verify_uni.mapped_tests("all")
        self.assertEqual(len(mapped), sum(map(len, verify_uni.JOURNEYS.values())))
        artifacts = [name for name in mapped.values() if name is not None]
        self.assertEqual(len(artifacts), len(set(artifacts)))

    def test_selected_journey_invokes_only_its_mapped_method(self):
        with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 65)) as run:
            result = verify_uni.execute_journey(self.folder, self.runner, "recipe-tags")
        selection = [arg for arg in run.call_args.args[0] if arg.startswith("-only-testing:")]
        self.assertEqual(selection, ["-only-testing:UniUITests/LibraryJourneyTests/testFilterByTagAndRestoreLibrary"])
        self.assertEqual(result["journey"], "recipe-tags")

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.folder = Path(tmp.name)
        self.runner = {"simulator": "test-device", "commit": "abc", "clean": True, "state": "Booted"}

    def test_xcode_can_shut_down_between_state_check_and_cleanup(self):
        error = subprocess.CalledProcessError(149, "simctl shutdown")
        with patch.object(verify_uni, "output", side_effect=error), patch.object(
            verify_uni, "simulator_details", side_effect=[{"state": "Booted"}, {"state": "Shutdown"}]
        ):
            verify_uni.restore_shutdown("test-device")

    def test_rejects_commit_or_worktree_change(self):
        report = json.dumps({"devices": [{"deviceId": "test-device"}]})
        for changed in ({"commit": "def", "clean": True}, {"commit": "abc", "clean": False}):
            with self.subTest(changed=changed), patch.multiple(
                verify_uni, output=Mock(return_value=report),
                read_evidence=Mock(return_value={}), revision=Mock(return_value=changed),
            ), patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0)):
                result = verify_uni.execute_journey(self.folder, self.runner, "recipe-import")
                self.assertEqual(result["status"], "blocked")
                self.assertIn("changed", result["error"])

    def test_failed_harness_still_records_evidence_and_cleans_up_owned_simulator(self):
        self.runner["state"] = "Shutdown"
        with patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 65)), \
                patch.object(verify_uni, "simulator_details", return_value={"state": "Booted"}), \
                patch.object(verify_uni, "output") as command:
            result = verify_uni.execute_journey(self.folder, self.runner, "recipe-import")
        command.assert_called_once_with("xcrun", "simctl", "shutdown", "test-device")
        self.assertEqual(result["status"], "blocked")
        self.assertIn("65", json.loads(Path(result["evidence"]).read_text())["error"])


class MappedScreenshotTests(unittest.TestCase):
    def test_every_mapped_screenshot_is_attached_by_a_ui_test(self):
        sources = "".join(
            path.read_text() for path in (verify_uni.ROOT / "Uni" / "UniUITests").rglob("*.swift")
        )
        missing = sorted(
            name
            for tests in verify_uni.JOURNEYS.values()
            for name in tests.values()
            if name and f'"{name}"' not in sources
        )
        self.assertEqual(missing, [])
