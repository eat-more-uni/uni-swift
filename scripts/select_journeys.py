import argparse
import json
from pathlib import Path

try:
    from scripts import check_rules
except ImportError:
    import check_rules

CONFIG_PATH = Path(__file__).resolve().parents[1] / ".github" / "pr-journeys.json"


def load_config():
    return json.loads(CONFIG_PATH.read_text())


def verify_arguments(changed_files, config):
    if not changed_files or any(
        check_rules.matches(path, config["run_all_when_changed"]) for path in changed_files
    ):
        return []
    return ["-only-testing:UniTests", *(f"-only-testing:UniUITests/{test}" for test in config["always"])]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", required=True)
    args = parser.parse_args()
    print("\n".join(verify_arguments(check_rules.changed_files(args.base), load_config())))


if __name__ == "__main__":
    main()
