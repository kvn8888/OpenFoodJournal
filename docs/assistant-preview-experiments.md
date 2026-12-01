# Assistant Preview experiments (#200 and #201)

These are gated to Debug and OFJ Preview. Release keeps the established
Assistant toolbar and custom composer animations. Native rendering, focus and
dismissal behavior have not been verified merely by writing this change.

## Temporary Chat

The top-right Temporary Chat button presents a separate full-screen text-only
conversation. The phone history sidebar and iPad conversation column still have
ordinary New Chat actions. The normal draft, attachments, edit and selection
remain in the underlying view. Temporary Chat is exclusive with the normal run
gate, uses the configured provider/model at entry, and makes no tool calls
(no personal data reads, research or writes), title requests, diagnostics or
usage aggregate updates. It does not use saved prompts/custom instructions.
It retains completed turns and opaque continuations only in session memory;
oversize input/history is refused. Stop discards the unfinished exchange. End,
leaving the tab, inactive/backgrounding, and relaunch clear the session. Late
provider callbacks are ignored by turn identity. Transport uses an ephemeral
URLSession disallowing cookies, credential storage and caches. The provider
still receives the text and may retain/bill requests under its own policy.
Normal run persistence, approval mechanisms, and provider behavior are unchanged.

Unit coverage: `AssistantTemporaryChatTests` uses the injected scripted proxy
and an isolated in-memory SwiftData fixture to verify no durable graph or
diagnostic writes, no tool access, normal run exclusion, cancellation/background
cleanup and a fresh subsequent session. It does not prove a provider's retention
policy. UI checks use the scripted, network-free fixture only.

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

After the experiment commit is available on GitHub, manually run **Record
Assistant native menu comparison** on the intended branch. It uses the pinned
hosted Xcode 27.2 runtime, unsigned Debug UI-test products, and
`OFJ_UI_TEST_MODE=1` with `-ofj-composer-demo menuReview`. Each variant and the
Saved Foods reference and a Temporary Chat smoke use native simulator screen
recording plus XCTest screenshot attachments. Download the
`assistant-native-menu-<run_id>` artifact. Verify each test's status and compare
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
