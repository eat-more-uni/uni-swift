"""Linux checks for the real post-clone script; not native XCTest evidence."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET


UNI = Path(__file__).resolve().parents[2]
FIXTURE_ENV = {
    "CI_WORKFLOW": "Uni PR Verification Tests",
    "CI_XCODE_SCHEME": "Uni PR Verification",
    "UNI_PR_FIXTURE": "1",
    "CI_START_CONDITION": "manual",
    "CI_XCODEBUILD_ACTION": "build-for-testing",
}
CONFIG_INPUTS = (
    "SUPABASE_URL", "SUPABASE_PUBLISHABLE_KEY", "API_BASE_URL",
    "LOCAL_API_BASE_URL", "LOCAL_SUPABASE_URL", "LOCAL_SUPABASE_PUBLISHABLE_KEY",
)


class PRFixtureConfigTests(unittest.TestCase):
    def run_script(self, values):
        # Disposable test-owned copies only; never read a developer's Secrets file.
        with tempfile.TemporaryDirectory(prefix="uni-pr-config-") as directory:
            root = Path(directory)
            script_dir = root / "ci_scripts"
            script_dir.mkdir()
            script = script_dir / "ci_post_clone.sh"
            shutil.copyfile(UNI / "ci_scripts/ci_post_clone.sh", script)
            env = {"PATH": os.environ["PATH"], **values}
            result = subprocess.run(["sh", str(script)], env=env, text=True,
                                    capture_output=True, check=False)
            config = root / "Secrets.xcconfig"
            return result, config.read_text() if config.exists() else None

    def assert_rejected(self, values):
        result, config = self.run_script(values)
        self.assertNotEqual(result.returncode, 0)
        self.assertIsNone(config, result.stderr)

    def test_fixture_writes_only_synthetic_config(self):
        result, config = self.run_script(FIXTURE_ENV)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(config, "\n".join([
            "SUPABASE_URL = https:/$()/fixture.invalid",
            "SUPABASE_PUBLISHABLE_KEY = synthetic-unused-key",
            "API_BASE_URL = https:/$()/fixture.invalid",
            "LOCAL_API_BASE_URL = https:/$()/fixture.invalid",
            "LOCAL_SUPABASE_URL = https:/$()/fixture.invalid",
            "LOCAL_SUPABASE_PUBLISHABLE_KEY = synthetic-unused-key",
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS = $(inherited) UNI_PR_FIXTURE",
            "",
        ]))

    def test_missing_opt_in_is_rejected(self):
        self.assert_rejected({k: v for k, v in FIXTURE_ENV.items() if k != "UNI_PR_FIXTURE"})

    def test_wrong_opt_in_is_rejected(self):
        self.assert_rejected({**FIXTURE_ENV, "UNI_PR_FIXTURE": "true"})

    def test_wrong_workflow_is_rejected(self):
        self.assert_rejected({**FIXTURE_ENV, "CI_WORKFLOW": "Main TestFlight"})

    def test_wrong_scheme_is_rejected(self):
        self.assert_rejected({**FIXTURE_ENV, "CI_XCODE_SCHEME": "Uni TestFlight"})

    def test_nonmanual_start_is_rejected(self):
        for condition in ("", "push", "pr_open", "schedule", "manual_rebuild"):
            with self.subTest(condition=condition):
                self.assert_rejected({**FIXTURE_ENV, "CI_START_CONDITION": condition})

    def test_nontest_action_is_rejected(self):
        for action in ("", "build", "archive", "analyze"):
            with self.subTest(action=action):
                self.assert_rejected({**FIXTURE_ENV, "CI_XCODEBUILD_ACTION": action})

    def test_test_without_building_is_allowed(self):
        result, config = self.run_script({**FIXTURE_ENV, "CI_XCODEBUILD_ACTION": "test-without-building"})
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIsNotNone(config)

    def test_scheme_alone_cannot_fall_through_to_normal_config(self):
        self.assert_rejected({"CI_XCODE_SCHEME": "Uni PR Verification",
                              **{key: "synthetic-control" for key in CONFIG_INPUTS}})

    def test_all_inherited_service_values_are_rejected(self):
        for name in CONFIG_INPUTS:
            with self.subTest(name=name):
                self.assert_rejected({**FIXTURE_ENV, name: "synthetic-control"})

    def test_normal_workflow_still_requires_configuration(self):
        self.assert_rejected({"CI_WORKFLOW": "Main TestFlight"})

    def test_normal_workflow_output_is_unchanged(self):
        result, config = self.run_script({
            "CI_WORKFLOW": "Main TestFlight",
            "SUPABASE_URL": "https://control.invalid",
            "SUPABASE_PUBLISHABLE_KEY": "synthetic-control-key",
            "API_BASE_URL": "https://api.control.invalid",
        })
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(config, "SUPABASE_URL = https:/$()/control.invalid\n"
                         "SUPABASE_PUBLISHABLE_KEY = synthetic-control-key\n"
                         "API_BASE_URL = https:/$()/api.control.invalid\n")

    def test_scheme_selects_only_the_three_journey_tests(self):
        scheme = ET.parse(UNI / "Uni.xcodeproj/xcshareddata/xcschemes/Uni PR Verification.xcscheme")
        action = scheme.find("TestAction")
        assert action is not None
        self.assertEqual(action.attrib["buildConfiguration"], "Debug")
        self.assertEqual([node.attrib["Identifier"] for node in action.findall(".//SelectedTests/Test")],
                         ["PRImportJourneyTests"])
        self.assertEqual(len(action.findall(".//TestableReference")), 1)
        self.assertIsNone(scheme.find("ArchiveAction"))
        variable = action.find("EnvironmentVariables/EnvironmentVariable")
        assert variable is not None
        self.assertEqual(variable.attrib, {"key": "UNI_PR_JOURNEY_TESTS", "value": "1", "isEnabled": "YES"})
        tests = (UNI / "UniUITests/PRImportJourneyTests.swift").read_text()
        self.assertEqual(tests.count("func test"), 3)


if __name__ == "__main__":
    unittest.main()
