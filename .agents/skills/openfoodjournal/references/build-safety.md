# iOS builds and data isolation

On 2026-07-31, running a SwiftUI preview on the connected iPhone replaced the TestFlight app with a developer build. Ten days of journal entries became invisible, and recovery required a manual CloudKit export and import. Developer verification must not put the user's real journal at risk.

## Verify on Cloud CI

Do not run local `xcodebuild` for the shipping iOS app or use the physical iPhone for local development previews or app runs. Local verification previously interfered with signing artifacts in shared DerivedData. The availability of local simulator destinations can also change; never allow a development run to fall back to hardware. Authorized device UAT uses the separately installed OFJ Preview TestFlight app, not a local build.

[Cloud CI](../../../../.github/workflows/cloud-ci.yml) compiles all app and test targets on the hosted `xcode-27` runner, using job-local DerivedData, then executes the non-UI unit tests on a hosted simulator. Pull requests to `testflight` and `app-store` run it automatically. For an explicitly authorized manual verification run:

```sh
gh workflow run cloud-ci.yml --ref <branch>
```

Cloud CI keeps the generic iOS build-for-testing, Preview device build and simulator test in sequence. It restores Xcode’s content-addressed compiler cache across eligible runs, with a fallback for changed sources on the same architecture and toolchain configuration. Signed archives, test results and other DerivedData products stay outside the cache.

During the November 29–December 6, 2026 pilot, PRs into `testflight` also start two advisory Xcode Cloud workflows. **OFJ Pilot · Simulator tests** runs the shared unit-test scheme on the pinned simulator. **OFJ Pilot · Device validation** builds the dedicated aggregate project in `ci/XcodeCloud`; its required build phase executes the same contracts and both unsigned device builds as GitHub. The target fails if the script is missing or any check fails, independent of its App Store Connect workflow name. GitHub’s existing required check and Preview uploader remain authoritative during the trial.


Report compilation and test status based on observed results, not an unrun build. The isolated macOS Journal design playground is separate from the shipping iOS target; follow its own README for use.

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

The launch-only Home Screen widget extension has a separate identifier in
each lane (`<app bundle identifier>.widgets`) and no data-sharing, CloudKit
or HealthKit entitlement. Signed distribution requires a separate widget
profile bound to the host's existing distribution certificate. Only the
owner-approved protected Preview TestFlight workflow may resolve/create the
specific Preview extension App ID/profile; Release must have a separately
approved profile secret. The signed IPA contract validates the nested
extension identity, version and least privilege. Debug/Preview's in-app
Widget Gallery is independently reviewable without extension provisioning.
See [widget designs](../../../../docs/widget-designs.md).

Do not collapse these identities or let Debug or Preview reach the production CloudKit container. CloudKit separation is by container identifier, not just the signing environment. HealthKit is shared on a device: Preview explicitly warns before opt-in and skips the onboarding step; do not enable it for routine UAT. New external services must preserve the same isolation. The [build isolation contract checks](../../../../.github/scripts/test-debug-isolation.sh) run in Cloud CI.

## Release verification is not deployment

Pushes to protected release branches can trigger deployment workflows. `testflight` creates a separate Preview UAT build. `app-store` verifies an eligible Preview manifest, then produces a Release candidate from the verified source or reuses the matching production RC; Preview itself cannot be submitted to the production listing. See [the release workflow guide](../../../../docs/cloud-release-workflow.md) and actual workflow files for details. Do not infer a shipped build number from the checkout's project file.

OFJ Preview Settings → Build Environment → Add sample journal seeds the empty Preview store on demand. Its sample definitions and UI compile only with PREVIEW. Seeded nutrition entries have reserved IDs and are excluded from HealthKit writes and repairs. The eligibility check uses local data, including imported entries and saved foods; it cannot detect a pending iCloud download.

During the Preview CI pilot, the trusted release workflow can reuse successful PR validation of the identical Git tree. See the release workflow guide for proof requirements, expiry, and fallback. The signed Preview IPA check and tester assignment run on every Preview upload.
