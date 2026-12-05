"""Find GitHub's successful PR validation of exactly the tree being shipped."""
import json
import os
import re
import subprocess
from pathlib import Path

WORKFLOW = ".github/workflows/cloud-ci.yml"
REUSE_MACHINERY = (".github/scripts/preview-validation-reuse.py", ".github/workflows/testflight.yml")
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


def passed_steps(job):
    return {step["name"] for step in job["steps"] if step["conclusion"] == "success"}


def verified_jobs(jobs, gate_steps):
    if REQUIRED_STEPS <= gate_steps:
        return True  # Earlier Cloud CI runs performed every check in the required job.
    if "Require successful validation" not in gate_steps:
        return False
    if "Accepted parallel Xcode Cloud validation" in gate_steps:
        name = "Check parallel Xcode Cloud results"
        required = {"Verify Apple device and simulator checks"}
    else:
        name = "GitHub compile and unit tests"
        required = REQUIRED_STEPS
    return any(job["name"] == name and job["conclusion"] == "success" and required <= passed_steps(job)
               for job in jobs)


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
        passed = passed_steps(job)
        if not verified_jobs(jobs, passed):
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
            and os.environ.get("DISABLE_REUSE") != "true"):
        try:
            tree = subprocess.check_output(["git", "rev-parse", "HEAD^{tree}"], text=True).strip()
            # The PR run already executed its own workflows on this exact tree, so
            # only a change to how this evidence is found takes the full path.
            changed = subprocess.run(["git", "diff", "--quiet", "HEAD^", "HEAD", "--",
                                      *REUSE_MACHINERY]).returncode
            if changed == 0:
                proof = find_validation(os.environ["GITHUB_REPOSITORY"], os.environ["GITHUB_SHA"], tree)
            else:
                reason = "Full validation: the reuse rules changed or the prior tree was unavailable."
            if proof:
                reason = f"Reused [PR validation]({proof}) for Git tree `{tree}`."
        except (subprocess.SubprocessError, OSError, ValueError, KeyError, TypeError) as exc:
            reason = f"Full validation: evidence lookup failed ({type(exc).__name__})."
    else:
        reason = "Full validation: manual run, different branch or reuse disabled."
    print(reason)
    with Path(os.environ["GITHUB_STEP_SUMMARY"]).open("a") as summary:
        print(reason, file=summary)
    with Path(os.environ["GITHUB_OUTPUT"]).open("a") as output:
        print(f"reused={str(bool(proof)).lower()}", file=output)


if __name__ == "__main__":
    main()
