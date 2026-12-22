import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys

RULES_PATH = Path(__file__).resolve().parents[1] / ".github" / "check-rules.json"


def glob_pattern(glob):
    parts = []
    index = 0
    while index < len(glob):
        if glob.startswith("**/", index):
            parts.append("(?:.*/)?")
            index += 3
        elif glob.startswith("**", index):
            parts.append(".*")
            index += 2
        elif glob[index] == "*":
            parts.append("[^/]*")
            index += 1
        else:
            parts.append(re.escape(glob[index]))
            index += 1
    return re.compile("".join(parts) + r"\Z")


def matches(path, globs):
    return any(glob_pattern(glob).match(path) for glob in globs)


def load_rules(text):
    rules = json.loads(text)
    checks = rules["checks"]
    if not isinstance(checks, dict) or not all(isinstance(globs, list) for globs in checks.values()):
        raise ValueError("checks must map names to glob lists")
    if not isinstance(rules["ignore"], list):
        raise ValueError("ignore must be a glob list")
    every_glob = rules["ignore"] + [glob for globs in checks.values() for glob in globs]
    if not all(isinstance(glob, str) for glob in every_glob):
        raise ValueError("globs must be strings")
    return rules


def required_checks(changed_files, rules):
    names = set(rules["checks"])
    if not changed_files:
        return names
    required = set()
    for path in changed_files:
        if matches(path, rules["ignore"]):
            continue
        triggered = {name for name, globs in rules["checks"].items() if matches(path, globs)}
        required |= triggered or names
    return required


def changed_files(base):
    output = subprocess.check_output(["git", "diff", "--name-only", "--no-renames", f"{base}...HEAD"], text=True)
    return [line for line in output.splitlines() if line]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("check")
    parser.add_argument("--base")
    args = parser.parse_args()
    rules = load_rules(RULES_PATH.read_text())
    if args.check not in rules["checks"]:
        sys.exit(f"unknown check {args.check}")
    run = args.base is None or args.check in required_checks(changed_files(args.base), rules)
    line = f"run={str(run).lower()}"
    print(line)
    if os.environ.get("GITHUB_OUTPUT"):
        with open(os.environ["GITHUB_OUTPUT"], "a") as handle:
            handle.write(line + "\n")


if __name__ == "__main__":
    main()
