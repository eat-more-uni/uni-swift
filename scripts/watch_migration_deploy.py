import json
import os
import subprocess
import sys
import time

CHECK_NAME = "Supabase Preview"
TIMEOUT_SECONDS = 900
POLL_SECONDS = 30


def state(check_runs):
    runs = [run for run in check_runs if run["name"] == CHECK_NAME]
    if not runs:
        return "missing"
    latest = max(runs, key=lambda run: run["id"])
    if latest["status"] != "completed":
        return "pending"
    return "success" if latest["conclusion"] in ("success", "neutral") else "failure"


FETCH_ATTEMPTS = 3
FETCH_RETRY_SECONDS = 5


def fetch(repo, sha, sleep=time.sleep):
    for attempt in range(FETCH_ATTEMPTS):
        try:
            output = subprocess.check_output(
                ["gh", "api", "--paginate", f"repos/{repo}/commits/{sha}/check-runs?per_page=100", "--jq", ".check_runs[]"],
                text=True)
            return [json.loads(line) for line in output.splitlines() if line.strip()]
        except subprocess.CalledProcessError:
            if attempt == FETCH_ATTEMPTS - 1:
                raise
            sleep(FETCH_RETRY_SECONDS)


def watch(repo, sha, sleep=time.sleep, clock=time.monotonic):
    deadline = clock() + TIMEOUT_SECONDS
    while True:
        result = state(fetch(repo, sha))
        if result in ("success", "failure") or clock() >= deadline:
            return result
        sleep(POLL_SECONDS)


def main():
    repo, sha = os.environ["GITHUB_REPOSITORY"], os.environ["GITHUB_SHA"]
    result = watch(repo, sha)
    print(f"{CHECK_NAME} on {sha[:12]}: {result}")
    return int(result != "success")


if __name__ == "__main__":
    sys.exit(main())
