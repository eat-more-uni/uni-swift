"""Exercise Cloud configuration in disposable directories; no native XCTest."""
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import tempfile
import unittest
import xml.etree.ElementTree as ET


UNI = Path(__file__).resolve().parents[2]
SCRIPTS = UNI / "ci_scripts"
PRE_BUILD = SCRIPTS / "ci_pre_xcodebuild.sh"
SCHEMES = UNI / "Uni.xcodeproj/xcshareddata/xcschemes"
VERIFY_IOS = UNI.parent / "scripts/verify-ios"
PINNED_XCODE = (UNI.parent / ".xcode-version").read_text().strip()
APP_CONFIG = {
    "SUPABASE_URL": "https://control.invalid",
    "SUPABASE_PUBLISHABLE_KEY": "synthetic-control-key",
    "API_BASE_URL": "https://api.control.invalid",
}
CONFIG_INPUTS = (*APP_CONFIG, "LOCAL_API_BASE_URL", "LOCAL_SUPABASE_URL", "LOCAL_SUPABASE_PUBLISHABLE_KEY")
EXPECTED_CONFIG = (
    "SUPABASE_URL = https:/$()/control.invalid\n"
    "SUPABASE_PUBLISHABLE_KEY = synthetic-control-key\n"
    "API_BASE_URL = https:/$()/api.control.invalid\n"
)


class XcodeCloudTests(unittest.TestCase):
    @staticmethod
    def fake_xcode(directory, version):
        """Put an xcodebuild that reports `version` first on PATH."""
        bin_dir = Path(directory) / "bin"
        bin_dir.mkdir()
        tool = bin_dir / "xcodebuild"
        tool.write_text(f"#!/bin/sh\nprintf 'Xcode {version}\\nBuild version 0\\n'\n")
        tool.chmod(0o755)
        return f"{bin_dir}{os.pathsep}{os.defpath}"

    def run_hook(self, values, *, existing=None, config_filename="Secrets.xcconfig",
                 xcode=PINNED_XCODE, pinned=PINNED_XCODE):
        with tempfile.TemporaryDirectory(prefix="uni-cloud-config-") as directory:
            if pinned is not None:
                (Path(directory) / ".xcode-version").write_text(pinned + "\n")
            root = Path(directory) / "Uni"
            script_dir = root / "ci_scripts"
            script_dir.mkdir(parents=True)
            script = script_dir / PRE_BUILD.name
            shutil.copy2(PRE_BUILD, script)
            config = root / config_filename
            if existing is not None:
                config.write_text(existing)
            result = subprocess.run([script], env={"PATH": self.fake_xcode(directory, xcode), **values},
                                    cwd=script_dir, text=True, capture_output=True, check=False, timeout=10)
            for value in (values.get(name) for name in CONFIG_INPUTS):
                if value:
                    self.assertFalse(value in result.stdout + result.stderr, "Hook printed a config value")
            if config_filename != "Secrets.xcconfig":
                self.assertFalse((root / "Secrets.xcconfig").exists())
            written = config.read_text() if config.exists() else None
            mode = stat.S_IMODE(config.stat().st_mode) if config.exists() else None
            return result, written, mode

    def test_every_action_needs_the_pinned_xcode(self):
        for action, inputs in (("build-for-testing", {}), ("test-without-building", {}),
                               ("archive", APP_CONFIG)):
            for xcode, pinned, message in (("27.0", PINNED_XCODE, "Set the workflow Environment to Xcode"),
                                           (PINNED_XCODE, None, "Missing .xcode-version")):
                with self.subTest(action=action, xcode=xcode, pinned=pinned):
                    result, config, _ = self.run_hook({"CI_XCODEBUILD_ACTION": action, **inputs},
                                                      xcode=xcode, pinned=pinned)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn(message, result.stderr)
                    self.assertIsNone(config)

    def test_pinned_xcode_is_a_plain_version(self):
        self.assertRegex(PINNED_XCODE, r"^\d+\.\d+(\.\d+)?$")

    def test_verify_ios_refuses_another_xcode_before_testing(self):
        with tempfile.TemporaryDirectory(prefix="uni-verify-") as directory:
            repo = Path(directory) / "repo"
            (repo / "scripts").mkdir(parents=True)
            subprocess.run(["git", "init", "-q", str(repo)], check=True)
            (repo / ".xcode-version").write_text(PINNED_XCODE + "\n")
            script = repo / "scripts/verify-ios"
            shutil.copy2(VERIFY_IOS, script)
            path = self.fake_xcode(directory, "27.0")
            run = lambda extra: subprocess.run([script], env={"PATH": path, **extra}, cwd=repo,
                                               text=True, capture_output=True, check=False, timeout=10)
            refused = run({})
            self.assertNotEqual(refused.returncode, 0)
            self.assertIn(f"pins {PINNED_XCODE}", refused.stderr)
            # The override only gets past the check; the fake xcodebuild then
            # has no simulators to list, so it still fails, but later.
            allowed = run({"UNI_ALLOW_XCODE_MISMATCH": "1", "UNI_SIMULATOR_ID": "none"})
            self.assertIn("not PR evidence", allowed.stderr)

    def test_hook_is_executable_and_no_post_clone_guard_remains(self):
        self.assertTrue(PRE_BUILD.stat().st_mode & stat.S_IXUSR)
        self.assertFalse((SCRIPTS / "ci_post_clone.sh").exists())

    def test_test_phases_need_only_apple_action_metadata_and_write_nothing(self):
        for action in ("build-for-testing", "test-without-building"):
            with self.subTest(action=action):
                result, config, _ = self.run_hook({"CI_XCODEBUILD_ACTION": action})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIsNone(config)

    def test_no_scheme_workflow_start_or_legacy_fixture_coupling(self):
        for start in ("manual", "pr_open", "push", ""):
            with self.subTest(start=start):
                result, config, _ = self.run_hook({
                    "CI_XCODEBUILD_ACTION": "build-for-testing",
                    "CI_WORKFLOW": "Renamed workflow", "CI_START_CONDITION": start,
                    "CI_XCODE_SCHEME": "", "UNI_PR_FIXTURE": "old-setting",
                })
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIsNone(config)

    def test_test_build_rejects_existing_config_without_touching_it(self):
        for filename in ("Secrets.xcconfig", "Local.xcconfig"):
            with self.subTest(filename=filename):
                result, config, _ = self.run_hook({"CI_XCODEBUILD_ACTION": "build-for-testing"},
                                                  existing=EXPECTED_CONFIG, config_filename=filename)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Use a clean checkout", result.stderr)
                self.assertFalse(any(line.partition(" = ")[2] in result.stdout + result.stderr
                                     for line in EXPECTED_CONFIG.splitlines()), "Hook printed a config value")
                self.assertEqual(config, EXPECTED_CONFIG)

    def test_inherited_service_values_fail_without_writing_config(self):
        for action in ("build-for-testing", "test-without-building"):
            for name in CONFIG_INPUTS:
                with self.subTest(action=action, name=name):
                    result, config, _ = self.run_hook({
                        "CI_XCODEBUILD_ACTION": action, name: "synthetic-inherited-value",
                    })
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("Remove app service configuration", result.stderr)
                    self.assertIsNone(config)

    def test_main_testflight_archive_keeps_original_config_output(self):
        result, config, mode = self.run_hook({
            "CI_WORKFLOW": "Main TestFlight", "CI_XCODEBUILD_ACTION": "archive", **APP_CONFIG,
        })
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(config, EXPECTED_CONFIG)
        self.assertEqual(mode, 0o600)

    def test_missing_archive_configuration_fails_before_writing(self):
        for name in APP_CONFIG:
            with self.subTest(name=name):
                values = {**APP_CONFIG, "CI_XCODEBUILD_ACTION": "archive"}
                del values[name]
                result, config, _ = self.run_hook(values)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(f"Set {name}", result.stderr)
                self.assertIsNone(config)

    def test_build_and_analyze_keep_config_setup(self):
        for action in ("build", "analyze"):
            with self.subTest(action=action):
                result, config, _ = self.run_hook({"CI_XCODEBUILD_ACTION": action, **APP_CONFIG})
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(config, EXPECTED_CONFIG)

    def test_unset_empty_or_unknown_action_fails_closed(self):
        for action in ({}, {"CI_XCODEBUILD_ACTION": ""}, {"CI_XCODEBUILD_ACTION": "unrecognized"}):
            for inputs in ({}, APP_CONFIG):
                with self.subTest(action=action, configured=bool(inputs)):
                    result, config, _ = self.run_hook({**action, **inputs})
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn("Missing or unsupported CI_XCODEBUILD_ACTION", result.stderr)
                    self.assertIsNone(config)

    def test_uni_tests_is_the_only_scheme_that_runs_tests(self):
        for path in sorted(SCHEMES.glob("*.xcscheme")):
            action = ET.parse(path).find("TestAction")
            runs_tests = action is not None and (
                action.find("Testables/TestableReference") is not None
                or action.find("TestPlans/TestPlanReference") is not None
            )
            with self.subTest(scheme=path.stem):
                self.assertEqual(runs_tests, path.stem == "Uni Tests")

    def test_fast_suite_runs_every_unit_and_ui_test_without_service_config(self):
        scheme = ET.parse(SCHEMES / "Uni Tests.xcscheme")
        action = scheme.find("TestAction")
        assert action is not None
        self.assertEqual(action.attrib["buildConfiguration"], "Debug")
        self.assertEqual(action.attrib["shouldUseLaunchSchemeArgsEnv"], "NO")
        self.assertIsNone(action.find("EnvironmentVariables"))
        self.assertIsNone(action.find("CommandLineArguments"))
        self.assertIsNone(scheme.find("ArchiveAction"))
        reference, = action.findall("TestPlans/TestPlanReference")
        self.assertEqual(reference.attrib["default"], "YES")
        plan = json.loads((UNI / reference.attrib["reference"].removeprefix("container:")).read_text())
        self.assertEqual(plan["version"], 1)
        configuration, = plan["configurations"]
        self.assertEqual(configuration["options"], {})
        # One automatic retry; a retried pass is still reported in the result.
        self.assertEqual(plan["defaultOptions"], {
            "maximumTestRepetitions": 2, "testRepetitionMode": "retryOnFailure",
        })
        self.assertNotIn("environmentVariableEntries", json.dumps(plan))
        targets = {target["target"]["name"]: target for target in plan["testTargets"]}
        self.assertEqual(set(targets), {"UniTests", "UniUITests"})
        for target in targets.values():
            self.assertNotIn("selectedTests", target)
            self.assertNotIn("skippedTests", target)
        self.assertFalse(targets["UniUITests"]["parallelizable"])
        project = (UNI / "Uni.xcodeproj/project.pbxproj").read_text()
        for name, target in targets.items():
            self.assertEqual(target["target"]["containerPath"], "container:Uni.xcodeproj")
            self.assertIn(f'{target["target"]["identifier"]} /* {name} */ = {{', project)

    def test_ui_tests_are_journeys_not_template_placeholders(self):
        ui_tests = sorted(path.name for path in (UNI / "UniUITests").glob("*.swift"))
        self.assertEqual(ui_tests, ["PRImportJourneyTests.swift"])
        tests = (UNI / "UniUITests/PRImportJourneyTests.swift").read_text()
        self.assertCountEqual(re.findall(r"func (test\w+)\(", tests), [
            "testEnterDismissReopenHasOneImportRoute",
            "testCancelImportLeavesSeededLibraryUnchanged",
            "testSuccessOpensExactlyOneEditableUnpublishedDraft",
        ])
        self.assertNotIn("XCTSkip", tests)

if __name__ == "__main__":
    unittest.main()
