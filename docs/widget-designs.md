# Home Screen widget designs (#190)

The 1.6.1 first pass is a privacy-safe launch and calendar collection, not a live
nutrition-data surface. It uses public WidgetKit and SwiftUI APIs. The
extension never reads/writes SwiftData, CloudKit, Apple Health, Turso, the
Keychain or other shared data. There are no App Groups, personal values, energy
targets, fake measurements, or rewarded low-intake states. Nutrition layouts
are entry points to **History**, where real nutrition data stays inside the app.

## Ten addable designs

| System family | Design | Content and destination |
|---|---|---|
| Large (4×4) | Journal Desk | Actual local date, Journal, Saved Foods, History, Assistant |
| Large (4×4) | Week Calendar | Actual local week, Journal and History |
| Large (4×4) | Nutrition Explorer | Neutral nutrient categories, link to History |
| Medium (4×2) | Today's Journal | Date card, link to Journal |
| Medium (4×2) | Journal Shortcuts | Journal and Saved Foods |
| Medium (4×2) | Week at a Glance | Actual local week, link to History |
| Medium (4×2) | Nutrition Review | Nutrient category labels, link to History |
| Medium (4×2) | Reflect & Ask | History and Assistant entry points |
| Small (2×2) | Journal Date | Date card, link to Journal |
| Small (2×2) | Saved Foods | Collection shortcut |

A widget tap only selects a root tab. It does not reset a Journal date, dismiss
an existing draft, trigger an inference, request hardware/Health access, or
insert any record. The scheme is unique per app lane. Onboarding remains
authoritative; no widget route bypasses it. The app's own navigation state is
preserved. Widget wording remains static (not dependent on local preferences).

## Review and artifacts

Debug/Preview **Journal → Settings → About → Widget Gallery** shows all ten
shared production SwiftUI layouts, with a size picker and Light/Dark selection,
using a fixed synthetic calendar date. The gallery does not install widgets
and is independent of extension signing. It intentionally hides link
interaction. Gallery uses reference point dimensions, not a claim that those
are the actual WidgetKit sizes on every device.

On hosted Xcode, run the manual **Widget Design Artifacts** workflow. It runs
`WidgetGalleryArtifactTests/testRenderAllWidgetDesigns` on the pinned iPhone
simulator, renders the exact shared SwiftUI view with ImageRenderer at
3×, validates 20 unique PNGs (ten designs × two appearances), and exports
`widget-designs-<run id>` with the originals, contact sheet `index.html` and
commit/hash/dimensions manifest. No app-local build or real device use. These
are production content renders, not SpringBoard screenshots.

Once actual WidgetKit embedding is available in the signed Preview build,
verify all 10 names/sizes in Apple's gallery and add each widget on an iPhone
and iPad, exercise destination links, local-midnight/daylight-saving and time
zone updates, Home Screen appearances (light/dark/tinted/clear), text
legibility, VoiceOver, cold launch/onboarding, and distinct Preview/Release
installs. WidgetKit schedules timeline refresh and may defer updates, so
visible dates are calendar entry dates, not sync or journal freshness claims.
Do not claim actual system rendering from a reference gallery PNG.

## Native target and release isolation

The native `OpenFoodJournalWidgets` App Extension uses the shared
`OFJWidgetPresentation.swift` source, a date-only WidgetKit provider with
successive local-midnight timeline entries, and ten unique kind identifiers.
The host app embeds exactly one app extension. The extension has no
entitlements file, App Group or private-data capability.

| Lane | Widget extension ID | URL scheme | Signing |
|---|---|---|---|
| Debug | `k3vnc.OpenFoodJournal.dev.widgets` | `ofj-dev-widget` | unsigned hosted CI; separately provisioned only if needed |
| Preview | `k3vnc.OpenFoodJournal.preview.widgets` | `ofj-preview-widget` | Preview App Store profile |
| Release | `k3vnc.OpenFoodJournal.widgets` | `ofj-widget` | separately approved production App Store profile |

Both signed lanes require a separate profile covering the widget ID and the
**same existing distribution certificate** as the matching host profile.
Use an App Store profile, team `83B48K23H4`, explicit widget App ID,
no HealthKit, CloudKit, App Group, shared Keychain, or push capability.
The existing main app profile and its data isolation remain unchanged.
Set the protected environment secret `APPLE_WIDGET_PROVISIONING_PROFILE_B64`
to the lane-specific profile when available.

Owner authorization extends **only** to Preview's protected
`testflight-internal` job running on `refs/heads/testflight` after
validation of the Preview app record. If the dedicated widget profile secret is
absent, `.github/scripts/resolve-preview-widget-profile.py` uses the existing
ASC team key and parent profile to resolve an exact existing Preview App ID
and a matching active App Store profile. It reuses valid profiles; if missing,
it checks the parent's existing certificate and creates only that literal
Preview App ID/profile, rereading on a create conflict. It does not create,
revoke, replace or edit certificates; assign capabilities; mutate other App IDs;
or change GitHub secrets. Credentials, JWTs, raw Apple responses and profile
bytes never enter logs/artifacts. No production API mutations are authorized.

The resolver uses publicly documented
[Bundle ID listing](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-bundleids),
[Bundle ID registration](https://developer.apple.com/documentation/appstoreconnectapi/post-v1-bundleids),
[bundle-specific profiles](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-bundleids-_id_-profiles),
[certificate listing](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-certificates),
[profile creation](https://developer.apple.com/documentation/appstoreconnectapi/post-v1-profiles),
and [ES256 team-key JWT authentication](https://developer.apple.com/documentation/appstoreconnectapi/generating-tokens-for-api-requests).
It is fail-closed on malformed responses, permission errors, unexpected IDs,
certificate mismatch, missing/expired profile, or shared/sensitive entitlements.
Offline fixtures cover reuse, missing resource creation, conflict reread,
wrong lane/cert, entitlement rejection and trusted-job guard; they make no
Apple requests. Actual Apple API access is unverified until protected
Preview execution. If access is denied, stop and supply the separate
Preview profile secret through the protected environment, do not switch
to a different lane or use production credentials.

The signed IPA verifier checks extension count, exact lane bundle identity
and matching build/marketing versions, WidgetKit entry point, embedded
profile where present, and absence of sensitive/shared entitlements. Archive
uses distinct per-target profile variables and export maps both bundles.
Release provisioning remains manual: an authorized owner must configure its
exact extension App ID/profile and production environment secret before
promotion. Never auto-provision production.

The design-gallery commit is deliberately independent of the native target
and provisioning changes, so a Gallery-only Preview review can proceed with
existing main-app signing should the extension be externally blocked.

## Platform references

- [Apple — Create a widget extension](https://developer.apple.com/documentation/widgetkit/creating-a-widget-extension)
- [Apple — Link to app scenes](https://developer.apple.com/documentation/widgetkit/linking-to-specific-app-scenes-from-your-widget-or-live-activity)
- [Apple — Keep widgets up to date](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)
- [Apple — ImageRenderer](https://developer.apple.com/documentation/swiftui/imagerenderer)

Future data-bearing widgets require a separate approved design with an
opt-in protected per-lane App Group snapshot and stale/missing behavior.
Adding an App Group must not silently change the existing SwiftData store URL.
