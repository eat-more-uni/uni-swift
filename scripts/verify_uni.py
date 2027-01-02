import argparse
import fcntl
import json
import os
from pathlib import Path
import subprocess
import tempfile
import uuid


ROOT = Path(__file__).resolve().parents[1]
JOURNEYS = {
    "recipe-import": {
        "PRImportJourneyTests/testEnterDismissReopenHasOneImportRoute": None,
        "PRImportJourneyTests/testCancelImportLeavesSeededLibraryUnchanged": "cancel-library-unchanged",
        "PRImportJourneyTests/testSuccessOpensExactlyOneEditableUnpublishedDraft": "single-editable-unpublished-draft",
        "PRImportJourneyTests/testNoRecipeFailureOpensTextEntry": "no-recipe-text-entry",
    },
    "recipe-read-search": {
        "LibraryJourneyTests/testReadRecipeFromIngredientSearch": "recipe-instructions",
    },
    "recipe-tags": {
        "LibraryJourneyTests/testFilterByTagAndRestoreLibrary": "weeknight-filter",
    },
    "recipe-delete": {
        "LibraryJourneyTests/testCancelThenConfirmRecipeDeletion": "recipe-deleted",
    },
    "draft-delete": {
        "LibraryJourneyTests/testCancelThenDeleteDraftWithoutChangingPublishedRecipes": "draft-deleted",
    },
    "draft-tags": {
        "LibraryJourneyTests/testSaveAddedAndRemovedDraftTags": "draft-tags-saved",
    },
    "draft-late-page": {
        "LibraryJourneyTests/testLateDraftPageFailsThenLoadsOnRetry": "late-drafts-loaded",
    },
    "folder-late-page": {
        "LibraryJourneyTests/testLateRecipeFiledIntoFolderAfterPageRetry": "late-recipe-filed",
    },
    "recipe-edit-publish": {
        "LibraryJourneyTests/testSaveReopenAndPublishEditedDraft": "published-draft",
    },
    "folder-membership": {
        "LibraryJourneyTests/testFileAndUnfileRecipe": "recipe-in-folder",
    },
    "cook-mode": {
        "LibraryJourneyTests/testAdvanceAndFinishCookMode": "cook-completed",
    },
    "social-membership": {
        "SocialMembershipJourneyTests/testNewCookSkipsPhotoJoinsAndStartsPublic": "social-first-enrollment-defaults",
        "SocialMembershipJourneyTests/testTaggedImportShowsCreditAndOffersNoCopy": "social-tagged-import",
        "SocialMembershipJourneyTests/testHandleCollisionReturnsToHandleThenSucceeds": "social-collision-recovered",
        "SocialMembershipJourneyTests/testFailedSaveKeepsDraftAndRecovers": "social-save-recovered-kitchen",
        "SocialMembershipJourneyTests/testDecliningRulesJoinsNothingAndResumesTheDraftOnce": "social-declined-kitchen",
        "SocialMembershipJourneyTests/testReturningCookOnlyReviewsRules": "social-returning-member",
        "SocialMembershipJourneyTests/testMemberChangesAudienceDefaults": "social-edited-defaults",
        "SocialMembershipJourneyTests/testInvalidSessionClearsSocialProfileButKeepsKitchen": "social-invalid-session-kitchen",
        "SocialMembershipJourneyTests/testFriendsInviteLinkCanBeCreated": "social-invite-created",
        "SocialMembershipJourneyTests/testOpenedInviteIsAcceptedAsAPendingRequest": "social-invite-preview",
        "SocialMembershipJourneyTests/testNotNowDismissesAnInviteWithoutRequesting": None,
        "SocialMembershipJourneyTests/testFriendsSearchAcceptDeclineRemoveAndBadge": "social-friends-requests",
        "SocialMembershipJourneyTests/testProfileSegmentsListFixtureRecipesAndRemoveFromMenu": "social-cook-recipes",
        "SocialMembershipJourneyTests/testPrivateCookShowsNoRecipesAndNoFriendMenu": "social-cook-private-empty",
        "SocialMembershipJourneyTests/testBlockedCookShowsNoActionsAndNoLists": "social-cook-blocked",
        "SocialMembershipJourneyTests/testOwnProfileUsesSameSegments": "social-own-segments",
        "SocialMembershipJourneyTests/testNoPendingBadgeAfterLastRequestHandled": "social-no-badge",
        "SocialMembershipJourneyTests/testHiddenRecipeMealsShowLabelsWithoutLinks": "social-hidden-recipe",
    },
}
RUN_ERRORS = (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError)


def output(*command):
    return subprocess.check_output(command, cwd=ROOT, text=True).strip()


def revision():
    return {
        "commit": output("git", "rev-parse", "HEAD"),
        "clean": not output("git", "status", "--porcelain", "--untracked-files=normal"),
    }


def simulator_details(simulator):
    devices = json.loads(output("xcrun", "simctl", "list", "devices", "available", "-j"))["devices"]
    for runtime, entries in devices.items():
        for entry in entries:
            if ".iOS-" in runtime and entry["udid"] == simulator and entry["name"].startswith("iPhone"):
                return {"runtime": runtime, "device": entry["name"], "state": entry["state"]}
    raise ValueError(f"No available iPhone simulator with UDID {simulator}")


def doctor(simulator):
    version = output("xcodebuild", "-version").partition("\n")[0].removeprefix("Xcode ")
    pinned = (ROOT / ".xcode-version").read_text().strip()
    if version != pinned:
        raise ValueError(f"Xcode {version} is active; expected {pinned}")
    device = simulator_details(simulator)
    if device["state"] not in {"Booted", "Shutdown"}:
        raise ValueError(f"Simulator {simulator} is {device['state']}")
    return {**revision(), "xcode": version, "simulator": simulator, **device}


def require_fixture_checkout():
    try:
        output("env", "CI_XCODEBUILD_ACTION=build-for-testing",
               "sh", str(ROOT / "Uni" / "ci_scripts" / "ci_pre_xcodebuild.sh"))
    except subprocess.CalledProcessError as error:
        raise ValueError("Use a clean checkout without app service configuration for verification") from error


def test_cases(nodes):
    for node in nodes:
        if node["nodeType"] == "Test Case":
            yield node
        else:
            yield from test_cases(node.get("children", []))


def is_png(path):
    properties = output("sips", "-g", "format", "-g", "pixelWidth", "-g", "pixelHeight", str(path))
    fields = dict(line.strip().split(": ", 1) for line in properties.splitlines()[1:] if ": " in line)
    return fields.get("format") == "png" and all(
        int(fields.get(dimension, "0")) > 0 for dimension in ("pixelWidth", "pixelHeight")
    )


def read_evidence(report, folder, expected):
    cases = list(test_cases(report["testNodes"]))
    observed = {case["nodeIdentifier"].removesuffix("()"): case["result"] for case in cases}
    if len(cases) != len(expected) or observed != dict.fromkeys(expected, "Passed"):
        raise ValueError(f"Expected every mapped test to pass exactly once; observed {observed}")
    for case in cases:
        if any(child["nodeType"] == "Repetition" for child in case.get("children", [])):
            raise ValueError(f"Xcode retried {case['nodeIdentifier']}; not a first-attempt pass")
    manifest = json.loads((folder / "manifest.json").read_text())
    screenshots = {}
    for test, name in expected.items():
        if name is None:
            continue
        for item in manifest:
            if item["testIdentifier"].removesuffix("()") != test:
                continue
            for attachment in item["attachments"]:
                label = attachment["suggestedHumanReadableName"]
                if attachment["isAssociatedWithFailure"] or not (
                    label in {name, name + ".png"} or label.startswith(name + "_")
                ):
                    continue
                filename = attachment["exportedFileName"]
                path = folder / filename
                if (path.name == filename and path.suffix == ".png" and not path.is_symlink()
                        and path.is_file() and is_png(path)):
                    screenshots[name] = str(path.relative_to(folder.parent))
        if name not in screenshots:
            raise ValueError(f"Missing screenshot: {name}")
    return {"tests": observed, "screenshots": screenshots}


def restore_shutdown(simulator):
    if simulator_details(simulator)["state"] == "Shutdown":
        return
    try:
        output("xcrun", "simctl", "shutdown", simulator)
    except subprocess.CalledProcessError:
        if simulator_details(simulator)["state"] != "Shutdown":
            raise


def mapped_tests(journey):
    if journey != "all":
        return JOURNEYS[journey]
    return {test: artifact for tests in JOURNEYS.values() for test, artifact in tests.items()}


def execute_journey(folder, runner, journey):
    simulator = runner["simulator"]
    env = {**os.environ, "UNI_VERIFY_OUTPUT": str(folder), "UNI_SIMULATOR_ID": simulator,
           "UNI_ALLOW_XCODE_MISMATCH": "0"}
    expected = mapped_tests(journey)
    args = [str(ROOT / "scripts" / "verify-ios"), "-parallel-testing-enabled", "NO",
            *(f"-only-testing:UniUITests/{test}" for test in expected)]
    result = folder / "Uni Tests.xcresult"
    log_path = folder / "run.log"
    record = {"schema": 1, "journey": journey, **runner, "status": "blocked", "log": log_path.name}
    record.pop("state")
    try:
        with log_path.open("w") as log:
            run = subprocess.run(args, cwd=ROOT, env=env, stdout=log, stderr=subprocess.STDOUT)
        if run.returncode:
            raise ValueError(f"iOS harness exited {run.returncode}; see run.log")
        report = json.loads(output("xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(result)))
        if {device["deviceId"] for device in report["devices"]} != {simulator}:
            raise ValueError("Result bundle does not match the selected simulator")
        record.update(read_evidence(report, folder / "attachments", expected))
        if revision() != {"commit": runner["commit"], "clean": True}:
            raise ValueError("Commit or worktree changed during the run")
        record["status"] = "passed"
    except RUN_ERRORS as error:
        record["error"] = str(error)
    finally:
        if runner["state"] == "Shutdown":
            try:
                restore_shutdown(simulator)
            except RUN_ERRORS as error:
                record.update(status="blocked", cleanup_error=str(error))
        if result.is_dir():
            record["result_bundle"] = result.name
        (folder / "evidence.json").write_text(json.dumps(record, indent=2) + "\n")
    return {**record, "evidence": str(folder / "evidence.json")}


def run_journey(simulator, journey):
    locks = Path.home() / "Library" / "Caches" / "uni-verification" / "locks"
    locks.mkdir(parents=True, exist_ok=True)
    lock_path = locks / f"{simulator}.lock"
    with lock_path.open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as error:
            raise ValueError(f"Simulator {simulator} already has an active verification run") from error
        runner = doctor(simulator)
        if not runner["clean"]:
            raise ValueError("Verification requires a clean worktree so evidence identifies the exact commit")
        base = ROOT / ".build" / "verification"
        base.mkdir(parents=True, exist_ok=True)
        folder = Path(tempfile.mkdtemp(prefix=f"{journey}-", dir=base))
        return execute_journey(folder, runner, journey)


def main():
    parser = argparse.ArgumentParser(description="Produce revision-bound Uni simulator evidence")
    commands = parser.add_subparsers(dest="command", required=True)
    check = commands.add_parser("doctor", help="Check Xcode and an available simulator without booting it")
    run = commands.add_parser("run", help="Run a mapped fixture journey")
    run.add_argument("journey", choices=(*JOURNEYS, "all"))
    commands.add_parser("list", help="List mapped journeys and their required evidence")
    for command in (check, run):
        command.add_argument("--simulator", default=os.environ.get("UNI_SIMULATOR_ID"),
                             help="Dedicated iPhone simulator UDID (or set UNI_SIMULATOR_ID)")
    args = parser.parse_args()
    if args.command == "list":
        print(json.dumps(JOURNEYS, indent=2))
        return 0
    try:
        if not args.simulator:
            raise ValueError("Choose a dedicated iPhone simulator with --simulator or UNI_SIMULATOR_ID")
        simulator = str(uuid.UUID(args.simulator)).upper()
        require_fixture_checkout()
        result = ({"status": "ready", **doctor(simulator)} if args.command == "doctor"
                  else run_journey(simulator, args.journey))
    except RUN_ERRORS as error:
        result = {"status": "blocked", "error": str(error)}
    print(json.dumps(result, indent=2))
    return int(result["status"] == "blocked")


if __name__ == "__main__":
    raise SystemExit(main())
