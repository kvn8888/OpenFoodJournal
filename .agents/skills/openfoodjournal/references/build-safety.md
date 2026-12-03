# iOS builds and data isolation

On 2026-07-31, running a SwiftUI preview on the connected iPhone replaced the TestFlight app with a developer build. Ten days of journal entries became invisible, and recovery required a manual CloudKit export and import. Developer verification must not put the user's real journal at risk.

## Verify on Cloud CI

Do not run local `xcodebuild` for the shipping iOS app or use the physical iPhone for local development previews or app runs. Local verification previously interfered with signing artifacts in shared DerivedData. The availability of local simulator destinations can also change; never allow a development run to fall back to hardware. Authorized device UAT uses the separately installed OFJ Preview TestFlight app, not a local build.

[Cloud CI](../../../../.github/workflows/cloud-ci.yml) compiles all app and test targets on the hosted `xcode-27` runner, using job-local DerivedData, then executes the non-UI unit tests on a hosted simulator. Pull requests to `testflight` and `app-store` run it automatically. For an explicitly authorized manual verification run:

```sh
gh workflow run cloud-ci.yml --ref <branch>
```

Cloud CI boots the test simulator in the background, compiles app and test targets once for that simulator, builds the Preview configuration for a generic device on PRs and manual runs (release pushes skip it because the archive follows), then runs the simulator tests. It restores Xcode’s content-addressed compiler cache across eligible runs, with a fallback for changed sources on the same architecture and toolchain configuration. Signed archives, test results and other DerivedData products stay outside the cache.

PRs into `testflight` use the parallel Xcode Cloud simulator and device validation actions. The GitHub required check accepts both actions for the same Git tree or runs the full GitHub suite if evidence is unavailable. A failed Apple check blocks the PR. GitHub owns the signed Preview upload. See the [release guide](../../../../docs/cloud-release-workflow.md) for fallback and rollback controls.


Report compilation and test status based on observed results, not an unrun build. The isolated macOS Journal design playground is separate from the shipping iOS target; follow its own README for use.

## Ad hoc macOS runs use the Agent task workflow

Do not add a new workflow file for a one-off simulator capture, recording, benchmark or xcodebuild experiment. Commit `ci/tasks/<name>.sh` on the branch and dispatch `.github/workflows/agent-task.yml` on it; see [ci/tasks/README.md](../../../../ci/tasks/README.md). The job is read-only with no secrets, so release, signing and provider work stays in the release workflows. Changes under `ci/tasks/` do not trigger PR validation.

## App Store promotion reuses Preview validation

A PR into `app-store` and the `app-store` push skip the GitHub suite when the newest `preview/*` UAT release reachable from HEAD has the same `OpenFoodJournal/`, `OpenFoodJournal.xcodeproj/` and test files (`.github/scripts/app-store-validation-reuse.sh`). That Preview build shipped only after testflight validation passed. Set `DISABLE_APP_STORE_VALIDATION_REUSE=true` to force full validation. Release notes are applied by pulling the live version metadata and overlaying the reviewed fields, because `asc metadata push` refuses to delete fields missing from the directory. External TestFlight promotion takes `release-rc/*` Production RC tags (schema 3) and historical `testflight/*` tags (schema 2). Promotion PRs merge with a merge commit, so `app-store`-only release files stay reconciled with `testflight`.

## Preserve Debug, Preview, and Release isolation

| Contract | Release | Preview TestFlight | Debug |
|---|---|---|---|
| Bundle identifier | `k3vnc.OpenFoodJournal` | `k3vnc.OpenFoodJournal.preview` | `k3vnc.OpenFoodJournal.dev` |
| Display name | OpenFoodJournal | OFJ Preview | OFJ Dev |
| Entitlements | `OpenFoodJournal.entitlements` | `OpenFoodJournal-Preview.entitlements` | `OpenFoodJournal-Debug.entitlements` |
| CloudKit container | `iCloud.k3vnc.OpenFoodJournal` | `iCloud.k3vnc.OpenFoodJournal.preview` | `iCloud.k3vnc.OpenFoodJournal.dev` |
| HealthKit | User opt-in | Off by default; explicit warning and opt-in for shared Apple Health | Unavailable |
| Turso mirror | User opt-in | Optional; dedicated Preview database only | Disabled |
| Build number | Allocated by CI | Allocated by CI (`0` in project) | `0` |

Home Screen widgets were retired. All lanes now build the host app only; signed IPA verification rejects a stale embedded app extension. Widget provisioning is no longer part of either deployment. Existing Apple App IDs, profiles, and credentials are not deleted, and the host bundle IDs, entitlements and data stores are unchanged.

Do not collapse these identities or let Debug or Preview reach the production CloudKit container. CloudKit separation is by container identifier, not just the signing environment. HealthKit is shared on a device: Preview explicitly warns before opt-in and skips the onboarding step; do not enable it for routine UAT. New external services must preserve the same isolation. The [build isolation contract checks](../../../../.github/scripts/test-debug-isolation.sh) run in Cloud CI.

## Release verification is not deployment

Automatic deployment on a protected release branch requires a change to `OpenFoodJournal/` or `OpenFoodJournal.xcodeproj/`. Test-only PRs and PRs that change validation or release machinery run validation; screenshot and recording tooling does not. Preview pushes reuse the PR result for the same Git tree unless `preview-validation-reuse.py` or `testflight.yml` changed. Skills, workflow and documentation changes alone require manual dispatch to exercise a release. `testflight` creates a separate Preview UAT build. `app-store` verifies an eligible Preview manifest, then produces a Release candidate from the verified source or reuses the matching production RC; Preview itself cannot be submitted to the production listing. See [the release workflow guide](../../../../docs/cloud-release-workflow.md) and actual workflow files for details. Do not infer a shipped build number from the checkout's project file.

OFJ Preview Settings → Build Environment → Add sample journal seeds the empty Preview store on demand. Its sample definitions and UI compile only with PREVIEW. Seeded nutrition entries have reserved IDs and are excluded from HealthKit writes and repairs. The eligibility check uses local data, including imported entries and saved foods; it cannot detect a pending iCloud download.

Preview deploys can also sign and export the unsigned Preview archive that PR validation prebuilt for the identical tree instead of compiling again. The `PREVIEW_PREBUILT_ARCHIVE` variable selects `shadow` (default: compare with the clean archive, never upload it), `on` (ship it, falling back to the clean archive on any failure before upload) or `off`. The trusted release workflow can reuse successful PR validation of the identical Git tree. See the release workflow guide for proof requirements and fallback. The signed Preview IPA check and tester assignment run on every Preview upload.
