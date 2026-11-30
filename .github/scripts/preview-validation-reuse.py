"""Find GitHub's successful PR validation of exactly the tree being shipped."""
import datetime
import json
import os
import re
import subprocess
from pathlib import Path

WORKFLOW = ".github/workflows/cloud-ci.yml"
# End the trial with the advisory Xcode Cloud split pilot.
PILOT_END = datetime.datetime(2026, 12, 6, 23, 59, 59, tzinfo=datetime.timezone.utc)
REQUIRED_STEPS = {
    "Verify pinned Xcode toolchain",
    "Verify release workflow contracts",
    "Verify Debug, Preview, and Release isolation contracts",
    "Compile app and all test targets",
    "Compile Preview configuration",
    "Execute non-UI unit and provider-contract tests",
}


def github(endpoint):
    return json.loads(subprocess.check_output(["gh", "api", endpoint], text=True, timeout=20))


def find_validation(repo, sha, tree, api=github):
    root = f"repos/{repo}"
    prs = [pr for pr in api(f"{root}/commits/{sha}/pulls")
           if pr["merged_at"] and pr["merge_commit_sha"] == sha
           and pr["base"]["ref"] == "testflight"
           and pr["base"]["repo"]["full_name"] == repo
           and pr["head"]["repo"] and pr["head"]["repo"]["full_name"] == repo]
    if len(prs) != 1:
        return None
    pr = prs[0]
    head = pr["head"]["sha"]
    runs = api(f"{root}/actions/workflows/cloud-ci.yml/runs?event=pull_request&head_sha={head}&per_page=1")["workflow_runs"]
    if not runs:
        return None
    run = runs[0]
    if (run["event"] != "pull_request" or run["path"] != WORKFLOW or run["head_sha"] != head
            or run["head_repository"]["full_name"] != repo or run["status"] != "completed"
            or run["conclusion"] != "success"):
        return None
    jobs = api(f"{root}/actions/runs/{run['id']}/attempts/{run['run_attempt']}/jobs")["jobs"]
    for job in jobs:
        if job["name"] != "Compile and unit tests" or job["conclusion"] != "success":
            continue
        passed = {step["name"] for step in job["steps"] if step["conclusion"] == "success"}
        if not REQUIRED_STEPS.issubset(passed):
            continue
        for name in passed:
            marker = re.fullmatch(rf"Validated PR {pr['number']} at ([a-f0-9]{{40}})", name)
            if marker:
                commit = api(f"{root}/git/commits/{marker[1]}")
                if (commit["sha"] == marker[1] and commit["tree"]["sha"] == tree
                        and len(commit["parents"]) == 2 and commit["parents"][1]["sha"] == head):
                    return run["html_url"]
    return None


def main():
    proof = None
    reason = "Full validation: no matching successful PR validation."
    if (os.environ["GITHUB_EVENT_NAME"] == "push" and os.environ["GITHUB_REF"] == "refs/heads/testflight"
            and os.environ.get("DISABLE_REUSE") != "true"
            and datetime.datetime.now(datetime.timezone.utc) < PILOT_END):
        try:
            tree = subprocess.check_output(["git", "rev-parse", "HEAD^{tree}"], text=True).strip()
            # Bootstrap and changes to the validation machinery take the full path.
            changed = subprocess.run(["git", "diff", "--quiet", "HEAD^", "HEAD", "--",
                                      ".github", "ci", "ci_scripts"]).returncode
            if changed == 0:
                proof = find_validation(os.environ["GITHUB_REPOSITORY"], os.environ["GITHUB_SHA"], tree)
            else:
                reason = "Full validation: CI inputs changed or the prior tree was unavailable."
            if proof:
                reason = f"Reused [PR validation]({proof}) for Git tree `{tree}`."
        except (subprocess.SubprocessError, OSError, ValueError, KeyError, TypeError) as exc:
            reason = f"Full validation: evidence lookup failed ({type(exc).__name__})."
    else:
        reason = "Full validation: manual run, non-pilot branch, disabled or expired pilot."
    print(reason)
    with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a") as summary:
        print(reason, file=summary)
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as output:
        print(f"reused={str(bool(proof)).lower()}", file=output)


if __name__ == "__main__":
    main()
