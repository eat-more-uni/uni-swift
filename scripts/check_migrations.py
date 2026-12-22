import argparse
import re
import subprocess
import sys
from pathlib import Path

MIGRATIONS = "supabase/migrations"
ALLOW_MARKER = re.compile(r"^--\s*allow-destructive:\s*\S+", re.M)
FUNCTION_BODY = re.compile(
    r"(create\s+(?:or\s+replace\s+)?(?:function|procedure)\b[^;$]*?)(\$[A-Za-z_]*\$).*?\2", re.S | re.I)
DO_WRAPPER = re.compile(r"\bdo\s+(?:language\s+\w+\s+)?(\$[A-Za-z_]*\$)(.*?)\1", re.S | re.I)
LINE_COMMENT = re.compile(r"--[^\n]*")
BLOCK_COMMENT = re.compile(r"/\*.*?\*/", re.S)
INNERMOST_PARENS = re.compile(r"\([^()]*\)")
STATEMENT_START = r"(?:^|\b(?:begin|then|else|as)\s+)"
ALTER_TABLE = r"\balter\s+table\b.*"
DESTRUCTIVE = (
    ("drops a table", False, re.compile(r"\bdrop\s+table\b")),
    ("drops a column", False, re.compile(
        r"\bdrop\s+column\b|" + ALTER_TABLE + r"\bdrop\s+(?!constraint\b|default\b|not\s+null\b|identity\b|expression\b)\w")),
    ("drops a schema", False, re.compile(r"\bdrop\s+schema\b")),
    ("drops a function", False, re.compile(r"\bdrop\s+function\b")),
    ("truncates a table", False, re.compile(r"\btruncate\b")),
    ("changes a column type", False, re.compile(ALTER_TABLE + r"\balter\s+(?:column\s+)?\S+\s+(?:set\s+data\s+)?type\b")),
    ("adds NOT NULL to an existing column", False, re.compile(
        ALTER_TABLE + r"\balter\s+(?:column\s+)?\S+\s+set\s+not\s+null\b")),
    ("adds a unique or primary key constraint", False, re.compile(
        r"\badd\s+(?:constraint\s+\S+\s+)?(?:unique|primary\s+key)\b|\bcreate\s+unique\s+index\b")),
    ("deletes rows without WHERE", True, re.compile(STATEMENT_START + r"delete\s+from\b(?!.*\bwhere\b)")),
    ("updates rows without WHERE", True, re.compile(STATEMENT_START + r"update\s+\S+\s+set\b(?!.*\bwhere\b)")),
)


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout


def top_level(statement):
    while True:
        stripped = INNERMOST_PARENS.sub(" ", statement)
        if stripped == statement:
            return statement
        statement = stripped


def statements(sql):
    bare = DO_WRAPPER.sub(r" \2 ", FUNCTION_BODY.sub(r"\1 $$ ", sql))
    bare = BLOCK_COMMENT.sub(" ", LINE_COMMENT.sub(" ", bare))
    return [" ".join(part.split()).lower() for part in bare.split(";") if part.strip()]


def destructive_findings(sql):
    return sorted({
        label
        for statement in statements(sql)
        for label, uses_top_level, pattern in DESTRUCTIVE
        if pattern.search(top_level(statement) if uses_top_level else statement)
    })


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
