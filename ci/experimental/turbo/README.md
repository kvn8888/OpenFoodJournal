# exp-turbo: experimental fast CI

Experimental workflows that test how far OpenFoodJournal's CI can go beyond the
optimized core workflows. They are advisory only: never required checks, never
deploy, and never change `cloud-ci.yml`, `testflight.yml` or `app-store.yml`.

## Opt in

Add the `exp-turbo` label to a PR into `testflight`. Workflow dispatch also
works once the files reach the default branch.

| Workflow | What it measures | Runner |
|---|---|---|
| `exp-turbo-pr.yml` | Logic tests compiled as a SwiftPM package, with no simulator, app bundle or test host. Linux lane (Foundation-only code) and macOS host lane (adds SwiftData, CloudKit, HealthKit code). | `ubuntu-latest`, `xcode-27` |
| `exp-turbo-deploy-dryrun.yml` | Deploy by re-signing an unsigned Preview app prebuilt during PR validation, instead of a clean signed archive. Ad hoc signature, placeholder build number, no secrets, no upload. The production IPA isolation verifier runs on the result. | `xcode-27` |
| `exp-turbo-warm-runner.yml` | Incremental compile plus tests on a runner whose DerivedData and booted simulator persist. Inert until `EXP_TURBO_WARM_RUNNER` is set. | your choice |

`EXP_TURBO_MAC_RUNNER` overrides the macOS runner label for the first two.

## Baseline (measured December 2, 2026)

- Xcode Cloud PR validation: about 5 to 6 min.
- Preview deploy reusing PR validation: 11 to 14 min. The signed archive
  (`--clean`, no compiler cache) took 384 to 511 s; upload plus Apple
  processing took 97 to 156 s.
- Deploy that re-runs GitHub validation: about 30 min (about 18 expected after #251).

## Expectations and the 10x question

| Path | Baseline | Expected | Factor |
|---|---|---|---|
| First signal, Linux logic lane | 5 to 6 min | 40 to 90 s | 4 to 9x |
| First signal, macOS logic lane | 5 to 6 min | 1.5 to 3 min | 2 to 4x |
| Full gate on a warm persistent runner | 5 to 6 min | 1 to 2 min | 3 to 5x |
| Preview deploy with prebuilt app | 11 to 14 min | 4 to 5 min | about 3x |

10x is only plausible for the first signal on logic-only changes. A full
compile of the 66k-line app, and Apple's own TestFlight processing (1.5 to
2.5 min), set floors that hosted runners cannot beat by 10x.

## First measured results (PR #252, December 2, 2026)

| Lane | Measured | Notes |
|---|---|---|
| Linux logic lane | 65 s job (26 s first compile, then about 1 s rounds) | Only 9 app files and 6 tests survive discovery. |
| macOS host logic lane | 2 to 4.5 min in discovery mode | 35 app files and 28 of the 473 tests survive. A pinned run is one compile, so expect about 1 min. |
| Unsigned Preview archive (prebuild) | 342 s with Cloud CI's compiler cache restored read-only | Runs beside PR validation, so it adds no wall time to the PR if Xcode Cloud is the gate. |
| Deploy rehearsal (re-sign prebuilt app) | **17 s** from job start to a verified IPA | Download 3 s, stamp and sign 1 s, production `verify-signed-ipa.sh` 1 s. The current signed archive alone takes 384 to 511 s. |

**Deploy.** Re-signing works and passes the production isolation verifier. A
real deploy built this way would be roughly runner start + 20 s + upload and
Apple processing (97 to 156 s measured), about 2.5 to 3.5 min instead of 11 to
14. That is about 4x, the largest win found, and it needs no refactor.

**Logic lanes.** They are fast, but coverage is tiny because shared value
types live in files that import UIKit. Discovery drops files with errors such as
`cannot find type 'AssistantProvider'`, `'ChatMessage'`, `'ChatModelProxy'`,
`'SavedFood'`, `'AssistantPhotoReference'`, `'SiriFoodLogRequest'` and
`'GeminiScanLog'`. Most of those are defined in `ChatService.swift`,
`ScanService.swift` or model files that cascade from them. Moving those types
into UIKit-free files (later, a local Swift package) is what would let most of
the 473 tests run in about a minute without a simulator. Until then this lane
is a measurement, not a useful gate.

## Logic package

`make-logic-package.py discover` starts from every Models/Services file and
unit-test file whose imports suit the platform, builds, and drops files the
compiler or test run attributes failures to until the package passes. The
surviving list is the manifest. Commit it to `manifests/<platform>.json` and
later runs use `pinned` mode, where any compile error or test failure fails.

## Making the deploy real

The rehearsal stops before anything that needs credentials. A real version
would run in `testflight.yml`'s protected environment: install the
distribution certificate and profile, call `resign-preview.sh` with the real
identity and profile and the allocated build number, run
`verify-signed-ipa.sh`, then the existing upload. That changes the signing and
upload path, so it needs a separate, explicit decision.

## Screenshots (`exp-turbo-screenshots.yml`)

Opt in with the `exp-turbo:screenshots` label on a PR into `testflight`. It
produces the same synthetic-data gallery as Generate Screenshots, which stays
unchanged.

A recent one-screen run of Generate Screenshots spent about 2.5 min building,
5.7 min booting a fresh simulator (including 2+ min before the status bar could
be set), 3.5 min on the light pass and 1.5 min on the dark pass. Navigation is
a small part, so capturing fewer screens barely helps. The experiment:

1. Boots one simulator per appearance at the start of the job, overlapping
   the product restore or build.
2. Restores `~/Library/Developer/CoreSimulator/Caches/dyld` keyed by host
   macOS build and simulator runtime build, on the theory that first boot is
   slow because the runtime's shared cache is regenerated on every fresh
   runner.
3. Runs light and dark at the same time (`screenshots.py`, which reuses the
   core script's export and validation).

Expected for a one-screen change: about 4 to 5 min if the boot cache works,
about 7 if it doesn't, versus 11 to 13.

Hot reload (InjectionNext or InjectionIII) needs a simulator and a Mac that
stays up. It fits a warm or dedicated runner, not hosted jobs that start cold.
Rendering SwiftUI without a simulator isn't viable: the views are iOS-only, and
`ImageRenderer` draws placeholders for lists, navigation and glass.
