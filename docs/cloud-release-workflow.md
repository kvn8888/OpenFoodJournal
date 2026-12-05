# Cloud CI, TestFlight, and App Store Workflow

Status: workflows, GitHub environments, verified credentials, both protected release branches, environment branch restrictions, the production reviewer gate, immutable releases, public-release synchronization, and both deployment enablement variables are configured. Future trusted branch updates now use the cloud release train.

Last updated: 2026-08-31

## Decision

OpenFoodJournal moves iOS compilation, non-UI test execution, signed archives, TestFlight delivery, and App Store staging from the developer Mac to ephemeral GitHub-hosted macOS runners.

The release flow uses two protected branches:

```text
feature branch
    ↓ pull request + cloud CI
testflight
    ↓ reuse verified PR validation or revalidate, sign, upload, distribute internally
immutable TestFlight build + release manifest
    ↓ promote the exact processed build
app-store
    ↓ metadata staging, strict validation, GitHub release draft, optional reviewed submission
App Review
    ↓ Apple publishes the approved version
public App Store listing
    ↓ scheduled public-version and manifest verification
immutable GitHub vX.Y release
```

TestFlight and the App Store do not receive separately rebuilt binaries. A binary uploaded to App Store Connect becomes a build resource that can be assigned to internal TestFlight testers and later attached to an App Store version. The production workflow therefore promotes the exact tested build instead of recompiling it.

## Old versus new

| Concern | Previous workflow | New workflow |
| --- | --- | --- |
| Build host | Kevin's local Mac and external SSD | Ephemeral GitHub `xcode-27` runner |
| Source branch | `app-store` was development, TestFlight, and App Store release state | `testflight` is integration/beta; `app-store` is production promotion |
| Pull requests | Local compile verification was performed when requested | App, Xcode project and test changes run cloud compile and non-UI tests |
| Xcode | Local `/Volumes/DevDisk/Xcode-beta.app` | Stable Xcode 27.2 on GitHub `xcode-27` |
| Xcode drift | Selected manually | Workflow requires Xcode 27.2 build `27B52` and fails on drift |
| DerivedData | Accumulated under local `.asc` or other local paths | Created under `RUNNER_TEMP` and destroyed after the job |
| Unit tests | Often compile-only because the local simulator store is unreliable | Executed on a hosted iPhone simulator through the unit-test-only scheme |
| Gemini image contract | Manual/ad hoc API probes could drift from the app payload | A protected billable canary executes the exact production request builder and blocks archive/upload on contract failure |
| UI tests | Not required | UI-test execution remains excluded |
| Build number | Bumped locally before an archive | Allocated from processed and in-flight App Store Connect builds under a serialized deployment |
| Signing | Local Keychain and provisioning profile | Temporary runner keychain and profile from protected environment secrets |
| Upload | Manual `asc` archive/export/upload | Trusted `testflight` push runs signed archive, export, upload, processing wait, and internal distribution |
| Release identity | Build number and local notes had to be tracked manually | TestFlight prerelease stores commit SHA, build ID, version, IPA hash, toolchain, and notes |
| App Store | A new local archive could be made for release | The exact TestFlight build is promoted; binary changes after the tested tag are rejected |
| Metadata | Maintained in docs and entered manually | Existing public metadata is copied; version-specific notes are drafted, validated, sealed into the TestFlight manifest, and shown before approval |
| GitHub release | Public releases could remain stale after an App Store update | Promotion prepares a private `vX.Y` draft; scheduled synchronization publishes it only after Apple exposes that version publicly |
| AI role | Ad hoc assistance | GitHub Models drafts bounded public notes from commit-derived evidence; deterministic fallback and validation own the artifact |
| Public submission | Manual | Still requires an explicit workflow input and protected-environment approval |

## Automatic release scope

A push to `testflight` or `app-store` starts a Linux path check. The automatic build and release jobs run only when the push changes `OpenFoodJournal/` or `OpenFoodJournal.xcodeproj/`. This comparison includes edits, renames and deletions across the entire push. To rehearse a release workflow or promote metadata alone, dispatch the appropriate release workflow manually.

PRs that change only tests also run validation, as do PRs that change the validation and release machinery (`ci/`, `ci_scripts/`, `.github/scripts/` other than screenshot and recording tooling, and the `cloud-ci`, `testflight` and `app-store` workflows). Documentation, agent skills, screenshot tooling and other repository-only edits can satisfy the GitHub required check without a macOS job or validation receipt. App Store Connect manages the two Xcode Cloud PR triggers separately.

## CloudKit schema gate (#60)

The version-controlled schema and reviewed model inventory live in
[`ci/cloudkit/`](../ci/cloudkit/README.md). In protected release jobs, an
Apple management token validates the target Production schema before any
build-number allocation or upload, or rechecks a reused production build before
promotion. Only additive Development imports can occur automatically. The
owner reviews and deploys schema additions in CloudKit Console. Missing tokens
and schema mismatches fail closed. The immutable manifest records the live
verification receipt. A separate signed-device compatibility probe checks real
SwiftData synchronization; the management-token gate does not inspect user data.

## Implemented workflows

### Prebuilt Preview archive

For same-repository PRs into `testflight` that need validation, Cloud CI's `prebuild-preview` job archives the Preview configuration without signing, in parallel with validation, and uploads it as `preview-prebuilt-<tree SHA>` (7-day retention). It is not part of the required check.

After merge, the Preview deploy looks for the artifact whose recorded tree equals the pushed commit's tree, from a run whose head branch is in this repository. The repository variable `PREVIEW_PREBUILT_ARCHIVE` selects what happens next:

- `shadow` (default): the clean signed archive ships as before. The prebuilt archive is stamped with the same build number, signed with the distribution identity, profile and Preview entitlements, exported with the same export options, and compared with the shipped IPA (entitlements, Info.plist and file list must match; executable differences are reported). It is never uploaded.
- `on`: the prebuilt archive is signed, exported and checked with `verify-signed-ipa.sh`, replacing the 6 to 8 minute clean archive. If anything fails before upload, the job builds the clean archive instead.
- `off`: no prebuild and no lookup.

Switch to `on` only after a shadow check has passed on a real deploy.

### Preview validation reuse

For pushes to `testflight`, a read-only Linux job looks up the merged same-repository PR and its GitHub Cloud CI run. The successful attempt must contain both verified Apple actions or the GitHub job that ran the pinned Xcode check, release and isolation checks, the simulator build, the Preview device build, and simulator tests. The final PR step identifies the synthetic merge commit that CI actually checked out. GitHub's commit API must return a Git tree identical to the one about to ship. A squash merge can change the commit ID while retaining that tree.

The release summary links the reused run. A change to the reuse rules themselves (`preview-validation-reuse.py` or `testflight.yml`), manual dispatch, direct push without matching PR evidence, fork, lookup error, or different tree takes the full-validation path. Set the repository variable `DISABLE_PREVIEW_VALIDATION_REUSE=true` to roll back early. Both paths still use the signed archive, entitlement check, Apple processing wait and internal group assignment. GitHub signs and distributes the Preview build in both cases.

### `.github/workflows/cloud-ci.yml`

Triggers on:

- Pull requests to `testflight`.
- Pull requests to `app-store`.
- Manual dispatch.
- Calls from either deployment workflow.

On same-repository Preview PRs, the required `Compile and unit tests` check accepts the device and simulator actions from the Xcode Cloud GitHub App. Each Apple workflow checks the source tree after cloning. GitHub compares that tree with its PR merge tree. If the trees differ, Apple evidence is unavailable after ten minutes, or `DISABLE_XCODE_CLOUD_VALIDATION=true`, GitHub runs the full suite. A reported Apple test or build failure blocks the check. Manual validation, production promotion, and Preview pushes without eligible PR evidence run the GitHub suite.

The GitHub suite performs these steps:

1. Uses the pinned `xcode-27` image.
2. Selects and confirms stable Xcode 27.2 build `27B52`.
3. Runs the release-note and promotion-manifest contract tests.
4. Selects an available hosted iPhone simulator and starts booting it, so the boot overlaps compilation.
5. Compiles the app, unit-test target, and UI-test target once with `build-for-testing` for that simulator.
6. On PRs and manual runs, compiles the Preview configuration for a generic iOS device. Calls from a release push skip it because the signed Preview or Release archive compiles device code next.
7. Waits for the simulator boot and executes only `OpenFoodJournalUnitTests`, which includes provider-contract tests. The test step reuses the simulator build.
8. Uploads an `.xcresult` for three days only when the test job fails.

It receives no App Store Connect, signing, or AI-provider credentials. Pull-request live provider tests continue to skip when their opt-in credentials are absent. The protected TestFlight workflow owns the required billable Gemini image canary so provider secrets are never exposed to pull-request jobs.

### `.github/workflows/release-credentials-check.yml`

Runs only by manual dispatch and performs no release mutation. It authenticates
to App Store Connect from both deployment environments, reads the configured app
and build list, and independently verifies the TestFlight distribution
certificate/password and provisioning profile. Splitting the certificate and
profile checks ensures one missing secret does not hide the state of the other
asset. It does not allocate a build number, archive, upload, distribute, change
metadata, stage a version, or submit for review.

### `.github/workflows/testflight.yml`

Triggers on pushes to `testflight` or manual dispatch. The deployment job runs only when the repository variable `ENABLE_TESTFLIGHT_AUTOMATION` equals `true`.

After cloud CI succeeds, the deployment:

1. Enters the protected `testflight-internal` environment.
2. Installs the pinned `asc` 3.1.1 binary after SHA-256 verification.
3. Validates the App Store Connect API credentials.
4. Reads the source-controlled marketing version and rejects malformed versions; a release PR must intentionally change `MARKETING_VERSION` when moving from 1.4 to 1.5.
5. Asks App Store Connect for the next remote-safe build number. Build numbers are automatic.
6. Generates deterministic “What to Test” evidence from commits since the previous TestFlight tag.
7. Uses GitHub Models to draft public “What’s New” text from that bounded evidence, with deterministic notes as a fallback.
8. Validates the locale, non-empty content, control characters, and Apple’s 4,000-character limit.
9. Imports the distribution certificate into a temporary keychain and installs the provisioning profile.
10. Archives once, exports the signed IPA, uploads it, waits for processing, and assigns it to the internal `Testing` group.
11. Creates `testflight/<version>-<build>` as a GitHub prerelease pointing to the exact source commit.
12. Attaches the immutable schema-2 manifest, “What to Test,” “What’s New,” and generation metadata.
13. Retains small release evidence for 14 days, but does not retain DerivedData, the archive, or the IPA.

The prerelease manifest is the bridge between TestFlight and App Store promotion:

```json
{
  "schemaVersion": 2,
  "appStoreAppID": "6761086648",
  "buildID": "App Store Connect build UUID",
  "buildNumber": "11",
  "commitSHA": "full Git commit SHA",
  "createdAt": "ISO-8601 timestamp",
  "ipaSHA256": "SHA-256 of the uploaded IPA",
  "primaryLocale": "en-US",
  "whatToTest": "Internal verification notes",
  "whatsNew": "Public, version-specific release notes",
  "whatsNewSHA256": "SHA-256 of the attached notes file",
  "releaseNotes": {
    "source": "bifrost",
    "model": "openai/gpt-5.6-sol",
    "requiresHumanApproval": true
  },
  "version": "1.4",
  "xcodeBuild": "27B52"
}
```

### `.github/workflows/testflight-external.yml`

Runs only by manual dispatch from the default `app-store` branch. The owner must
provide an exact immutable production `release-rc/<version>-<build>` tag and
explicitly confirm external promotion. Historical production
`testflight/<version>-<build>` tags remain supported. Internal-only Preview tags
cannot be promoted directly. A production RC must have the same app source as
its verified Preview UAT tag and preserve the production bundle and CloudKit
identity. Verify the additive CloudKit Production schema before approving
distribution (see #60).

It:

1. Downloads the selected production RC (schema 3) or historical production (schema 2) manifest without Apple credentials.
2. Verifies the tag, manifest commit, app ID, version, build number, human-approval marker, and configured external group.
3. Publishes a reviewable plan and pauses at the protected `app-store-production` environment.
4. Re-verifies the approved manifest after secrets become available.
5. Confirms the existing App Store Connect build remains `VALID`, unexpired, and exactly matches the manifest.
6. Confirms the destination is the configured public-link external group and is different from the internal group.
7. Publishes and verifies localized What to Test notes for the existing build (a reviewed release-wide file keyed by source Preview tag in `metadata/external-testflight/`, falling back to the immutable manifest). Assigns it without rebuilding or re-uploading.
8. Submits Beta App Review when the build is ready, or exits idempotently when it is already awaiting review or externally testing.
9. Verifies group assignment and reports the resulting external state and existing public link.

This workflow intentionally reuses the `app-store-production` reviewer gate and
credentials. Internal TestFlight remains automatic; expanding a build to anyone
with the public link requires a separate owner-approved action.

### `.github/workflows/app-store.yml`

Triggers on pushes to `app-store` or manual dispatch. The promotion job runs only when `ENABLE_APP_STORE_AUTOMATION` equals `true`.

After cloud CI succeeds, it:

1. Runs an unprivileged preparation job with no Apple credentials.
2. Finds the newest `testflight/*` prerelease tag reachable from `app-store`.
3. Downloads and verifies the schema-2 manifest and the hash-bound “What’s New” asset.
4. Rejects promotion if app source or Xcode project files changed after that tested tag.
5. Publishes a promotion-plan artifact and job summary showing the exact version, build, note source, requested action, and public text.
6. Pauses at the protected `app-store-production` environment. Secrets are unavailable until approval.
7. Re-downloads the plan into the approved job and re-verifies provenance and notes.
8. Verifies that the App Store Connect build is still `VALID`.
9. Copies version metadata from the current public App Store version, excluding “What’s New.”
10. Attaches the exact TestFlight build to the target version and applies the approved manifest text.
11. Runs strict App Store submission validation.
12. Prepares a private `vX.Y` GitHub release draft targeting the manifest commit, with the immutable TestFlight manifest and hash-bound “What’s New” text attached.
13. Submits to App Review only when a manual dispatch explicitly sets `submit_for_review=true` and the protected job is approved.

For a public release spanning multiple Preview builds, an exact-source override at
`metadata/app-store/preview-<version>-<build>.<locale>.txt` supplies the App Store
What's New field without rewriting the immutable Preview/production RC notes
or changing the product-page copy. The approval plan retains the selected copy.
Update the existing version localization directly and read back What's New;
never enable bulk metadata deletes just to update a release note.

A normal push is the required staging run: it requests approval to stage and validate with `submit_for_review=false`. Public submission requires a separate intentional manual dispatch and protected-environment approval. The submission lane assumes the version is already prepared, skips `asc release stage`, reapplies reviewed metadata idempotently, validates strictly, and uses `asc review submit`. Neither path recompiles the app.

### `.github/workflows/app-store-release-sync.yml`

Runs every six hours and by manual dispatch from the default `app-store` branch.
It does not receive Apple credentials. Instead, it:

1. Reads the currently public version from Apple’s HTTPS iTunes Lookup API.
2. Finds the matching private GitHub `vX.Y` release draft.
3. Downloads the draft’s `release-manifest.json` and `whats-new.txt` assets.
4. Requires a schema-2 manifest whose app ID, version, build, TestFlight tag,
   commit, target, note content, and note hash all match.
5. Publishes the draft and marks it Latest only after every check passes.
6. Does nothing when the matching public release is already published.

This separation is intentional. App Review submission is not proof of public
availability and can precede release by hours or days. The scheduled workflow
therefore fails closed instead of publishing a GitHub release early. The draft
and its assets become immutable when published.

## Versioned release configuration

Non-secret identifiers and toolchain pins live in [`ci/release-config.json`](../ci/release-config.json):

- App Store Connect app ID.
- Public App Store storefront country.
- Bundle ID.
- Apple team ID.
- Internal TestFlight group ID.
- Primary locale.
- GitHub runner label.
- Required Xcode version and build.
- Pinned `asc` version and checksums.
- Default GitHub Models release-note model.
- TestFlight tag prefix.
- Public GitHub release tag prefix.

These values are reviewable configuration, not credentials.

## Credentials and environments

Create these GitHub environments:

### `testflight-internal`

Secrets:

- `ASC_KEY_ID`
- `ASC_ISSUER_ID`
- `ASC_PRIVATE_KEY_B64`
- `APPLE_DISTRIBUTION_CERTIFICATE_B64`
- `APPLE_DISTRIBUTION_CERTIFICATE_PASSWORD`
- `APPLE_PROVISIONING_PROFILE_B64`

The App Store Connect key must be able to inspect apps/builds, allocate build numbers, upload builds, and manage internal TestFlight distribution. The provisioning profile must match `k3vnc.OpenFoodJournal`, team `83B48K23H4`, and the capabilities used by the Release archive.

The repository currently expects the certificate identity `iPhone Distribution`,
matching the installed project credential. If the certificate is rotated to a
modern `Apple Distribution` identity, update `signingCertificateName` in
`ci/release-config.json`; archive and export both consume that one value.

### `app-store-production`

Secrets:

- `ASC_KEY_ID`
- `ASC_ISSUER_ID`
- `ASC_PRIVATE_KEY_B64`

Use an App Store Connect key with the minimum role that can create/stage a version, update metadata, attach a build, validate readiness, and submit to App Review.

Configure a required reviewer for `app-store-production`. Restrict it to the `app-store` branch. A required reviewer for internal TestFlight is optional but reasonable while the hosted Xcode image remains in preview.

The current scripts consume GitHub environment secrets as environment variables. An external secrets manager can replace their source later. Prefer OIDC-based, short-lived retrieval where the selected manager supports it. Do not expose deployment secrets to pull-request jobs.

## Branch protections

### `testflight`

- Create it from the intended current app source, not automatically from the stale remote base.
- Require `Cloud CI / Compile and unit tests`.
- Require pull requests for source changes.
- Prevent force pushes and deletion.
- Permit the TestFlight workflow to create `testflight/*` tags and prereleases.
- Enable repository release immutability. The workflow creates a draft, attaches
  the manifest and test notes, then publishes it so GitHub locks the release
  assets and tag.

### `app-store`

- Require `Cloud CI / Compile and unit tests`.
- Accept promotion pull requests from `testflight`.
- Preserve the `testflight` commit with a normal merge commit so the immutable TestFlight tag remains an ancestor of `app-store`; do not squash or rebase promotion PRs.
- Prevent force pushes and deletion.
- Do not permit app-affecting commits after the selected TestFlight tag. The workflow enforces this again before promotion.
- Permit the approved promotion workflow to prepare `vX.Y` drafts and the
  public-release synchronization workflow to publish them after Apple’s public
  storefront reports the same version.

The legacy `main` branch remains historical and is not part of the release train.

## AI release assistant boundary

The TestFlight workflow drafts release notes through the self-hosted Bifrost router at `vars.BIFROST_BASE_URL`, authenticated with the `BIFROST_VIRTUAL_KEY` and `BIFROST_AUTHORIZATION` secrets. It sends only bounded commit-derived change evidence—never source code, app data, Apple credentials, signing assets, or AI-provider keys. `RELEASE_NOTES_MODEL` may override the versioned default in `ci/release-config.json`. A reviewed file at `metadata/releases/<version>/<locale>/whats-new.txt` takes precedence when exact copy is required.

Sources are attempted in order, and `releaseNotes.source` in the manifest records which one produced the text:

| Order | `source` | Condition |
| --- | --- | --- |
| 1 | `repository-override` | A committed `whats-new.txt` exists for the version and locale. |
| 2 | `bifrost` | `BIFROST_BASE_URL` and `BIFROST_VIRTUAL_KEY` are set and the reply passes validation. |
| 3 | `github-models` | Legacy path; GitHub Models is being retired and now answers with a brownout error, so expect this tier to fail. |
| 4 | `deterministic-git-history` | No generator succeeded; notes are cleaned commit subjects. |

Model names are deliberately **unprefixed** (`gpt-5.6-sol`, not `openai/gpt-5.6-sol`). An unprefixed name lets the virtual key select among every provider whose keys serve that model, which is the layer where the router's weighting and key rotation apply. Prefixing pins the request to one upstream and bypasses that selection entirely, so the contract test rejects any `provider/model` name in the config.

Provider selection cannot substitute a *different* model, so it does not help if a model is withdrawn or unavailable everywhere. The per-request chain in `releaseNotesFallbackModels` covers that case, overridable with the comma-separated `RELEASE_NOTES_FALLBACK_MODELS`, tried in order when the primary errors. `releaseNotes.model` in the manifest records the model that actually answered, which is not necessarily the one requested.

Two router-side settings limit how much of this actually protects a release, and neither lives in this repo:

- Every provider has `max_retries: 0`, so there is no retry budget for transient 429s, 5xx responses, or timeouts before the router gives up on a provider.
- Every provider and key weight is `null`, so traffic is not distributed—observed requests all land on the same provider.

Because the router is a single self-hosted machine, none of its failure modes fail the release—an unreachable host, a rejected key, or a reply that fails validation each fall through to the next tier. A run that lands on `deterministic-git-history` still ships, but the notes will read like a changelog; treat that source in the approval summary as a signal to write the copy by hand.

The prompt is versioned at `ci/prompts/whats-new-system.txt` and `ci/prompts/whats-new-user.txt` rather than embedded in the script, so wording changes are reviewable. `{{VERSION}}` and `{{EVIDENCE}}` are substituted at run time, and `{{EVIDENCE}}` must remain alone on its own line. The prompt deliberately instructs the model to discard internal changes (toolchain, CI, tests, refactors, debug-only builds, credential handling) rather than paraphrase them, to avoid naming gestures or screens the evidence does not name, and to translate developer vocabulary into user-visible terms.

`max_tokens` is set well above the visible output length on purpose: reasoning models bill hidden reasoning tokens against the same cap, and too small a budget returns an empty message that silently demotes the run to deterministic notes.

AI can safely prepare a release proposal containing:

- A user-visible change summary tied to merged PRs and commits.
- Draft internal “What to Test” notes.
- Draft App Store “What’s New” text.
- Suggested reviewer notes.
- A checklist of screenshots, privacy metadata, entitlements, or disclosures that may have changed.
- Links to the source PRs and tests supporting each claim.

AI output is written to the TestFlight prerelease, promotion artifact, and workflow summary. It follows a versioned JSON schema and remains explicitly unapproved until the protected production job is approved. If inference or validation fails, deterministic commit-derived notes remain the fallback.

AI must not own:

- Build-number allocation.
- Source-to-build identity.
- Signing or credential access.
- Archive/export/upload commands.
- Build selection.
- App Store Connect state transitions.
- Export-compliance, privacy, content-rights, health-claim, or age-rating certification.
- Final public submission without an explicit owner action and protected-environment approval.

## Owner setup checklist

1. Use the reconciled `app-store` head as the reviewed source for `testflight`.
2. Keep the centralized HealthKit, Assistant, container, and cloud-release work together; it is reconciled and pushed.
3. Keep the remote `testflight` branch aligned with reviewed release candidates.
4. Keep the existing `testflight-internal` and `app-store-production` GitHub environments.
5. Keep the verified environment secrets in place and rerun **Release Credential Check** after any Apple key, certificate, password, or profile rotation.
6. Keep `testflight-internal` restricted to `testflight`; keep `app-store-production` restricted to `app-store` with Kevin as a required reviewer.
7. Enable immutable releases in the repository's GitHub settings.
8. Add the branch protection rules and required `Cloud CI` check.
9. Run `Cloud CI` manually once while both deployment variables remain disabled.
10. Keep `ENABLE_TESTFLIGHT_AUTOMATION=true` after the first validated workflow rollout.
11. Push a reviewed commit to `testflight` and verify the first cloud-signed build.
12. Confirm the prerelease manifest points to the correct commit and build.
13. Keep `ENABLE_APP_STORE_AUTOMATION=true` after the first schema-2 TestFlight manifest exists.
14. Promote `testflight` to `app-store`; leave `submit_for_review` false for the first staging run.
15. Review strict validation, metadata, legal declarations, and reviewer notes before manually dispatching submission.
16. After Apple releases the version, verify **Sync Public App Store Release**
    published the matching immutable `vX.Y` release. Manual dispatch is
    available if the six-hour schedule has not run yet.

## Current blockers

- `testflight-internal` App Store Connect authentication, app/build reads, distribution-certificate decode/password/identity, and provisioning-profile decode/bundle/team/expiration checks all passed on 2026-07-26.
- `app-store-production` App Store Connect credentials passed app and build-list reads on 2026-07-26. These checks prove authentication/read access and signing-asset integrity, not upload or App Store mutation permissions.
- `testflight-internal` accepts deployments only from `testflight`; `app-store-production` accepts only `app-store` and requires approval from `kvn8888`.
- Both release branches require pull requests, resolved review conversations, and the GitHub Actions-owned `Compile and unit tests` check; force pushes and deletion are disabled. `testflight` is linear, while `app-store` deliberately permits auditable merge commits so a tested TestFlight commit remains in production ancestry.
- Repository release immutability is enabled for future releases.
- The first production promotion requires a new schema-2 TestFlight build; legacy schema-1 manifests fail closed.
- Release archives use stable Xcode 27.2 rather than an Xcode beta. Beta toolchains can become invalid for App Store Connect uploads as soon as Apple advances the supported beta.

## Storage behavior

Cloud runners are ephemeral:

- DerivedData, simulator state, archive, temporary keychain, certificate, provisioning profile, and IPA disappear with the job.
- Failed `.xcresult` bundles remain for three days.
- TestFlight manifests and upload results remain for 14 days.
- App Store Connect retains the processed build.
- GitHub prereleases retain the small manifest and notes, not the IPA.
- Private App Store release drafts retain the public notes and schema-2
  manifest. Publishing locks the draft’s tag and assets through repository
  release immutability.

This removes ongoing Xcode/DerivedData/archive growth from the local SSD while preserving enough evidence to reproduce and audit a release.

## References

- [Apple: Upload builds](https://developer.apple.com/help/app-store-connect/manage-builds/upload-builds/)
- [Apple: App Store Connect build resources](https://developer.apple.com/documentation/appstoreconnectapi/builds)
- [GitHub: Workflow syntax](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-syntax)
- [GitHub: Prevent changes to releases](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/establish-provenance-and-integrity/prevent-release-changes)
- [App Store Connect CLI](https://github.com/rorkai/App-Store-Connect-CLI)

## Host-only signing

Home Screen widgets were retired. Preview and production archives sign only the host app with the existing lane-specific profile and distribution certificate. The signed IPA verifier rejects an unexpected embedded extension. Existing Apple Developer widget App IDs/profiles and GitHub secrets are left intact; the workflows no longer use them.

### Detailed Preview TestFlight descriptions

For user-visible Preview changes, prefer updating `metadata/preview/what-to-test.txt`
with human-authored UAT instructions: a concrete feature/change heading, the exact
screen or Settings path on the `Where:` line, a reproducible `Test:` action, and the
observable `Expected:` behavior/benefit (including limitations or review gates).
The protected Preview workflow checks whether the file changed since the last
successful Preview tag (same-tree retry is allowed), prefixes the version/build,
and validates the 4,000-character TestFlight limit. Stale, absent, malformed, or
oversized curated notes warn in the job summary and fall back to generated
per-commit notes without blocking the build. Valid curated notes populate the actual What to
Test field and immutable Preview prerelease; it is not generic git history or the
public What's New marketing copy. The latter remains separately generated from
source evidence.
