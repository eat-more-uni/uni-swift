from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import check_rules

RULES = check_rules.load_rules(check_rules.RULES_PATH.read_text())
ALL = {"Uni | Uni Tests", "checks", "integration"}


def required(*paths):
    return check_rules.required_checks(list(paths), RULES)


class RequiredChecksTests(unittest.TestCase):
    def test_rule_names_match_the_merge_gate_checks(self):
        self.assertEqual(set(RULES["checks"]), ALL)

    def test_docs_only_changes_need_no_checks(self):
        self.assertEqual(required("docs/testing.md", "README.md", ".agents/skills/verify-uni/SKILL.md"), set())

    def test_swift_changes_need_only_the_app_suite(self):
        self.assertEqual(required("Uni/Uni/RecipeStore.swift", "Uni/UniTests/KitchenQueryTests.swift"), {"Uni | Uni Tests"})

    def test_files_read_by_the_checks_tests_need_checks_too(self):
        for path in ("Uni/UniShareExtension/RecipePage.js", "Uni/Uni.xcodeproj/project.pbxproj",
                     "Uni/Uni Tests.xctestplan", "Uni/UniUITests/CookTests.swift", ".xcode-version"):
            self.assertEqual(required(path), {"Uni | Uni Tests", "checks"}, path)

    def test_migrations_need_checks_and_integration(self):
        self.assertEqual(required("supabase/migrations/20261222000000_x.sql"), {"checks", "integration"})

    def test_backend_changes_need_only_checks(self):
        self.assertEqual(required("operations/app/main.py", "operations/tests/test_recipes.py"), {"checks"})

    def test_sql_changes_need_only_integration(self):
        self.assertEqual(required("supabase/tests/x.test.sql"), {"integration"})

    def test_ci_scripts_need_cloud_and_checks(self):
        self.assertEqual(required("Uni/ci_scripts/ci_pre_xcodebuild.sh"), {"Uni | Uni Tests", "checks"})

    def test_unknown_files_need_every_check(self):
        self.assertEqual(required("docs/a.md", "Gemfile"), ALL)

    def test_ignored_files_do_not_hide_required_checks(self):
        self.assertEqual(required("docs/a.md", "supabase/tests/x.test.sql"), {"integration"})

    def test_empty_diff_needs_every_check(self):
        self.assertEqual(required(), ALL)

    def test_editing_the_rules_runs_the_checks_they_gate(self):
        self.assertEqual(required(".github/check-rules.json"), {"checks", "integration"})

    def test_globs(self):
        self.assertTrue(check_rules.matches("a/b/c.md", ["**/*.md"]))
        self.assertTrue(check_rules.matches("c.md", ["**/*.md"]))
        self.assertFalse(check_rules.matches("a/b.txt", ["a/*.md"]))
        self.assertFalse(check_rules.matches("a/b/c.md", ["a/*.md"]))
        self.assertFalse(check_rules.matches("xdocs/a.md", ["docs/**"]))

    def test_rejects_malformed_rules(self):
        for text in ('{"checks": {"a": [1]}, "ignore": []}', '{"checks": []}', '{"checks": {"a": "x"}, "ignore": []}', '{"checks": {}, "ignore": "x"}'):
            with self.assertRaises((ValueError, KeyError)):
                check_rules.load_rules(text)


if __name__ == "__main__":
    unittest.main()
