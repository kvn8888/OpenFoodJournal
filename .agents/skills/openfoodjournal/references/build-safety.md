# iOS builds and data isolation

On 2026-07-31, running a SwiftUI preview on the connected iPhone replaced the TestFlight app with a developer build. Ten days of journal entries became invisible, and recovery required a manual CloudKit export and import. Developer verification must not put the user's real journal at risk.

## Verify on Cloud CI

Do not run local `xcodebuild` for the shipping iOS app or use the physical iPhone for development previews or app runs. Local verification previously interfered with signing artifacts in shared DerivedData. The availability of local simulator destinations can also change; never allow a development run to fall back to hardware.

[Cloud CI](../../../../.github/workflows/cloud-ci.yml) compiles all app and test targets on the hosted `xcode-27` runner, using isolated DerivedData, then executes the non-UI unit tests on a hosted simulator. Pull requests to `testflight` and `app-store` run it automatically. For an explicitly authorized manual verification run:

```sh
gh workflow run cloud-ci.yml --ref <branch>
```

Report compilation and test status based on observed results, not an unrun build. The isolated macOS Journal design playground is separate from the shipping iOS target; follow its own README for use.

## Preserve Debug and Release isolation

| Contract | Release / TestFlight | Debug |
|---|---|---|
| Bundle identifier | `k3vnc.OpenFoodJournal` | `k3vnc.OpenFoodJournal.dev` |
| Display name | OpenFoodJournal | OFJ Dev |
| Entitlements | `OpenFoodJournal.entitlements` | `OpenFoodJournal-Debug.entitlements` |
| CloudKit container | `iCloud.k3vnc.OpenFoodJournal` | `iCloud.k3vnc.OpenFoodJournal.dev` |
| HealthKit | User opt-in | Unavailable |
| Turso mirror | User opt-in | Disabled |
| Build number | Allocated by CI for releases | `0` |

Do not collapse these identities or let Debug write to production data. CloudKit separation is by container identifier, not just the signing environment. New external services must preserve the same isolation. The [Debug isolation contract checks](../../../../.github/scripts/test-debug-isolation.sh) run in Cloud CI.

## Release verification is not deployment

Pushes to protected release branches can trigger deployment workflows. `testflight` creates and uploads a build; `app-store` promotes an already tested build rather than creating a new one. See [the release workflow guide](../../../../docs/cloud-release-workflow.md) for details. Do not infer a shipped build number from the checkout's project file.
