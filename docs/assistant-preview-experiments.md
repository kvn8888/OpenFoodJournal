# Assistant Preview experiments (#200 and #201)

Temporary Chat is gated to Debug and OFJ Preview. The existing custom attachment
and mode morphs are the chosen composer presentation in all environments.
Native rendering, focus and dismissal behavior must be verified on hosted
simulators or authorized OFJ Preview TestFlight UAT.

## Temporary Chat

The top-right eye-slash toggle switches the existing Assistant tab in place to a
text-only Temporary Chat. No modal or separate screen/composer is presented.
The active accent/icon, centered Temporary Chat empty state and concise notice
identify the mode. Optional in-place About details explain provider retention,
billing and text-only constraints. The existing ScrollView, glass transcript
bubbles, AssistantMotionComposer UITextView and send/stop control are reused.
The normal draft, staged attachments, editing identity and selected thread stay
independent. The temporary session owns its draft; the text binding rejects
stale callbacks across mode changes. One composer capability value controls
attachments, model selection, saved prompts and persistent context. The
session-identity observer is the single mode presentation cleanup path.
The isolated `AssistantTemporaryTranscript` shares normal bubble text/glass and
the per-piece native context menu, limited to Copy and native text selection.
There is one About control. The phone history sidebar (toolbar or swipe) and
iPad column retain ordinary New Chat actions; selecting normal history or
starting a new chat exits temporary mode. Temporary Chat is exclusive with the normal run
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
cleanup, session-owned rejected/unsent drafts, late draft callbacks and a fresh
subsequent session. Composer reducer coverage verifies text-only capabilities
deny both overlays without dropping input. It does not prove a provider's retention
policy. The native UI test exercises inline toggling, a separate empty
draft, text-only send/reply, restoration of the normal draft and generated
sample attachment, reopening empty and leaving the tab. A second UI test covers
background cancellation and history selection. Both live in
`AssistantTemporaryChatUITests`. The opt-in existing screenshot
workflow routes `assistant-temporary-inline` and `assistant-temporary-inline-reply`
require both dedicated cases and the screenshot route to pass; `record=true`
also retains one native MP4 per appearance. UI checks use the
scripted, network-free fixture only.

## Composer menu decision (#201)

The owner chose the existing custom attachment (+) and Fast/Smart morphs after
reviewing the native simulator comparison. The alternate System Menu and two
matched-source popover implementations, Preview selector, launch variant flag
and dedicated comparison-only recording workflow are retired. Existing saved
experiment selections are ignored; there is no data or preference migration.

Keep the measured custom geometry, source anchors, action routing, focus and
outside-tap dismissal behavior unchanged. The SwiftUI system menus in Saved
Foods are unrelated and remain native. The Debug `menuReview` transcript is
retained for Temporary Chat and native per-piece context-menu regression
evidence, not as a composer variant. General screenshot and native recording
routes remain available in Generate Screenshots. Compile/unit contracts and
actual hosted/Preview visual results are separate evidence; never use real
personal data or a local shipping app build for verification.
