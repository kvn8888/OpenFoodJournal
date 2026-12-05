# Optional screenshot gallery

`Generate Screenshots` builds the real app for a hosted simulator, visits selected
screens, and exports PNGs, an offline HTML gallery, and a source/size/hash manifest.
It has no deployment secrets and never archives, uploads to TestFlight, or changes
release state. It is not a required release check.

## Run it

For a pull request targeting `testflight` or `app-store`, add the `ci:screenshots`
label. The workflow captures both What’s New version tabs for a change confined to the sheet or its artwork. Other labeled PRs capture the full gallery in light and dark mode. New commits
to a labeled PR refresh the gallery; unlabeled PRs skip the screenshot job.

```bash
gh pr edit PR_NUMBER --repo kvn8888/OpenFoodJournal --add-label ci:screenshots
```

CLI dispatch on the feature branch was verified after the first labeled PR run
registered the workflow. The command below can be used without merging a release.
Once `screenshots.yml` is present on the repository's default branch, the web UI
also exposes **Actions → Generate Screenshots → Run workflow**. Select the source
branch there; use the CLI or PR label if the web button is not yet available.
Inputs are:

| Input | Values | Default |
| --- | --- | --- |
| Screens | `all` or a comma-separated subset of `journal,scan,food-bank,log-food,history,assistant,settings,settings-bottom,settings-search,settings-goals,settings-appearance,settings-ai,settings-data-sync,settings-gradient,settings-pantry,settings-onboarding-gradient,whats-new,whats-new-previous` | `all` |
| Opt-in Settings | `settings-about` (verify About without the retired Widget Gallery) | Off |
| Opt-in Journal interactions | `container-list,container-list-accent,container-start,container-picker,assistant-serving-error,scan-add-angle,journal-edit-swipe,journal-delete-swipe,journal-entry-menu,journal-nutrition,journal-nutrition-return` (iPhone; not part of `all`) | Off |
| Opt-in Log Food interactions | `log-food-expanded,log-food-scrolled,log-food-edit,log-food-toast,log-food-expanded-editor` (opt-in; the expanded editor also supports the iPad and Duo gallery routes) | Off |
| Appearance | `both`, `light`, `dark` | `both` |
| Record | native simulator recording during each selected appearance | `false` |
| Log Food confirmations | `log-food-discard-menu,log-food-delete-menu` on iPhone, Duo, or iPad. The synthetic journey dismisses each confirmation before choosing its destructive action. | Off |
| Device | `iPhone 17 Pro`, `iPhone 17 Pro Max`, `iPhone 18 Pro`, `iPhone Duo`, `iPad Pro 13-inch (M5)` (Settings, What’s New, Log Food, Assistant and scan-add-angle routes) | `iPhone 17 Pro` |

```bash
gh workflow run screenshots.yml --repo kvn8888/OpenFoodJournal --ref YOUR_BRANCH \
  -f screens=journal,food-bank,log-food -f appearance=dark -f 'device=iPhone 17 Pro' -f record=true
```

The source branch must contain the screenshot scheme, fixture support, and scripts.
PR runs capture GitHub's PR merge checkout, and the artifact records its exact SHA.

Light and dark run as two parallel jobs on separate runners (one simulator each). A final Ubuntu job merges them into the single `screenshots-<run id>` artifact with one `index.html` and `manifest.json`, as before. Per-appearance parts are uploaded as `screenshots-part-<appearance>-<run id>`, and diagnostics as `screenshot-diagnostics-<appearance>-<run id>`.

## View the result

Download `screenshots-RUN_ID` from the workflow's Artifacts section, unzip it, and
open `index.html`. Each image has a stable name such as `journal-light.png`.
`manifest.json` records the source SHA, selected device/runtime, fixture date,
appearance, pixel dimensions, PNG hashes, and screenshot-test outcomes. Optional
`record=true` invokes CoreSimulator screen recording around the real XCUITest
interaction; the gallery exposes each native MP4 and its source hash. The same
synthetic store and no-provider constraints apply. Recording keeps normal motion
enabled; a still image is not treated as proof of a transition.

A successful run must have every requested image and exactly one passing,
non-skipped screenshot test per appearance. Missing or duplicated images,
unexpected appearances, and failed/skipped tests fail the job. Partial galleries
are marked incomplete. Gallery artifacts are retained for 14 days; failed logs
and `.xcresult` diagnostics for three days. The job caches only unsigned simulator build-for-testing products, including the UI-test runner and its .xctestrun file. Reuse requires an exact Git tree, architecture, Xcode, SDK build, and simulator runtime build in a cache scope GitHub permits. Device, screen, and appearance can change. Every capture starts fresh synthetic data and exports new PNGs; simulator state is never cached. The manifest records the product key and whether the job compiled or reused the bundle.

## Reproducible, isolated state

- Screenshots require both `OFJ_UI_TEST_MODE=1` and `OFJ_SCREENSHOT_MODE=1` in a
  **Debug** build. The sample-data implementation is excluded from Release.
- The app uses an in-memory SwiftData store with no CloudKit. The seeder rejects
  non-memory configurations and does not duplicate an already-seeded store.
- Fixed presentation date: August 12, 2026, at 12:00 UTC. This affects the visible
  calendars/date controls, not production persistence/service clocks.
- Four weeks of sample meals, six foods, sample food icons, fixed nutrition goals,
  and a seeded Assistant conversation; no real food photos or personal records.
- English (US), Large text, Blue accent, 9:41 status-bar time, full battery, and
  explicitly selected light/dark system appearance.
- Onboarding and What's New are dismissed by the existing UI-test setup. Automatic
  food-image generation and HealthKit export are off. Assistant requests use the
  existing local UI-test proxy; screenshot navigation never sends a live model request; the explicit assistant-serving-error route calls only the in-process Debug fake provider to show a real validation failure.
- `scan` opens through Journal's real add menu. The camera area is plain white
  behind the unchanged production `ScanCameraControls`. All three scan modes and
  the 0.5×/1×/2× zoom controls are
  visible. Zoom/torch changes are simulated locally; shutter and photo-library
  actions are inert. No camera controller is created, no permissions are
  requested, and no photo, barcode lookup, or AI request is made. The initial
  capture uses Scan Food, 1×, torch off, and no retry button (no previous scan).

To capture just the scan controls in both appearances:

```bash
gh workflow run screenshots.yml --repo kvn8888/OpenFoodJournal --ref YOUR_BRANCH \
  -f screens=scan -f appearance=both
```

The five opt-in Journal routes use Berry Purple and real native animations, with
an independent in-memory fixture store per route. They reveal Edit and Delete
with partial swipes, long-press the actual row, and push Nutrition for a previous
day. Both Nutrition routes verify leading-edge swipe back and the visible Back
item, retaining the selected Journal day. Any deletion in these tests is a
synthetic fixture only.

```bash
gh workflow run screenshots.yml --repo kvn8888/OpenFoodJournal --ref YOUR_BRANCH \
  -f screens=journal-edit-swipe,journal-delete-swipe,journal-entry-menu,journal-nutrition,journal-nutrition-return -f appearance=both
```

For the real Lightbox specific to the Add Angle regression (#197), use:

```bash
gh workflow run screenshots.yml --repo kvn8888/OpenFoodJournal --ref YOUR_BRANCH \
  -f screens=scan-add-angle -f appearance=both -f 'device=iPhone 17 Pro'
```

This route relaunches the Debug fixture with `OFJ_SCAN_REVIEW_DEMO=interactive`
and real motion. The app opens the actual Journal scan sheet on a generated meal;
the UI test captures the first photo, opens Add angle, waits for the reveal to
settle and saves the native Angle 2 view. It then verifies that cancelling leaves
one photo, reopening and capturing appends a second, and Angle 3 can open.
The test then fills the review to ten using generated library images, captures
Angle 10, checks that Add angle and Library disappear, removes/refills a photo,
and stages all ten in the Assistant with the final tile reachable by scrolling.
The named PNG still shows Angle 2 of 10; request native recording for evidence
of the complete ten-photo journey. No
camera hardware, Photos access, provider calls, or personal records are involved.
Inspect the screenshot for full-bleed camera content beneath the shutter and
around the home-indicator area; real camera verification still belongs to
authorized isolated OFJ Preview TestFlight UAT. The iPad device is supported for
this individual route as well.

The existing generic UI tests keep their original fixture mode. Screenshot tests
skip unless the runner receives `OFJ_CAPTURE_SCREENSHOTS=1`. The script uses
`TEST_RUNNER_` forwarding for runner settings, and `XCUIApplication.launchEnvironment`
passes the app's fixture flags explicitly.

### Log Food Design E pass 2

The ordinary `log-food` screenshot remains the collapsed sheet. Select the four
opt-in routes for the native expanded header at rest, its collapsed toolbar title
after scrolling, the inline editor, and the Assistant hint toast above the
sheet. A separate Debug/in-memory fixture adds a sample brand and three more
micronutrients, and resets the hint dismissal preference. The UI journey uses
the genuine controls with motion enabled. It verifies returning to the top
after scrolling, editing and saving the food at a two-serving quantity,
reopening directly via the Saved Foods context menu, discarding a changed name,
and not showing a dismissed hint again. It never selects Ask Assistant,
generates food art, or sends a model request.

```bash
gh workflow run screenshots.yml --repo kvn8888/OpenFoodJournal --ref YOUR_BRANCH \
  -f screens=log-food,log-food-expanded,log-food-scrolled,log-food-edit,log-food-toast \
  -f appearance=both -f 'device=iPhone 18 Pro' -f record=true
```

Inspect the native recordings for the scroll choreography, inline-edit transition,
and the toast's overlay/dismissal. A real phone's Liquid Glass scroll performance
still requires owner-authorized, isolated OFJ Preview TestFlight UAT.

## Implementation and limitations

The workflow builds `OpenFoodJournalScreenshots` once, boots one simulator, and
runs the selected UI test using `test-without-building` for each appearance.
The test navigates through the actual tabs and Settings button; it does not
substitute a mock screen. `XCTAttachment.keepAlways` preserves images from passing
tests, and `xcresulttool export attachments` makes the PNGs downloadable without
opening Xcode.

This is visual evidence, not automatic pixel-diff regression testing. It does not
validate real camera hardware, CloudKit delivery, live AI responses, or HealthKit.
The supplied PNGs are app captures, not App Store marketing compositions.
Each image captures the visible simulator screen, including system chrome, at
the view's initial scroll position. Long views can be extended with additional
named captures after scrolling; the workflow does not stitch a whole scroll view.

To add a screen, extend the UI-test navigation and capture name, the script's
`SCREENS` allowlist, and the workflow's input description. Add deterministic test
data if needed, without enabling production services. Keep waits tied to visible
UI elements and preserve normal app behavior outside screenshot mode.


### Settings appearance and iCloud status captures

Use `settings-data-sync,settings-gradient,settings-pantry,settings-onboarding-gradient` for the new Preview
scope, with both appearances. These routes work on phone and iPad. The actual
Data & Backup capture shows the collapsed native iCloud row with the Debug
fixture’s “Local only” value. The route then expands the row and checks its
in-memory explanation. The fixture makes no iCloud account request. The gradient
capture explicitly selects Mint then restores Default; Pantry capture enables
the toggle, visits the renamed settings page, then resets the choice. The
fixture starts with the default collection name and adaptive gradient. These
are real UI journeys on synthetic, in-memory data, not device sync evidence.
The onboarding capture replays from Settings → About, skips practice and daily targets, and visits the optional gradient picker without changing a value. No AI key or Apple Health authorization is needed.

### Assistant serving validation and Containers ordering

The opt-in native routes `container-picker` and `assistant-serving-error`
exercise the corrected global-last-used picker ordering and the real rejected
serving conversion/tool activity with a Debug scripted provider. No external
provider calls, production records, or durable fixture writes are made.

```bash
gh workflow run screenshots.yml --repo kvn8888/OpenFoodJournal --ref YOUR_BRANCH \
  -f screens=container-picker,assistant-serving-error -f appearance=both -f record=true
```

### Shelf expiry

`screens=shelf-expiry,shelf-expiry-archive` exercises the real Shelf expiry behavior with the isolated Debug screenshot store. One synthetic food has a pin and last-use date eight days ago; another has a fifteen-day-old pin/last use; the others have fresh pins. The Saved Foods capture verifies that the eight-day-old food remains visible without its “(on shelf)” suffix and that a fresh pin keeps its suffix. The Archive capture demonstrates that the fifteen-day-old food remains saved, but is hidden from active browsing by the independent 14-day cosmetic archive rule. It does not change the default gallery or the real persistence clock.

Select `assistant-column` to capture and search the conversation list, pinned on a wide canvas or opened as a drawer on a tablet-shaped cover display. The `assistant` route also works on compact windows.
