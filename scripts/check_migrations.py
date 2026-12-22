import argparse
import re
import subprocess
import sys
from pathlib import Path

MIGRATIONS = "supabase/migrations"
ALLOW_MARKER = re.compile(r"^--\s*allow-destructive:\s*\S+", re.M)
DOLLAR_BODY = re.compile(r"(\$[A-Za-z_]*\$).*?\1", re.S)
LINE_COMMENT = re.compile(r"--[^\n]*")
BLOCK_COMMENT = re.compile(r"/\*.*?\*/", re.S)
DESTRUCTIVE = (
    ("drops a table", re.compile(r"\bdrop\s+table\b")),
    ("drops a column", re.compile(r"\bdrop\s+column\b")),
    ("drops a schema", re.compile(r"\bdrop\s+schema\b")),
    ("drops a function", re.compile(r"\bdrop\s+function\b")),
    ("truncates a table", re.compile(r"\btruncate\b")),
    ("changes a column type", re.compile(r"\balter\s+column\b.*\btype\b")),
    ("adds NOT NULL to an existing column", re.compile(r"\balter\s+column\b.*\bset\s+not\s+null\b")),
    ("adds a unique or primary key constraint", re.compile(r"\badd\s+(constraint\s+\S+\s+)?(unique|primary\s+key)\b")),
    ("deletes rows without WHERE", re.compile(r"^\s*delete\s+from\b(?!.*\bwhere\b)")),
    ("updates rows without WHERE", re.compile(r"^\s*update\b(?!.*\bwhere\b)")),
)


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout


def statements(sql):
    bare = BLOCK_COMMENT.sub(" ", LINE_COMMENT.sub(" ", DOLLAR_BODY.sub(" $$ ", sql)))
    return [" ".join(part.split()).lower() for part in bare.split(";") if part.strip()]


def destructive_findings(sql):
    return sorted({label for statement in statements(sql) for label, pattern in DESTRUCTIVE if pattern.search(statement)})


def version(path):
    return Path(path).name.split("_", 1)[0]


def check(base, head="HEAD"):
    changes = [line.split("\t") for line in git("diff", "--name-status", "-M", f"{base}...{head}", "--", MIGRATIONS).splitlines()]
    latest = max((version(path) for path in git("ls-tree", "-r", "--name-only", base, MIGRATIONS + "/").split()), default="")
    problems = []
    for status, *paths in changes:
        if status[0] != "A":
            problems.append(f"{paths[0]}: already on {base}; ship a new migration instead of changing it")
            continue
        path = paths[0]
        if version(path) <= latest:
            problems.append(f"{path}: version is not newer than {latest} on {base}")
        sql = git("show", f"{head}:{path}")
        if not ALLOW_MARKER.search(sql):
            problems += [f"{path}: {label}; add a '-- allow-destructive: <reason>' line if intended"
                         for label in destructive_findings(sql)]
    return problems


def main():
    parser = argparse.ArgumentParser(description="Reject unsafe changes to Supabase migrations")
    parser.add_argument("base", nargs="?", default="origin/main")
    problems = check(parser.parse_args().base)
    for problem in problems:
        print(problem)
    return int(bool(problems))


if __name__ == "__main__":
    sys.exit(main())
