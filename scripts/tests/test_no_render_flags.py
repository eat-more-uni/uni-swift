import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ALLOWED = {
    "OPENAI_API_KEY",
    "PATH",
    "REEL_EXTRACTION_MODEL",
    "SOCIAL_EXTRACTION_MODEL",
    "SUPABASE_PUBLISHABLE_KEY",
    "SUPABASE_SECRET_KEY",
    "SUPABASE_URL",
    "WEB_EXTRACTION_MODEL",
}
PENDING_REMOVAL = {"SOCIAL_EGRESS_VERIFIED"}
READ = re.compile(r"os\.(?:environ\.get|environ|getenv)\(?\[?\s*[\"']([A-Z0-9_]+)[\"']")


class NoRenderFlagsTests(unittest.TestCase):
    def test_backend_reads_only_credentials_and_model_names_from_the_environment(self):
        offenders = []
        for path in sorted((ROOT / "operations" / "app").rglob("*.py")):
            for name in READ.findall(path.read_text()):
                if name not in ALLOWED | PENDING_REMOVAL:
                    offenders.append(f"{path.relative_to(ROOT)}: {name}")
        self.assertEqual(offenders, [], "behaviour must not depend on Render environment flags")


if __name__ == "__main__":
    unittest.main()
