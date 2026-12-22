import argparse
import re
import subprocess
import sys
from pathlib import Path

MIGRATIONS = "supabase/migrations"
ALLOW_MARKER = re.compile(r"^--\s*allow-destructive:\s*\S+", re.M)
DOLLAR_TAG = r"\$(?:[A-Za-z_]\w*)?\$"
FUNCTION_BODY = re.compile(
    r"(create\s+(?:or\s+replace\s+)?(?:function|procedure)\b[^;$]*?)(" + DOLLAR_TAG + r").*?\2", re.S | re.I)
DO_WRAPPER = re.compile(r"\bdo\s+(?:language\s+\w+\s+)?(" + DOLLAR_TAG + r")(.*?)\1", re.S | re.I)
LITERAL_OR_COMMENT = re.compile(r"'(?:[^']|'')*'|--[^\n]*|/\*.*?\*/", re.S)
INNERMOST_PARENS = re.compile(r"\([^()]*\)")
STATEMENT_START = r"(?:^|\b(?:begin|then|else|as|loop|materialized)\s+|[()]\s*)"
DELETE_START = re.compile(STATEMENT_START + r"(delete\s+from\b)")
UPDATE_START = re.compile(STATEMENT_START + r"(update\s+(?:only\s+)?\S+(?:\s+(?:as\s+)?\w+)?\s+set\b)")
WHERE = re.compile(r"\bwhere\b")
ALTER_TABLE = r"\balter\s+table\b.*"
UNIQUE_ON_TABLE = re.compile(
    r"\bcreate\s+unique\s+index\b.*?\bon\s+(?:only\s+)?(\S+)|\balter\s+table\s+(?:only\s+)?(?:if\s+exists\s+)?(\S+)\s+add\b")
CREATE_TABLE = re.compile(r"\bcreate\s+(?:unlogged\s+)?table\s+(?:if\s+not\s+exists\s+)?(\S+)")
DESTRUCTIVE = (
    ("drops a table", re.compile(r"\bdrop\s+table\b")),
    ("drops a column", re.compile(
        r"\bdrop\s+column\b|" + ALTER_TABLE + r"\bdrop\s+(?!constraint\b|default\b|not\s+null\b|identity\b|expression\b)\w")),
    ("drops a schema", re.compile(r"\bdrop\s+schema\b")),
    ("drops a function", re.compile(r"\bdrop\s+function\b")),
    ("truncates a table", re.compile(r"\btruncate\b")),
    ("changes a column type", re.compile(ALTER_TABLE + r"\balter\s+(?:column\s+)?\S+\s+(?:set\s+data\s+)?type\b")),
    ("adds NOT NULL to an existing column", re.compile(
        ALTER_TABLE + r"\balter\s+(?:column\s+)?\S+\s+set\s+not\s+null\b")),
)
UNIQUE_CONSTRAINT = (
    "adds a unique or primary key constraint",
    re.compile(r"\badd\s+(?:constraint\s+\S+\s+)?(?:unique|primary\s+key)\b|\bcreate\s+unique\s+index\b"),
)


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True, check=True).stdout


def top_level(text):
    while True:
        stripped = INNERMOST_PARENS.sub(" ", text)
        if stripped == text:
            return text
        text = stripped


def enclosed_span(statement, start):
    depth = 0
    for index in range(start, len(statement)):
        depth += {"(": 1, ")": -1}.get(statement[index], 0)
        if depth < 0:
            return statement[start:index]
    return statement[start:]


def row_changes_without_where(statement):
    labels = set()
    for label, start in (("deletes rows without WHERE", DELETE_START), ("updates rows without WHERE", UPDATE_START)):
        for match in start.finditer(statement):
            if not WHERE.search(top_level(enclosed_span(statement, match.start(1)))):
                labels.add(label)
    return labels


def normalized_name(name):
    return re.split(r"[(,]", name.replace('"', "").removeprefix("public."))[0]


def statements(sql):
    bare = LITERAL_OR_COMMENT.sub(lambda m: "''" if m.group().startswith("'") else " ", sql)
    bare = DO_WRAPPER.sub(r" \2 ", FUNCTION_BODY.sub(r"\1 $$ ", bare))
    return [" ".join(part.split()).lower() for part in bare.split(";") if part.strip()]


def destructive_findings(sql):
    parsed = statements(sql)
    created = {normalized_name(m.group(1)) for statement in parsed for m in CREATE_TABLE.finditer(statement)}
    labels = set()
    for statement in parsed:
        labels |= row_changes_without_where(statement)
        labels |= {label for label, pattern in DESTRUCTIVE if pattern.search(statement)}
        if UNIQUE_CONSTRAINT[1].search(statement):
            target = UNIQUE_ON_TABLE.search(statement)
            table = normalized_name(next(group for group in target.groups() if group)) if target else None
            if table not in created:
                labels.add(UNIQUE_CONSTRAINT[0])
    return sorted(labels)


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
