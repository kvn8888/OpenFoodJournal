# Agent tasks

Ad hoc macOS work (simulator captures, recordings, one-off xcodebuild or
benchmark runs) goes through one workflow, `.github/workflows/agent-task.yml`,
instead of a new workflow file per experiment.

1. Commit `ci/tasks/<name>.sh` on your branch. Names use lowercase letters,
   digits and hyphens.
2. Dispatch it on that branch:

   ```sh
   gh api -X POST repos/kvn8888/OpenFoodJournal/actions/workflows/agent-task.yml/dispatches \
     -f ref=<branch> -f 'inputs[task]=<name>' -f 'inputs[build]=app-and-tests'
   ```

3. Download the `agent-task-<name>-<run_id>` artifact.

The workflow checks out the branch, verifies the pinned Xcode, boots the
requested simulator in the background, optionally builds unsigned Debug
simulator products (`app-and-tests` or `screenshots`) with the shared compiler
cache, waits for the boot, runs the script and uploads its output for 14 days.

Scripts receive:

| Variable | Meaning |
|---|---|
| `TASK_OUTPUT` | Folder uploaded as the artifact. Write `summary.md` here to add it to the run summary. |
| `TASK_SIMULATOR_ID` | Booted simulator UDID. |
| `TASK_DERIVED_DATA` | DerivedData used by the optional build; products are in `Build/Products`. |
| `TASK_DEVICE`, `TASK_APPEARANCE` | Requested device name and `light`, `dark` or `both`. |
| `TASK_ARGS` | Free text from the dispatch. Treat it as data. |

The job has read-only repository access and no secrets, so tasks cannot sign,
upload to App Store Connect or call billable providers. Release work stays in
the release workflows. A dispatch on the same branch and task cancels the
previous run. GitHub only offers dispatch for workflows on the default branch,
so this works once `agent-task.yml` has been promoted to `app-store`.
