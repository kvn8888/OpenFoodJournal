"""Decide whether the two Xcode Cloud PR actions validated this merge tree."""
import json
import os
import subprocess
import sys
import time

APPLE_APP = 117084
ACTIONS = {
    "OpenFoodJournal | OFJ Pilot · Simulator tests | Test - iOS",
    "OpenFoodJournal | OFJ Pilot · Device validation | Build - iOS",
}


def outcome(checks, head):
    # Select the newest attempt for each action. A later rerun invalidates an
    # earlier pass, even if the newer action hasn't completed yet.
    latest = {}
    for check in sorted(checks, key=lambda item: item["id"]):
        if (check["app"]["id"] == APPLE_APP and check["head_sha"] == head
                and check["name"] in ACTIONS):
            latest[check["name"]] = check
    for check in latest.values():
        if check["status"] == "completed" and check["conclusion"] in {"failure", "timed_out", "action_required"}:
            raise RuntimeError(f'{check["name"]} ended with {check["conclusion"]}: {check["html_url"]}')
    if len(latest) == len(ACTIONS) and all(
            check["status"] == "completed" and check["conclusion"] == "success"
            for check in latest.values()):
        for check in latest.values():
            print(f'{check["name"]}: {check["html_url"]}', flush=True)
        return "apple"
    return None


def choose():
    head = os.environ["PR_HEAD"]
    def tree(ref):
        return subprocess.check_output(["git", "rev-parse", ref + "^{tree}"], text=True).strip()

    if tree("HEAD") != tree(head):
        print("The PR source and merge trees differ. Running GitHub validation.")
        return "github"
    endpoint = f'repos/{os.environ["GITHUB_REPOSITORY"]}/commits/{head}/check-runs?app_id={APPLE_APP}&per_page=100'
    deadline = time.monotonic() + 10 * 60
    while time.monotonic() < deadline:
        try:
            fields = ".check_runs[] | {id,head_sha,name,app:{id:.app.id},status,conclusion,html_url} | @json"
            raw = subprocess.check_output(["gh", "api", "--paginate", endpoint, "--jq", fields], timeout=25)
            checks = [json.loads(line) for line in raw.splitlines()]
            provider = outcome(checks, head)
        except (subprocess.SubprocessError, OSError, ValueError, KeyError, TypeError) as exc:
            print(f"Apple check evidence unavailable ({type(exc).__name__}). Running GitHub validation.")
            return "github"
        if provider:
            return provider
        time.sleep(15)
    print("Apple checks did not complete within ten minutes. Running GitHub validation.")
    return "github"


if __name__ == "__main__":
    try:
        provider = choose()
    except RuntimeError as error:
        sys.exit(str(error))
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print(f"provider={provider}", file=output)
