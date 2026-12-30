import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FORBIDDEN = ("import Contacts", "import ContactsUI", "CNContact", "NSContactsUsageDescription", "INFOPLIST_KEY_NSContacts")


class NoContactsAccessTests(unittest.TestCase):
    def test_app_never_references_the_contacts_framework_or_usage_key(self):
        tracked = subprocess.run(
            ["git", "ls-files", "Uni"], cwd=ROOT, capture_output=True, text=True, check=True
        ).stdout.splitlines()
        offenders = []
        for name in tracked:
            if not name.endswith((".swift", ".plist", ".pbxproj", ".xcconfig", ".entitlements")):
                continue
            text = (ROOT / name).read_text(errors="ignore")
            offenders += [f"{name}: {token}" for token in FORBIDDEN if token in text]
        self.assertEqual(offenders, [])


if __name__ == "__main__":
    unittest.main()
