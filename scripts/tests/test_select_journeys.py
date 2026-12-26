from pathlib import Path
import re
import unittest

from scripts import select_journeys

ROOT = Path(__file__).resolve().parents[2]
CONFIG = select_journeys.load_config()


def selected(*paths):
    return select_journeys.verify_arguments(list(paths), CONFIG)


class SelectJourneysTests(unittest.TestCase):
    def test_app_changes_run_every_unit_test_and_the_short_list(self):
        self.assertEqual(
            selected("Uni/Uni/RecipeStore.swift", "docs/testing.md"),
            ["-only-testing:UniTests", *(f"-only-testing:UniUITests/{test}" for test in CONFIG["always"])])

    def test_changes_to_journeys_or_what_they_run_on_run_everything(self):
        for path in ("Uni/UniUITests/LibraryJourneyTests.swift", "Uni/Uni/PRImportFixture.swift",
                     "Uni/Uni/SocialMembershipFixture.swift", "Uni/Uni/UniApp.swift", ".xcode-version",
                     "Uni/Uni.xcodeproj/project.pbxproj", "Uni/Uni Tests.xctestplan", "scripts/verify-ios",
                     ".github/pr-journeys.json", ".github/workflows/uni-tests.yml"):
            self.assertEqual(selected("Uni/Uni/RecipeStore.swift", path), [], path)

    def test_an_unknown_diff_runs_everything(self):
        self.assertEqual(selected(), [])

    def test_listed_journeys_exist(self):
        for test in CONFIG["always"]:
            suite, case = test.split("/")
            source = (ROOT / "Uni/UniUITests" / f"{suite}.swift").read_text()
            self.assertRegex(source, rf"func {re.escape(case)}\(")


if __name__ == "__main__":
    unittest.main()
