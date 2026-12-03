# Assistant Preview experiments (#200 and #201)

These are gated to Debug and OFJ Preview. Release keeps the established
Assistant toolbar and custom composer animations. Native rendering, focus and
dismissal behavior have not been verified merely by writing this change.

## Temporary Chat

The eye-slash button in the existing Assistant toolbar toggles Temporary Chat.
Unsent text and attachments follow an explicit toggle in either direction.
Sending consumes that input. Closing the session removes its sent messages,
photos and replies. Opening regular history, switching tabs or backgrounding
also clears the temporary draft. The normal conversation stays in history.

The user can choose the next message’s model or tap an existing saved prompt
to insert its text. Inserting text does not send it. Creating and managing
saved prompts are disabled in temporary mode. The configured provider
receives the text and supported attachments the user sends. Its billing and retention policies still apply. The ephemeral transport
disables HTTP caching, credential storage and cookies. The transcript and
attachment bytes live in session memory. Temporary Chat does not write
SwiftData messages, OFJ photo files, iCloud records, backups, saved prompts,
diagnostics or usage aggregates. Provider tools, custom instructions and journal data are excluded from these
requests. Ending a session cancels its request
and invalidates late callbacks.

The two opt-in screenshot routes, `assistant-temporary-inline` and
`assistant-temporary-inline-reply`, capture the staged photo and its temporary
reply from the native UI regression. The test exercises the existing Library
action with a generated photo, toggles the draft in both directions, sends it,
and reopens the original history. The network-free scripted provider
acknowledges the photo only if its request contains image bytes. A second
regression backgrounds an unsent temporary draft and checks the original
history. Add `record=true` for a simulator recording of these interactions.

## Native composer menu comparison

Preview Settings → AI & models → Assistant → Composer menu experiment exposes:

- **Current custom morph** (default): measured bespoke + and Fast/Smart
  overlays in the current composer.
- **System Menu**: native SwiftUI menus, same action routing and mode
  selection with a checkmark. Native rows don't have the bespoke subtitles.
- **Matched source → glass**: actual SwiftUI popovers from source buttons
  annotated with `matchedTransitionSource` before `glassEffect`.
- **Glass → matched source**: same popovers with reversed order as control.

Apple documents `matchedTransitionSource` for navigation transitions
([source API](https://developer.apple.com/documentation/swiftui/view/matchedtransitionsource(id:in:)),
[zoom](https://developer.apple.com/documentation/swiftui/zoomnavigationtransition))
and appearance of Liquid Glass
([glass effect](https://developer.apple.com/documentation/swiftui/view/glasseffect(_:in:))).
The [WWDC25 SwiftUI talk](https://developer.apple.com/videos/play/wwdc2025/323/?time=425)
demonstrates a navigation-zoom sheet and native menus, alerts and popovers flowing
from glass controls. Neither this documentation nor the
[iOS 27.2 release notes](https://developer.apple.com/documentation/ios-ipados-release-notes/ios-ipados-27_2-release-notes)
guarantees the specific modifier-order effect on an arbitrary overlay. Measure,
do not infer: both modifier APIs predate iOS 27 (source iOS 18, glass iOS 26).
Saved Foods has native Add, Brand, and Sort Menu toolbar items; no explicit
matched transition source. These are the reference controls, not evidence for
the hypothesized modifier-order effect.

### Native recording

After the experiment commit is available on GitHub, dispatch the **Agent task**
workflow on the intended branch with `task=assistant-native-menu` and
`build=none` (see `ci/tasks/README.md`). It uses the pinned
hosted Xcode 27.2 runtime, unsigned Debug UI-test products, and
`OFJ_UI_TEST_MODE=1` with `-ofj-composer-demo menuReview`. Each variant and the
Saved Foods reference and a Temporary Chat smoke use native simulator screen
recording plus XCTest screenshot attachments. Download the
`agent-task-assistant-native-menu-<run_id>` artifact. Verify each test's status and compare
the MP4s, with `provenance.txt` showing commit/SDK/runtime. A failed test can
capture useful evidence but is not a successful behavior check. The normal
compile/unit CI job alone is not visual proof.

Repeat in an authorized isolated Preview device session for light/dark,
Dynamic Type, Reduce Motion/Transparency, VoiceOver, iPad orientation/narrow
windows, keyboard open/closed, rapid open/close, mode changes, attachment
limits, camera and file picker dismissal, and subsequent modal latency.
Keep iOS 26.2 support by retaining the existing custom default. The two matched-source variants automatically fall back to the custom morph on iOS 26.x; test that fallback
when a hosted runtime is available or with isolated Preview device UAT.
The synthetic fixture never uses real photos, health data or provider
credentials. Never build or install the shipping app locally.

Review footage before replacing the current custom implementation;
no static image, demo markup, or compile-only result establishes equivalence.
