import argparse
from datetime import datetime, timedelta, timezone
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile


REPO = "eat-more-uni/uni-swift"
BRANCH = "pr-evidence"
MARKER = "<!-- uni-pr-evidence -->"
MAX_DIMENSION = 1000
JPEG_QUALITY = 70
MAX_IMAGE_BYTES = 250_000
KEEP_COMMITS_PER_PR = 2
RETENTION_DAYS = 14
NAME = re.compile(r"[a-z0-9][a-z0-9-]*")
RUN_ERRORS = (OSError, ValueError, KeyError, TypeError, AttributeError, subprocess.CalledProcessError)


def run(*command, cwd=None):
    return subprocess.check_output(command, cwd=cwd, text=True).strip()


def sips_downscale(source, target):
    run("sips", "-Z", str(MAX_DIMENSION), "-s", "format", "jpeg", "-s", "formatOptions", str(JPEG_QUALITY),
        str(source), "--out", str(target))


class GitHub:
    def __init__(self, repo):
        self.repo = repo
        self.url = f"https://github.com/{repo}.git"

    def pr(self, number):
        return json.loads(run("gh", "pr", "view", str(number), "-R", self.repo,
                              "--json", "headRefOid,state,closedAt"))

    def upsert_comment(self, number, body):
        existing = run("gh", "api", f"repos/{self.repo}/issues/{number}/comments", "--paginate", "--jq",
                       f'.[] | select(.body | startswith("{MARKER}")) | .id').split()
        if existing:
            run("gh", "api", "-X", "PATCH", f"repos/{self.repo}/issues/comments/{existing[0]}", "-f", f"body={body}")
        else:
            run("gh", "api", f"repos/{self.repo}/issues/{number}/comments", "-f", f"body={body}")


def git(directory, *args):
    return run("git", "-C", str(directory), *args)


def open_branch(url, directory):
    remote = subprocess.run(["git", "ls-remote", "--exit-code", "--heads", url, BRANCH], capture_output=True)
    if remote.returncode == 0:
        run("git", "clone", "--quiet", "--single-branch", "--branch", BRANCH, url, str(directory))
        return True
    run("git", "init", "--quiet", "-b", BRANCH, str(directory))
    git(directory, "remote", "add", "origin", url)
    return False


def load_passed(path):
    record = json.loads(Path(path).read_text())
    if record.get("status") != "passed" or record.get("clean") is not True:
        raise ValueError(f"{path} is not a clean passing evidence record")
    return record


def pillow_downscale(source, target):
    from PIL import Image
    with Image.open(source) as image:
        image = image.convert("RGB")
        image.thumbnail((MAX_DIMENSION, MAX_DIMENSION))
        image.save(target, "JPEG", quality=JPEG_QUALITY)


def default_downscale(source, target):
    if shutil.which("sips"):
        sips_downscale(source, target)
    else:
        pillow_downscale(source, target)


def screenshot_sources(path, record):
    base = Path(path).resolve().parent
    sources = {}
    for name, relative in record["screenshots"].items():
        source = (base / relative).resolve()
        if not NAME.fullmatch(name) or not source.is_relative_to(base) or not source.is_file():
            raise ValueError(f"Unusable screenshot {name}")
        sources[name] = source
    return sources


def place(destination, sources, downscale):
    destination.mkdir(parents=True, exist_ok=True)
    for name, source in sources.items():
        target = destination / f"{name}.jpg"
        downscale(source, target)
        if target.stat().st_size > MAX_IMAGE_BYTES:
            raise ValueError(f"{name} is {target.stat().st_size} bytes after downscaling; limit is {MAX_IMAGE_BYTES}")


def render(repo, folder, after, before, status):
    def cell(role, name, present):
        if name not in present:
            return "—"
        return f"![{name}](https://github.com/{repo}/blob/{BRANCH}/{folder}/{role}/{name}.jpg?raw=true)"

    names = sorted({*after, *before})
    lines = [MARKER, "## Simulator evidence", "", status, ""]
    if before:
        lines += ["| Screenshot | Before | After |", "| --- | --- | --- |"]
        lines += [f"| `{n}` | {cell('before', n, before)} | {cell('after', n, after)} |" for n in names]
    else:
        lines += ["| Screenshot | After |", "| --- | --- |"]
        lines += [f"| `{n}` | {cell('after', n, after)} |" for n in names]
    return "\n".join(lines) + "\n"


def publish(github, pr, evidence, before_evidence, allow_outdated, now, downscale=default_downscale):
    after = load_passed(evidence)
    before = load_passed(before_evidence) if before_evidence else None
    head = github.pr(pr)["headRefOid"]
    outdated = after["commit"] != head
    if outdated and not allow_outdated:
        raise ValueError(f"Evidence is for {after['commit'][:12]} but PR #{pr} head is {head[:12]}")
    folder = f"pr-{pr}/{after['commit'][:12]}"
    passed = f"{len(after['tests'])} UI tests passed on first attempt" if after.get("tests") else "UI tests passed"
    status = (f"Outdated: captured at `{after['commit'][:12]}`; PR head is `{head[:12]}`." if outdated
              else f"Current: captured at PR head `{head[:12]}`; {passed}.")
    if before:
        status += f" Before images are from `{before['commit'][:12]}`."
    with tempfile.TemporaryDirectory() as scratch:
        work = Path(scratch) / "branch"
        open_branch(github.url, work)
        target = work / folder
        shutil.rmtree(target, ignore_errors=True)
        after_sources = screenshot_sources(evidence, after)
        before_sources = screenshot_sources(before_evidence, before) if before else {}
        place(target / "after", after_sources, downscale)
        if before:
            place(target / "before", before_sources, downscale)
        manifest = {"pr": pr, "commit": after["commit"], "published": now.isoformat(),
                    "before_commit": before["commit"] if before else None}
        (target / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
        git(work, "add", "-A")
        if git(work, "status", "--porcelain"):
            git(work, "commit", "--quiet", "-m", f"Add evidence for PR #{pr} at {after['commit'][:12]}")
            git(work, "push", "--quiet", "origin", f"HEAD:{BRANCH}")
    github.upsert_comment(pr, render(github.repo, folder, after_sources, before_sources, status))
    return {"status": "published", "folder": folder, "outdated": outdated,
            "images": len(after_sources) + len(before_sources)}


def folder_size(path):
    return sum(item.stat().st_size for item in path.rglob("*") if item.is_file())


def plan_prune(github, work, now, retention_days):
    by_pr = {}
    for manifest in sorted(work.glob("pr-*/*/manifest.json")):
        record = json.loads(manifest.read_text())
        by_pr.setdefault(record["pr"], []).append((record["published"], manifest.parent))
    remove, keep = [], []
    for pr, entries in sorted(by_pr.items()):
        entries.sort(reverse=True)
        details = github.pr(pr)
        closed = details["state"] != "OPEN"
        expired = closed and now - datetime.fromisoformat(details["closedAt"].replace("Z", "+00:00")) > timedelta(days=retention_days)
        for index, (_, folder) in enumerate(entries):
            (remove if expired or (not closed and index >= KEEP_COMMITS_PER_PR) else keep).append(folder)
    return remove, keep


def prune(github, now, retention_days=RETENTION_DAYS, apply=False):
    with tempfile.TemporaryDirectory() as scratch:
        work = Path(scratch) / "branch"
        if not open_branch(github.url, work):
            return {"status": "empty", "removed": [], "kept": [], "bytes": 0, "applied": False}
        remove, keep = plan_prune(github, work, now, retention_days)
        result = {"status": "planned", "removed": sorted(str(p.relative_to(work)) for p in remove),
                  "kept": sorted(str(p.relative_to(work)) for p in keep),
                  "bytes": sum(folder_size(p) for p in remove), "applied": False}
        if apply and remove:
            previous = git(work, "rev-parse", "HEAD")
            for folder in remove:
                shutil.rmtree(folder)
            for parent in {folder.parent for folder in remove}:
                if not any(parent.iterdir()):
                    parent.rmdir()
            git(work, "checkout", "--quiet", "--orphan", "squashed")
            git(work, "add", "-A")
            git(work, "commit", "--quiet", "--allow-empty", "-m", "Prune PR evidence")
            git(work, "push", "--quiet", f"--force-with-lease={BRANCH}:{previous}", "origin", f"HEAD:{BRANCH}")
            result.update(status="pruned", applied=True)
        return result


def main():
    parser = argparse.ArgumentParser(description="Publish and prune PR screenshot evidence on the pr-evidence branch")
    parser.add_argument("--repo", default=REPO)
    commands = parser.add_subparsers(dest="command", required=True)
    publishing = commands.add_parser("publish", help="Downscale screenshots, push them, and update the PR comment")
    publishing.add_argument("pr", type=int)
    publishing.add_argument("evidence", help="evidence.json from `verify_uni.py run` at the PR head")
    publishing.add_argument("--before", help="evidence.json from the base revision")
    publishing.add_argument("--allow-outdated", action="store_true", help="Publish with an Outdated label if the head moved")
    pruning = commands.add_parser("prune", help="Plan (default) or apply removal of expired evidence")
    pruning.add_argument("--days", type=int, default=RETENTION_DAYS)
    pruning.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    github = GitHub(args.repo)
    now = datetime.now(timezone.utc)
    try:
        result = (publish(github, args.pr, args.evidence, args.before, args.allow_outdated, now)
                  if args.command == "publish" else prune(github, now, args.days, args.apply))
    except RUN_ERRORS as error:
        result = {"status": "blocked", "error": str(error)}
    print(json.dumps(result, indent=2))
    return int(result["status"] == "blocked")


if __name__ == "__main__":
    raise SystemExit(main())
