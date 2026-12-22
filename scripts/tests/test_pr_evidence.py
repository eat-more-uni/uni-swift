from datetime import datetime, timedelta, timezone
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from scripts import pr_evidence

NOW = datetime(2026, 12, 22, tzinfo=timezone.utc)
HEAD = "a" * 40
BASE = "b" * 40
IDENTITY = {"GIT_AUTHOR_NAME": "t", "GIT_AUTHOR_EMAIL": "t@example.com",
            "GIT_COMMITTER_NAME": "t", "GIT_COMMITTER_EMAIL": "t@example.com"}


class FakeGitHub:
    def __init__(self, url, prs):
        self.repo = "owner/repo"
        self.url = url
        self.prs = prs
        self.comments = []

    def pr(self, number):
        return self.prs[number]

    def upsert_comment(self, number, body):
        self.comments.append((number, body))


def copy_downscale(source, target):
    shutil.copy(source, target)


class EvidenceBranchTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.tmp = Path(tmp.name)
        self.remote = self.tmp / "remote.git"
        subprocess.run(["git", "init", "--bare", "--quiet", str(self.remote)], check=True)
        environment = patch.dict(os.environ, IDENTITY)
        environment.start()
        self.addCleanup(environment.stop)
        self.github = FakeGitHub(str(self.remote), {7: {"headRefOid": HEAD, "state": "OPEN", "closedAt": None}})

    def evidence(self, name, commit, shots=("draft-deleted",), status="passed", payload=b"png"):
        folder = self.tmp / name
        (folder / "attachments").mkdir(parents=True)
        for shot in shots:
            (folder / "attachments" / f"{shot}.png").write_bytes(payload)
        record = {"status": status, "clean": True, "commit": commit, "tests": {"A/b": "Passed"},
                  "screenshots": {shot: f"attachments/{shot}.png" for shot in shots}}
        (folder / "evidence.json").write_text(json.dumps(record))
        return str(folder / "evidence.json")

    def publish(self, pr=7, before=None, allow_outdated=False, now=NOW, **kwargs):
        evidence = kwargs.pop("evidence", None) or self.evidence("after", HEAD)
        return pr_evidence.publish(self.github, pr, evidence, before, allow_outdated, now, copy_downscale)

    def remote_files(self):
        listing = subprocess.run(["git", "--git-dir", str(self.remote), "ls-tree", "-r", "--name-only", pr_evidence.BRANCH],
                                 capture_output=True, text=True)
        return listing.stdout.split()

    def remote_commits(self):
        return int(subprocess.check_output(["git", "--git-dir", str(self.remote), "rev-list", "--count", pr_evidence.BRANCH], text=True))

    def test_publish_pushes_downscaled_images_and_comments_with_branch_links(self):
        result = self.publish(before=self.evidence("before", BASE))
        self.assertEqual(result["images"], 2)
        self.assertFalse(result["outdated"])
        self.assertEqual(sorted(self.remote_files()), [
            f"pr-7/{HEAD[:12]}/after/draft-deleted.jpg",
            f"pr-7/{HEAD[:12]}/before/draft-deleted.jpg",
            f"pr-7/{HEAD[:12]}/manifest.json",
        ])
        number, body = self.github.comments[0]
        self.assertEqual(number, 7)
        self.assertTrue(body.startswith(pr_evidence.MARKER))
        self.assertIn("| Screenshot | Before | After |", body)
        self.assertIn(f"blob/pr-evidence/pr-7/{HEAD[:12]}/before/draft-deleted.jpg?raw=true", body)
        self.assertIn("Current", body)

    def test_after_only_table_has_no_before_column(self):
        self.publish()
        self.assertIn("| Screenshot | After |", self.github.comments[0][1])
        self.assertNotIn("Before", self.github.comments[0][1])

    def test_head_mismatch_is_refused_unless_labeled_outdated(self):
        stale = self.evidence("stale", "c" * 40)
        with self.assertRaisesRegex(ValueError, "head is"):
            self.publish(evidence=stale)
        self.assertEqual(self.github.comments, [])
        result = self.publish(evidence=stale, allow_outdated=True)
        self.assertTrue(result["outdated"])
        self.assertIn("Outdated", self.github.comments[0][1])

    def test_failed_or_dirty_evidence_is_refused(self):
        with self.assertRaisesRegex(ValueError, "passing"):
            self.publish(evidence=self.evidence("failed", HEAD, status="blocked"))

    def test_oversize_image_is_refused_before_pushing(self):
        big = self.evidence("big", HEAD, payload=b"x" * (pr_evidence.MAX_IMAGE_BYTES + 1))
        with self.assertRaisesRegex(ValueError, "limit"):
            self.publish(evidence=big)
        self.assertEqual(self.remote_files(), [])

    def test_screenshot_path_escape_is_refused(self):
        path = Path(self.evidence("escape", HEAD))
        record = json.loads(path.read_text())
        record["screenshots"] = {"draft-deleted": "../remote.git/HEAD"}
        path.write_text(json.dumps(record))
        with self.assertRaisesRegex(ValueError, "Unusable"):
            self.publish(evidence=str(path))

    def test_republish_replaces_folder_and_keeps_one_comment_target(self):
        self.publish()
        self.publish(evidence=self.evidence("again", HEAD, shots=("other-shot",)), now=NOW + timedelta(hours=1))
        self.assertEqual(sorted(self.remote_files()), [
            f"pr-7/{HEAD[:12]}/after/other-shot.jpg",
            f"pr-7/{HEAD[:12]}/manifest.json",
        ])
        self.assertEqual({number for number, _ in self.github.comments}, {7})

    def test_sips_command_downscales_to_jpeg(self):
        with patch.object(pr_evidence, "run") as run:
            pr_evidence.sips_downscale(Path("in.png"), Path("out.jpg"))
        run.assert_called_once_with("sips", "-Z", "1000", "-s", "format", "jpeg", "-s", "formatOptions", "70",
                                    "in.png", "--out", "out.jpg")

    @unittest.skipUnless(importlib.util.find_spec("PIL"), "Pillow is optional")
    def test_pillow_downscale_writes_bounded_jpeg(self):
        from PIL import Image
        source, target = self.tmp / "in.png", self.tmp / "out.jpg"
        Image.new("RGBA", (2000, 1000), (200, 100, 50, 255)).save(source)
        pr_evidence.pillow_downscale(source, target)
        with Image.open(target) as image:
            self.assertEqual((image.format, max(image.size)), ("JPEG", 1000))

    def test_default_downscale_prefers_sips_and_falls_back_to_pillow(self):
        with patch.object(pr_evidence.shutil, "which", return_value="/usr/bin/sips"), \
                patch.object(pr_evidence, "sips_downscale") as sips, patch.object(pr_evidence, "pillow_downscale") as pillow:
            pr_evidence.default_downscale("a", "b")
        sips.assert_called_once_with("a", "b")
        pillow.assert_not_called()
        with patch.object(pr_evidence.shutil, "which", return_value=None), \
                patch.object(pr_evidence, "sips_downscale") as sips, patch.object(pr_evidence, "pillow_downscale") as pillow:
            pr_evidence.default_downscale("a", "b")
        pillow.assert_called_once_with("a", "b")
        sips.assert_not_called()

    def test_recently_closed_pr_keeps_all_its_evidence(self):
        self.github.prs[9] = {"headRefOid": HEAD, "state": "MERGED", "closedAt": (NOW - timedelta(days=2)).isoformat().replace("+00:00", "Z")}
        for index, char in enumerate("123"):
            self.seed(9, char, NOW + timedelta(hours=index))
        self.assertEqual(pr_evidence.prune(self.github, NOW)["removed"], [])

    def test_malformed_evidence_is_reported_as_blocked(self):
        path = self.tmp / "evidence.json"
        path.write_text("[]")
        with patch.object(pr_evidence, "GitHub", return_value=self.github), \
                patch("sys.argv", ["pr_evidence", "publish", "7", str(path)]), patch("builtins.print"):
            self.assertEqual(pr_evidence.main(), 1)

    def seed(self, pr, commit_char, published):
        evidence = self.evidence(f"seed-{pr}-{commit_char}", commit_char * 40)
        pr_evidence.publish(self.github, pr, evidence, None, True, published, copy_downscale)

    def test_prune_plan_changes_nothing_and_apply_squashes_history(self):
        self.github.prs.update({
            7: {"headRefOid": HEAD, "state": "OPEN", "closedAt": None},
            8: {"headRefOid": HEAD, "state": "MERGED", "closedAt": (NOW - timedelta(days=30)).isoformat().replace("+00:00", "Z")},
            9: {"headRefOid": HEAD, "state": "MERGED", "closedAt": (NOW - timedelta(days=2)).isoformat().replace("+00:00", "Z")},
        })
        for index, char in enumerate("123"):
            self.seed(7, char, NOW + timedelta(hours=index))
        self.seed(8, "4", NOW)
        self.seed(9, "5", NOW)
        commits_before = self.remote_commits()
        planned = pr_evidence.prune(self.github, NOW)
        self.assertEqual(planned["status"], "planned")
        self.assertEqual(planned["removed"], [f"pr-7/{'1' * 12}", f"pr-8/{'4' * 12}"])
        self.assertEqual(self.remote_commits(), commits_before)
        applied = pr_evidence.prune(self.github, NOW, apply=True)
        self.assertTrue(applied["applied"])
        self.assertGreater(applied["bytes"], 0)
        self.assertEqual(self.remote_commits(), 1)
        remaining = {path.split("/manifest")[0] for path in self.remote_files() if path.endswith("manifest.json")}
        self.assertEqual(remaining, {f"pr-7/{'2' * 12}", f"pr-7/{'3' * 12}", f"pr-9/{'5' * 12}"})
        self.assertEqual(pr_evidence.prune(self.github, NOW)["removed"], [])

    def test_prune_without_branch_is_empty(self):
        self.assertEqual(pr_evidence.prune(self.github, NOW)["status"], "empty")


if __name__ == "__main__":
    unittest.main()
