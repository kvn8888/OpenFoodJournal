---
name: openfoodjournal-ui
description: UI/UX design system and component patterns for OpenFoodJournal. Use when building new views, adding UI components, styling elements, presenting sheets, or modifying any view file. Contains the project's design tokens, component catalog, animation conventions, and layout patterns so new UI stays visually consistent with the existing app.
---

# OpenFoodJournal UI/UX Design System

Living reference for every visual and interaction pattern in the app. Consult before creating or modifying any SwiftUI view. Update whenever a new pattern is established or an existing one changes.

`OpenFoodJournal/Views/Shared/OFJDesignSystem.swift` is the executable source of truth for shared values. This document explains intent and usage; when the two differ, update the document and code together. Architecture-only work must preserve the current visuals unless a separate reviewed design issue explicitly authorizes a redesign. Issue #45 authorizes one exception: the Journal calendar/header treatment documented below.

## Review UI designs before implementation

- Start with the familiar iOS interaction for the task. Check Apple’s [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/) and the relevant native API, then look for the same interaction in OFJ. A system symbol alone does not give a custom control the system gesture, accessibility actions, or motion.
- If a plan or handoff proposes a user-visible departure from that interaction, show the native option alongside the proposed departure, explain the tradeoff, and get the owner’s approval before implementing it. Ask a focused question when entry, cancellation, saving, or returning could reasonably lead to different visible states. Carry forward decisions the owner has already made.
- Before implementing a design change, share an interactive HTML reconstruction of the current and proposed UI and render a side-by-side PNG from that HTML for review in chat. Ground the current side in the shipping screen or a captured Preview build. Use the same data on both sides. Let the owner try the gesture or state change being decided, including its return path. Identify UAT-only controls and distinguish intended behavior from verified native behavior.
- For changes to motion, review a recording of the actual app in both directions, including intermediate frames and the first moments after completion. A passing endpoint test or two settled screenshots can miss a snap, disappearing artwork, or overlapping controls.

### First Log onboarding and image defaults

The onboarding step after Assistant is Other Options, with native Form sections and the existing pinned primary action. Weight Loss Mode selects the shared Weight Loss background-gradient preset (green below the exact configured goal, neutral at it, red above); off selects Default, and replacing custom colors requires confirmation. The same preset is available through Appearance → Background gradient; preserve existing ring overrides and strength. The optional food-image toggle defaults on, shares the Food Icons generation and display settings, and explains the provider key and potential API charges. Key entry and general missing-key notices are provider-neutral, while the selected provider's credential page and model labels retain accurate names. Automatic selects OpenAI or Gemini based on the saved keys and selected Assistant provider, with explicit image provider overrides preserved.

## Quick Reference

| Token | Value | Where Used |
|-------|-------|------------|
| Card corner radius | 20 pt | MacroSummaryBar, glass cards |
| Button/chip radius | 12 pt | Remaining calorie pill, macro chips |
| Badge radius | 8 pt | Status badges, small pills |
| List row insets | `(8, 16, 8, 16)` | All List rows |
| Section gap | 12–20 pt | Between major sections |
| Min hit target | 44 pt | All tappable elements |
| Glass availability | iOS 26+ (no guards) | Entire codebase |

## Color System

### Macro Colors (Canonical)
| Macro | Color | Usage |
|-------|-------|-------|
| Calories | `.orange` | Calorie countdown, energy metrics |
| Protein | `.blue` | Protein goals, progress rings |
| Carbs | `.green` | Carbohydrate goals, progress |
| Fat | `.yellow` | Fat goals, progress |

### Progress Status Colors
| Status | Color | Threshold |
|--------|-------|-----------|
| Met | `.green` | 95–105% of goal |
| Near | `.yellow` | 50–80% of goal |
| Slightly over | `.orange` | 105–120% of goal |
| Way over | `.purple` | >120% of goal |
| Under | `.red` | <50% of goal |

### Journal Calendar Calorie Colors

Settings → Appearance → Background gradient opens a preset-first picker (Default, Mint, Ocean, Lavender, Off), with advanced customization one tap away. The new presets have uniform aesthetic color and glow opacity across all progress states, preserve custom calendar rings, and require confirmation before replacing custom gradient colors. Off retains underlying colors and rings; presets preserve nonzero strength and existing near/below linkage. The same picker is optional from the final onboarding form and leaving it alone retains the existing setting. Abstract swatches use the production renderer, not personal calorie totals; copy explains color is visual preference, not a health/adequacy signal.

The advanced editor edits the two gradient colors and calendar ring for each of the four states. Light/Dark and state selection in the editor are previews. Near goal initially follows Below goal for its gradient; its ring is always independently editable. Strength (0–200%) affects the gradient only. The weekly and monthly calendar rings read the same local palette. The shared Journal, History and nutrition-detail backgrounds use it. The following are the adaptive defaults.

The advanced editor follows the owner-approved 2026-11-28 design (`journal-background-mobile.png`): one card with a fixed-size miniature Journal (402×874 pt layout scaled 0.34, using the production `JournalCalorieBackground`) beside a Light/Dark segmented picker and four always-visible calorie-state choices with ring indicators and thresholds. Below it, `<State> colors` lists Inner, Outer, and Ring color rows: a Default pill, six wrapping 32 pt swatches, and a rainbow "+" that wraps the native `ColorPicker`. Then come Strength (Off/Default/Bold) and an accent-tinted Restore row. The preview card stays pinned while the controls scroll, except on short screens and at accessibility sizes. At accessibility sizes the card stacks vertically, and the title and value pairs stack too. Do not port the playground's DEMO pill.

These roles apply only to `WeeklyCalendarStrip` and the selected-day Journal background. They do not recolor History or other progress components.

| Status | Ring | Threshold | Journal background |
|--------|------|-----------|--------------------|
| Below goal | `Color.primary` (black in light mode, white in dark mode) | <80% | Subtle yellow/orange |
| Approaching | Existing light green | 80–95% | Subtle yellow/orange |
| Goal met | Existing green | 95–105% | Subtle green |
| Over goal | `#D86669` | ≥105% | Subtle orange/pastel |

### Opacity Conventions
| Element | Opacity |
|---------|---------|
| Glass tint | `0.35` |
| Background highlight | `0.12` |
| Disabled state | `0.5` |
| Separator lines | `.secondary.opacity(0.4)` |
| Secondary text | `.foregroundStyle(.secondary)` (system) |
| Tertiary text | `.foregroundStyle(.tertiary)` (system) |

## Typography

| Role | Font | Weight | Size |
|------|------|--------|------|
| Display macro total | `.system(size: 32, weight: .bold, design: .rounded)` | bold | 32 |
| Section headline | `.headline` | default | ~17 |
| Row title | `.body` | `.fontWeight(.medium)` | ~17 |
| Row subtitle | `.caption` | default | ~12 |
| Form label | `.subheadline` | default | ~15 |
| Calendar weekday | `.caption.weight(.semibold)` | semibold | ~12 |
| Calendar day | `.title3.weight(.semibold)` | semibold/bold when selected | ~20 |
| Numeric alignment | `.monospacedDigit()` | — | inherited |

**Convention:** All numeric displays use `.system(design: .rounded)`. Precise alignment uses `.monospacedDigit()`. When a numeric readout changes in place, apply `.ofjNumericTextTransition(value:)` with the underlying number so increases and decreases animate in the correct direction and Reduce Motion is respected. Do not apply the rolling transition to user-editable text fields while the user is typing.

## Glassmorphism (iOS 26+)

The app targets iOS 26+ exclusively — **no `#available` guards needed**.

### Standard Patterns
```swift
// Card surface
.glassEffect(in: .rect(cornerRadius: 20))

// Circular element (macro rings)
.glassEffect(in: .circle)

// Tinted interactive element
.glassEffect(
    .regular.tint(color.opacity(0.35)),
    in: .circle
)

// Multiple glass elements in proximity
GlassEffectContainer(spacing: 20) {
    HStack { /* glass children */ }
}

// Buttons
.buttonStyle(.glass)           // Standard
.buttonStyle(.glassProminent)  // Primary action
```

### Glass Rules
1. Apply `.glassEffect()` **after** layout and appearance modifiers
2. Wrap multiple glass siblings in `GlassEffectContainer`
3. Use `.interactive()` only on tappable/focusable elements
4. Use `.glassEffectID(_:in:)` + `@Namespace` for morphing transitions
5. Prefer `.glassEffect()` over `.background(.ultraThinMaterial)` for new UI
6. `WeeklyCalendarStrip` deliberately has no outer glass card; the selected-day rectangle (Classic) or each day's capsule (Pills) is the only local material surface

See the `swiftui-liquid-glass` skill for the complete Liquid Glass API reference.

## Navigation Architecture

### Tab Structure
4-tab `TabView` at root with `.tabBarMinimizeBehavior(.never)`:
| Tab | View | Icon |
|-----|------|------|
| Journal | `DailyLogView` | `book.pages` |
| Food Bank | `FoodBankView` | `refrigerator` |
| History | `HistoryView` | `chart.xyaxis.line` |
| Assistant | `ChatView` | `sparkles` |

Each tab wraps its content in `NavigationStack`.

Settings is not a root tab. `DailyLogView` owns a top-right Settings toolbar `NavigationLink` and pushes Settings on the Journal's existing stack. `SettingsView` must not create a nested `NavigationStack`; previews or other standalone hosts wrap it when needed.

### Modular Hub Settings (Preview and Debug)

`SettingsHubFeature.isEnabled()` routes all builds to `SettingsHubView` (`Views/Settings/Hub/`). The owner-approved source is the 2026-11-28 "Modular Hub" prototype (`redesign-2.html`), chosen over "Quiet Index". Provider pages explain the settings users need to enter. Key management and Privacy & Safety carry the Keychain disclosures. The Assistant starters (Plan my next meal, Review my week, Log a meal) focus an editable draft.

- **Root order:** native collapsing large title, an in-content search field (about 20 indexed settings; every typed word must match title, breadcrumb, or keywords), the Environment module (non-Release only, PREVIEW/DEV badge), Daily targets, the AI & models readiness module, one category module (Appearance, Goals & meals, Food Bank, Usage & cost, Health & connections, Data & backup, Privacy & safety, About), and a quiet footer.
- **Visual language:** `SettingsHubColor` tokens (canvas `#F2F2F4`/black, modules white/`#151517`, hairline border), 28 pt continuous module radius, 56 pt rows with 18 pt padding, 22 pt icons, separators inset 56 pt (18 pt in icon-less modules), uppercase 13 pt module headers, 18 pt gaps. Do not mix `Form`/`List` rows into hub pages; reuse `SettingsHubModule` and the row components. Controls stay native (`Toggle`, menu `Picker`, `DatePicker`, `Link`, segmented `Picker`).
- **Daily targets:** gram labels above a 5 pt segmented bar. Segment widths are each macro's share of Atwater calories (4/4/9); when any share is under 20% the labels switch to equal columns with color dots while the bar stays proportional. Colors are the approved solid `#0A84FF` / `#32D74B` / `#FFD60A` in both appearances. Hub views read the `goals.*` keys through `@AppStorage` (`SettingsHubGoalKeys`) because `UserGoals` ignores observation.
- **Icons:** template SVGs in `Assets.xcassets/SettingsHub` generated from the prototype's icon map — integrations and food-bank from the Sol set; about, key, assistant and reset from Astra; the prototype's mappings for the rest; `whatsNew` (About → What’s New) was drawn to match. Add new keys to `SettingsHubIcon` and the asset catalog together.
- **Keys:** one key page per credential (`SettingsHubKeyPage`), reached from provider pages, AI & models, and API Keys. Removing a key asks for confirmation. Values stay in Keychain; `SettingsHubCredentialStatus` tracks only presence.
- **Data & Backup iCloud:** use one native `DisclosureGroup` and `LabeledContent` row in the hub shell. Show the active account/store status at a glance. Expansion explains that state. A configured private store offers a read-only account recheck with the standard refresh symbol. Preview’s separate Build Environment disclosure shows session-only event diagnostics for #191. The in-memory fixture shows “Local only” and explains its session lifetime when expanded.
- **Appearance:** use the native device-local Pantry naming switch with a concise explanation; both names remain searchable. Collection routes/identifiers stay stable. The preset-first Background gradient page retains Advanced customization.
- **Reused shipped editors:** Journal Background, Shelf Recommendations, Turso Integration, and Sources & Disclaimers keep their own native layouts.
- **Copy:** keep Kevin's approved Atwater sentence with the "Atwater system" link and the meal-grouping sentence verbatim. Show food images lives under Appearance → Journal.

### What’s New sheet

- Native `NavigationStack` sheet: inline “What’s New” title, Done as the confirmation action, and a segmented 1.6/1.5 picker in a top `safeAreaBar` so it stays reachable while the cards scroll. Switching versions crossfades (no animation under Reduce Motion) and starts at the top.
- Header: “Latest update”/“Previous update” eyebrow, a heavy rounded version numeral in the release gradient (1.6 teal→indigo, 1.5 orange→pink), and a decorative fan of the first three icon tiles. The header is one VoiceOver heading; the fan hides at accessibility sizes.
- Cards are solid `secondarySystemGroupedBackground` (24 pt continuous radius), not glass: they are content, not controls. Background Assistant and, on iPad, iPad support are featured cards with a wide illustration; the rest are compact rows with a 44 pt tinted icon tile. Each card is one combined accessibility element with `whats-new.highlight.<id>`.
- Icons are purpose-drawn template SVGs in `Assets.xcassets/WhatsNew` (28 pt grid, 1.75 stroke, round caps, duotone via 20% fill opacity; illustrations on a 300×132 grid). They take the feature tint, so one asset works in light and dark. Add new highlights with a matching asset; `WhatsNewContentTests` checks every asset exists.
- Two columns when the measured page width is at least 640 pt and text is not at an accessibility size (iPad form sheets can report compact width); otherwise a single column. The sheet requests `.presentationSizing(.page)` so iPad has room for two columns; iPhone is unchanged. Accessibility sizes also stack each card's icon above its text. Increased Contrast uses primary detail text and a separator outline.
- Copy is owner-approved; change it only with the release notes in `metadata/releases/<version>/`.

### Home Screen widgets

All Home Screen widgets and the About widget gallery were retired at the owner's direction. Do not reintroduce them without approval. Use the existing opt-in `settings-about` screenshot route to verify the About page.

### Screenshot evidence

The optional `Generate Screenshots` workflow captures real simulator views using Debug-only sample data. Preserve `journal.settings` and `food-bank.food.<UUID>` accessibility identifiers when refactoring navigation. Calendar/date controls use `AppPresentationDate.now`, which remains real time outside explicitly enabled screenshot mode; do not move persistence or network-service clocks onto it. The standard captures are Journal, Scan, Food Bank, Log Food, History, Assistant, and Settings; Modular Hub captures (`settings-bottom`, `settings-search`, `settings-goals`, `settings-appearance`, `settings-ai`, `settings-data-sync`, `settings-gradient`, `settings-pantry`, `settings-onboarding-gradient`) are also selectable. The gallery supports `whats-new` and `whats-new-previous` from Settings → About on iPhone and iPad. Compatible retakes reuse simulator test products; each run still drives the real interface. All use Large text size in light/dark appearance. Explicit iPhone routes `journal-edit-swipe`, `journal-delete-swipe`, `journal-entry-menu`, `journal-nutrition`, and `journal-nutrition-return` exercise native gestures in the synthetic fixture store with Berry Purple and motion enabled. They are not included in the standard `all` gallery. Extend the capture routes and deterministic fixtures together; never replace a production view with a mock screenshot-only layout. See `docs/screenshots.md`.

### Journal Calendar/Header

- Owner-approved playground transfer: Journal and Food Bank food rows use the shared `FoodMacroPill` (110×40pt at standard text size, lavender/green/amber stacked values/g (lowercase SI gram unit) on neutral glass). Do not restore separate row chips or port the RGB/overlapping-circle experiments. Journal food-image slots use Food Bank's 51pt image/58pt column and a separate Settings toggle; hiding them removes their layout space. Missing images are placeholders, not generation triggers. At accessibility text sizes the pill moves below row content.
- MacroSummaryBar rings use 4.3pt strokes, 0.1 track opacity, 16pt values fitted to 40pt, 7pt ring-label gap, and D86669 overage. Micro slots 4/5 use adaptive primary color. Keep all configured nutrients and real user goals.
- Background gradient stops: 0, 0.25, 1; radial range 16–800pt. Light below/near: yellow .13/orange .08; met: green .14/.05; over: orange .15/red .10. Dark below/near: yellow .20/orange .20; met: green .20/.10; over: orange .20/red .15. Dark base RGB .035/.035/.04. These are independent tuning values, not a blanket opacity applied to the screen.
- The large navigation title is the selected month and year, not the static word “Journal.”
- The Today action moves into the navigation toolbar whenever the selected date is not today.
- Today and Settings are separate native trailing `ToolbarItem`s with stable string IDs. Only Today is conditionally inserted; Settings remains alive while iOS animates the surrounding Liquid Glass regrouping. Do not wrap them in one hand-built `HStack` or disable the Settings transaction animation.
- `WeeklyCalendarStrip` remains a horizontally paged Sun–Sat week scroller, but does not draw an outer glass box or a duplicate month header.
- Every selectable day is a real `Button` with a 44+ pt target. Two styles share one strip through `JournalCalendarStyle` (Settings → Experiments, Preview and Debug; Release always resolves to Classic). **Classic** highlights only the selected, pressed or hovered day with a rounded rectangular material. **Pills** draws every day as an upright capsule that matches `FoodMacroPill`: neutral glass at rest, solid and lifted when highlighted. Keep that glass mounted and fade the solid layer over it. The pill's 42 pt ring shrinks on narrow phones, pills stop growing at 52 pt so they stay upright on iPad, and weekdays use one letter at accessibility sizes. The list row gives up `calendarStripMargin` and each style adds its own margin back **inside** the scroll viewport, with 12 pt above and 16 pt below, so shadows are not clipped. Keep the calendar list row’s vertical insets at zero.
- Settings → Experiments holds designs under trial. Each option shows a sample drawn with the real component, stores a device-local value, defaults to the shipping design, and is ignored in Release. Remove the losing option once the owner decides.
- Future days are disabled and dimmed, with an empty dashed progress-ring track (Pills adds an outline-only capsule).
- Ring and background states come from `OFJColor.JournalCalorieState`; do not duplicate threshold or hex logic in the view.
- Calendar progress is required value input from `DailyLogView`'s shared query-backed `JournalDayTotals`, also used by the macro bar. Do not add per-cell store fetches, `@State` total caches, or `.id` refresh hacks. Animate only the ring's progress/color on data changes, respect Reduce Motion, and preserve the nonanimated date-number weight transition.

### Scan Camera

- In ordinary Debug screenshot mode only, `ScanCaptureView` selects a white preview with the same production `ScanCameraControls` and simulated zoom/torch state. It never constructs `CameraController`; capture/library callbacks are inert. Release and ordinary Debug launches still use the unchanged live camera implementation. `journal.add` and `journal.action.scan` provide nonvisual navigation hooks for the capture test.

- The live camera is the mode-selection surface; do not add a separate full-screen mode chooser.
- `CameraController` starts and stops `AVCaptureSession` on a dedicated session queue. Never call `startRunning()` on the main actor; that is the ~1s scan-sheet hitch.
- Show exactly three labeled rectangular controls in this order: Scan Food, Barcode, Food Label.
- Show exactly three compact zoom steps—0.5×, 1×, and 2×—immediately above the mode row. They are ordinary camera-style capsules, not Liquid Glass. Unsupported hardware steps remain visible but disabled.
- The initial camera input is the physical wide-angle lens only. Selecting 0.5× swaps the single session input to the physical ultra-wide lens; 1× and 2× share the physical wide lens, with 2× applying a 2.0 device zoom factor. Never initialize a virtual triple/dual multi-camera input.
- Place circular torch and photo-library controls to the left and right of the centered shutter.
- The top-left circular control exits. Show the top-right circular retry control only when a prior submitted scan exists.
- Camera mode, utility, exit, and retry controls use dark Liquid Glass with white labels/icons over the live preview, with no bottom legibility gradient. The discrete zoom capsules are the deliberate non-glass exception. Do not add a logo, real-time ingredient callouts, or instructional caption bubbles over the preview.
- The full-screen preview uses `.resizeAspectFill`, so it must publish its normalized visible camera rectangle through `metadataOutputRectConverted(fromLayerRect:)`. Snapshot that rectangle at shutter time and crop the still before review, barcode detection, or AI submission; never show or analyze uncropped sensor content that was outside the viewfinder.
- `ScanCameraModeDescriptor.supported` is the executable order/label contract; `OFJLayout` owns camera control geometry.

### Scan Lightbox Review

- Applies to Scan Food and Food Label when `AssistantScanHandoffFeature` is enabled. Barcode has its own overlay.
- Dark, photo-first: black stage plus a 30%-opacity, 56 pt-blurred glow of the selected photo *behind* the card. Inside the card there is only the photo — aspect-filled, full-bleed, 34 pt continuous corners. Never add blurred fill, gradient, or letterbox strips inside the card, and never re-crop the stored photo.
- The only exit is the sheet's interactive swipe-down with a centered 36×5 grip (white 42%). Do not add an X/close button. The grip is a VoiceOver dismiss action; tapping it does nothing.
- Primary action is the plain text "Ask Assistant" on a solid accent 54 pt capsule — no icon, emoji, or food glyph. Food and nutrition-label photos use the same Assistant handoff. Retake/Start over is the only top-bar control.
- Strip: 60 pt thumbnails (14 pt radius; selected = full opacity + white 2 pt ring with a dark inner ring; others 62%), with Add angle/Library glass tiles (72×60) pinned beside the horizontally scrollable thumbnail list until ten photos. The selected thumbnail is scrolled into view; action tiles never overflow the review. Remove lives on the card (dark glass trash, only with >1 photo) with a 5 s Undo toast.
- Motion: shutter → hero uses `ScanLightboxCaptureMotion` (no overshoot); camera opens from its control via `ScanLightboxCameraReveal`; Ask Assistant uses the momentum landing (no ring/pulse). Every shared-element copy conceals its original until it lands; Reduce Motion crossfades instead.
- Add angle / Retake mask the review with the animated hole in the review's own local coordinate space, wide enough for the reported camera and the review's full safe area. At full reveal the inverse mask is empty, independent of measured-viewfinder timing, so no review material or black bottom strip remains. The separate black cover still protects the area beneath the home indicator when returning to the dark review. The optional hosted `scan-add-angle` route uses generated camera images in the real Lightbox, reaches ten, removes/refills one and stages the entire ordered batch in Assistant (no camera, Photos, model requests, or user data).

### Assistant Attachments

- The Assistant composer attachment menu keeps distinct actions for Take Photo, Photo Library, and Attach PDF.
- Take Photo uses `AssistantCameraPicker` only as a one-image UIKit camera bridge; the result must pass through the same downscaled JPEG and `ChatDraftAttachment` pipeline as library images.

### Assistant History Sidebar

- Opens over the whole Assistant (not a sheet, not a push). The chat stays in place and blurs/fades to a ghost; sidebar content comes out of a blur from a short leading offset; the bottom New Chat capsule (accent-tinted interactive glass, white label) and the circular Search button land last. One progress value drives all of it so it can be scrubbed by a finger.
- Destinations must be real and working: previous threads, New Chat, Search, Photos & Files, and per-thread Rename / Regenerate Title / Delete (with confirmation). Do not add decorative or unsupported navigation items.
- Swipe direction, not start position, separates the transcript gestures: toward trailing opens the sidebar (edge strip or transcript); toward leading peeks at send times. Keep new horizontal transcript gestures compatible with `AssistantHorizontalPan`'s rules (horizontal bias, vertical scroll waits for failure, horizontal scrollers keep touches).
- Day headers are centered `caption.semibold` secondary text, at most one per day and none for a today-only thread. Send times are trailing `caption2` monospaced digits.

### Assistant Response Metadata

- Keep the transcript focused on the conversation. Do not render separate completed-run boxes or an always-visible context meter below every thread.
- A model response's context menu includes **Info**. Its sheet owns provider/model/request IDs, rounds, first-event/first-text latency, total and tool duration, retries, tokens/cost, and the current context estimate/limit/reserves/reconciliation state.
- The Info action belongs only to model responses and must remain attached to the visible bubble so long-press previews do not expand to the full transcript row.
- Composer add/send/stop controls and the prompt pill use the shared `OFJLayout.assistantComposerRestingHeight` metric. Apply raw interactive `glassEffect` to the already-sized circular controls instead of `.buttonStyle(.glass)`/`.glassProminent`, whose control insets make a 48-point label render taller than the prompt. Editing a user message reloads its text and attachment pills into this same composer; a visible editing state must offer Cancel.
- Attach context menus to the visible chat bubble rather than its full-width alignment row. Conversation history starts with a horizontal library of persisted chat images/files and exposes a per-thread Regenerate Title action.
- Camera capture is full-screen, cancels without mutating the draft, and remains disabled on devices without a camera or when the shared ten-image staging limit is full.
- Saved prompts: glass capsule chips (40 pt high, max 240 pt wide, one line, optional leading glyph in secondary color) in a horizontal `GlassEffectContainer` row directly above the motion composer. Use `Menu(primaryAction:)`, not `contextMenu`, for chips in horizontal glass scrollers. The default label is the full prompt on one line; never show a naming dialog when saving.
- The motion composer's resting bottom gap is 12 pt above the tab bar and 4 pt above the keyboard. Keep the transcript's bottom `safeAreaBar` measuring the whole composer stack.

### Scroll Edges

- Preview/Debug apply the soft scroll edge style once at the tab root (`.ofjScrollEdges()`). Do not add per-screen `scrollEdgeEffectStyle` overrides unless a screen needs a different style, and avoid `scrollEdgeEffectHidden` except over full-bleed media.
- Pin bottom actions with `.ofjBottomBar` (`safeAreaBar`) without an opaque background, so the soft edge shows beneath them. A `safeAreaInset` with a solid fill creates a hard edge.

### Appearance and Log Food

- `OFJAccentTheme` owns the user-selectable Blue, Harvest Orange, Leaf Green, and Berry Purple accents. Apply it once at the app root with `.tint(...)` and the `ofjAccentTheme` environment value; do not scatter `@AppStorage` reads through feature views.
- Harvest Orange is the reviewed warm theme: accent `#E9792B`, light canvas/card `#F6F5F3`/`#FFFFFF`, and dark canvas/card `#20201F`/`#2A2A28`. Other accents retain system grouped surfaces.
- Log Food opens expanded for every food. The optional Appearance setting enables tapping the artwork or food identity to compare sizes. The compact header and full quantity card scroll with the content. Only the expanded header pins the art, glow, name, brand, and quantity controls behind the cards; the scroll content reserves their measured resting height. Preserve aspect ratio and alpha. The art stretches from its top edge only during downward overscroll; quantity controls translate by half the pull and fade as the macro card reaches them. Upward scrolling crossfades the centered pinned name/brand into the principal toolbar title/subtitle; keep the accessible navigation title/subtitle. Keep one mounted artwork layer so its position and scale animate together in both directions. The matched spring connects the header states. Respect Reduce Motion, and check actual scroll/material performance on OFJ Preview before claiming the animation is smooth.
- The four nutrient bars retain the portion's numeric values, with the selected journal day's recorded/proposed amounts shown against its existing configured targets where present. Shared segment geometry, staggered additions, and accessible unit-aware labels must use the same recorded day totals; missing or zero macro targets retain the existing composition fallback. Do not imply that any intake amount is a recommendation or achievement. The Log Food disclosure shows read-only micronutrient amounts and units scaled to the selected portion. Only Edit Food exposes the editable per-serving values and units.
- Owner-approved refinement (2026-12-25): while logging on iPhone the sheet has no toolbar buttons. It closes with the native drag indicator, the header moves up under the grabber (`LogFoodArtworkLayout.headerTop`), the whole 156 pt illustration stays visible with 22 pt before the nutrition card, and the stepper centers on the illustration. The pencil sits in the nutrition card's top-right corner in the accent color with a 44 pt target. The action reads “Add to <Meal>” with no calories. Keep the X while editing, where it cancels and anchors the discard question, and in regular width on iPad. In edit mode the card still covers the lower art to leave room for fields.
- Keep the full quantity card in the compact layout. In expanded mode, use the pinned native interactive glass minus/value/plus capsule with 44-point targets and a plain accent native unit menu below. Quantity remains directly editable and accessible as an adjustable element. Unit-dependent stepping and holds preserve positive valid values and the existing amount-preserving conversion. Long identity text wraps/truncates (name at most two lines, brand one); long units truncate only in the compact label, with the full name in the menu. Meal and the native compact DatePicker (date and time chips) precede the floating Add action. Log through the existing nutrition store boundary.
- For single saved foods, the pencil and collection/archive Edit actions enter the same inline Log Food edit mode. Preserve the starting header size while editing and restore the original scrolling position on Save, clean close, or confirmed Discard. In the enlarged editor, name and brand remain above the artwork, nutrition below it; hide logging portion controls and keep the serving-size and unit-mapping fields available. Retain one view tree and scroll position; replace name/brand and per-serving nutrient values in place, expand the micronutrient disclosure, collapse bars/Meal/Date, and replace quantity with serving-size/mapping controls. The bottom action saves the template and returns to the logging presentation without logging. The toolbar X anchors the native discard confirmation for unsaved edits. The Delete Food row anchors its own named confirmation. Dismissing either keeps the food and its draft. Keep composite/calculator editors as their existing sheets and Shelf actions in the collection row menu. No Figma-drawn glass or copied shadow values; use the existing accent, semantic colors, spacing tokens and native Liquid Glass APIs. Animate the shared layout in both directions; replace mutually exclusive input/readout and serving/meal controls using identity transitions. Settle the editor-forced disclosure and list swap in a scoped transaction, and clip the mounted nutrient bars as their heights change. Keep the logging toolbar configuration stable until the return animation and reading-position restoration complete.
- Install `.ofjToastHost(accentTheme:)` once per scene. The shared `OFJToast` floats above sheets in a non-key passthrough window and uses the same `NutritionSurface()` regular Liquid Glass as the Log Food nutrition card. Its message uses Dynamic Type Body with semantic foregrounds and a contrast-adjusted accent. Mark the bottom action bar with `.ofjToastAnchor(_:)`; the underlying controls remain interactive. Use native SwiftUI content, accessible announcement and dismissal, bottom action-bar inset, and a persistent action-bearing hint (only actionless notices auto-hide). The one-time inline-edit Assistant hint offers Ask Assistant with the saved food identity; resolve pending edits before navigation, dismiss the sheet, then use the existing Assistant handoff which immediately submits a new-thread prompt when ready and otherwise leaves it in the composer. Existing provider and write-approval boundaries stay authoritative. Dismissing or using the hint suppresses repeated display.
- The Food Bank `+` menu contains Composite Food, Restaurant Menu, Search Open Food Facts, Manual Entry, Archive, and Manage Brands. AI Search is intentionally retired and must not be reintroduced through another sheet or menu alias.
- Journal/History meal rows expose Save to Food Bank in the long-press menu and leading swipe, with a success/already-saved/error notice. The action saves the logged portion via NutritionStore; it does not overwrite the source food or change the journal entry.
- The build-your-own-meal feature is called **Restaurant Menu** everywhere users read it (owner decision, 2026-12-25). Code, storage and Assistant tool names keep `calculator`; do not rename them.
- Restaurant Menu Build shows Saved Customizations directly below Ingredients. Tap a saved combination to populate ingredient/portion/quantity choices, explicitly save without logging, or swipe to delete. Successfully logged combinations are remembered automatically. Unavailable/stale combinations are labeled and disabled; loading never logs immediately. Keep the current macro cards, quantity controls, and meal picker unchanged.
- Generated food icons use adaptive opposite-luminance matte backgrounds and Apple Vision semantic subject lifting. Successful masks are transparent PNGs; masking failures keep the opaque contrast JPEG. Do not add RGB thresholding, border flood fill, or a manual Pixel Pass action.
- Every expanded Shelf Suggestion row has a trailing native swipe action labeled Remove from Shelf. It explicitly sets `isOnShelf` to false, saves SwiftData, and schedules the Turso mirror; never implement it by toggling, because a repeated gesture must not put the item back on the shelf.
- Accent selection is user data for backup/mirror purposes, while missing or future values must decode to Blue for backward compatibility.

### Sheet Management (Enum-Driven)
**Always use a single enum for all sheets within a page:**
```swift
enum DailyLogSheet: Identifiable {
    case scan, manualEntry, editEntry(NutritionEntry)
    case foodBank, containers

    var id: String { /* unique per case */ }
}

@State private var presentedSheet: DailyLogSheet?

// In body:
.sheet(item: $presentedSheet) { sheet in
    switch sheet {
    case .scan: ScanCaptureView(logDate: selectedDate)
    case .manualEntry: ManualEntryView(defaultDate: selectedDate)
    // ...
    }
}
```
**Never use multiple `@State` booleans for sheet presentation.**

### Sheet Configuration
Every sheet must include:
- `NavigationStack` wrapper for internal nav
- `.navigationTitle()` + `.navigationBarTitleDisplayMode(.inline)`
- Cancel button: `ToolbarItem(placement: .cancellationAction)`
- Save button: `ToolbarItem(placement: .confirmationAction)` with `.fontWeight(.semibold)` and `.disabled()` guard
- `@Environment(\.dismiss) private var dismiss`

## Component Catalog

### Nutrition and History (2026-08-30)

- Port the approved concepts using native iOS navigation, real date-scoped queries,
  and shared `NutritionAnalyticsComponents`; never ship playground fixtures.
- Nutrition uses a 104pt/10pt rounded calorie ring beside macro bars; macro identity
  colors remain until over goal, then D86669. Calorie/micro goal progression uses
  the Journal 80/95/105% palette. History month cells retain the owner's 36pt ring,
  2.5pt stroke and 16pt date numbers, with dotted future dates.
- History's selected-day card belongs directly under the calendar. Week/Month only;
  micros occupy one alphabetical horizontal row without edge-arrow controls;
  partially visible chips imply horizontal scrolling.
- Nutrition's picker/date/summary are one List row with explicit spacing, not
  separate native sections. History date labels and composite captions use the
  shared numeric transition with a full-content trigger; never animate the whole
  glass card just to animate its text. Respect Reduce Motion.
- `JournalEntryButton` owns tap and long-press actions for both Journal and History.
  Its native context-menu preview uses the actual entry row, like Saved Foods,
  rather than a reconstructed preview card. Only the Journal's List wrapper adds
  swipe actions: Edit uses the environment's `ofjAccentTheme.accentColor`, Save Food
  stays green, and Delete retains its destructive role and explicit red tint.
  Food-row fills are clear; do not cover the page gradient with a solid meal card
  or blanket row opacity.
- Nutrition detail keeps the native NavigationStack Back item and leading-edge
  interactive pop. Do not hide the system item and replace it with a dismiss
  button. Preserve the Journal's selected date and summary actions on return.

### Shared Components (Views/Shared/)
| Component | Purpose | Size/Shape |
|-----------|---------|------------|
| `OFJDesignSystem` | Executable color, spacing, radius, type, motion, layout, calendar calorie state, and content-phase foundations | Shared semantic tokens |
| `MacroRingView` | Circular progress for one macro | 56×56 pt, circle |
| `MacroSummaryBar` | 3-column macro cards + calorie headline | Full width, glass card |
| `RadialMenuButton` | Floating "+" FAB with radial menu | Circular, bottom-aligned |
| `MicronutrientSummaryView` | Progress bars for all micros | Full width section |
| `NutrientBreakdownView` | Donut chart + per-food bars | NavigationDestination |
| `NutritionDetailView` | Period picker + glass macro card + glass vitamin/mineral sections | ScrollView on `JournalCalorieBackground` |
| `ServingMappingSection` | Reusable Form section for unit maps | Form section |
| `CursorEndModifier` | Text-field cursor fix + tap-outside keyboard dismiss | Applied at app root |

### Row Components
| Component | Context | Key Elements |
|-----------|---------|--------------|
| `EntryRowView` | List row in DailyLog | Name + brand + calories + macro chips + swipe |
| `SavedFoodRowView` | List row in FoodBank | Source icon + name + serving + calories |
| `MealSectionView` | Section wrapper in List | Header with meal icon + calorie total |

### Inline Component Pattern
Extract reusable card builders as private `@ViewBuilder` functions:
```swift
@ViewBuilder
private func macroCard(_ macro: NutrientKind.MacroType, value: Double,
                       goal: Double, color: Color) -> some View {
    Button { selectedMacro = macro } label: {
        VStack(spacing: 4) { /* content */ }
    }
    .buttonStyle(.plain)
}
```

## Layout Patterns

### List (Preferred for Swipeable Content)
```swift
List {
    MealSectionView(...)  // Returns Section{}
}
.listStyle(.plain)
.scrollContentBackground(.hidden)
```
**Gotcha:** `.swipeActions` is silently ignored outside `List`. Never use `ScrollView` + `LazyVStack` for rows that need swipe actions.

### LazyVGrid (2-Column Cards)
```swift
LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
    macroCard(...)  // 4 cards in 2×2
}
```

### List Row Customization
```swift
.listRowSeparator(.hidden)
.listRowBackground(Color.clear)
.listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
```

### Empty States
```swift
ContentUnavailableView {
    Label("No Saved Foods", systemImage: "refrigerator")
} description: {
    Text("Save a food from a scan first...")
}
```

## Animation Conventions

| Context | Animation | Value |
|---------|-----------|-------|
| Menu open/close | `.spring(duration: 0.4, bounce: 0.3)` | RadialMenuButton |
| Micro-interaction | `.spring(duration: 0.2)` | Option highlight |
| Disclosure toggle | `.spring(duration: 0.3)` | Section expand |
| Progress rings | `.easeInOut` | Value transitions |
| Numeric readouts | `.ofjNumericTextTransition(value:)` | Direction-aware value changes |
| View transitions | `.opacity.combined(with: .move(edge: .top))` | Expanding sections |
| Glass morphing | `.glassEffectTransition(.matchedGeometry)` | RadialMenu items |
| Haptic feedback | `.sensoryFeedback(.impact(flexibility: .soft))` | Menu open/close |
| Sheet chain delay | `asyncAfter(deadline: .now() + 0.15)` | Before next sheet |

**Convention:** Use `withAnimation(.spring(...))` for user-initiated actions. Use `.animation(.easeInOut, value:)` for data-driven transitions. Numeric text must use the shared `.ofjNumericTextTransition(value:)` modifier rather than duplicating `.contentTransition(.numericText(...))`; the shared modifier supplies the animation transaction and disables rolling glyphs for Reduce Motion.

## Form/Input Patterns

### Log Food artwork

Log Food opens with 156 pt artwork, fully visible, for every image resolution, emoji and fallback symbol. A late original may improve the image without changing the layout. Settings → Appearance → Log Food can enable tapping the artwork or food name to switch sizes for the open sheet. The local preference defaults off.

### Editable field surfaces

- Use `.ofjEditableField()` for ordinary app-owned text, number, secure, and multiline inputs across the app. It provides the white light-mode surface and fine outline, with adaptive dark-mode and Increased Contrast colors. For a `TextEditor`, hide its scroll-content background so the surface can show through.
- Apply `.ofjFieldSurface(cornerRadius:)` around an existing padded input or a compound weight-and-unit control. Preserve the one outline or system glass silhouette of the Log Food minus/value/plus control. Keep the native editing view, focus chain, numeric selection, Dynamic Type, password masking, and keyboard actions intact.
- System search, fields inside system alerts, and the integrated Assistant and camera/lightbox composers inherit their host's presentation. Show the owner any proposed new exception. Date, time, and unit pickers are selectors with their own design review.

In Log Food → Edit Food, micronutrient and unit-conversion rows use the native trailing Delete swipe action. A short drag reveals the trash action and a full swipe removes the row from the current draft. Save Changes commits removal and Discard Changes restores it.

### Numeric Text Fields
```swift
// Always use text-backed fields to avoid cursor-jump artifacts
@State private var quantityText: String
let quantity = Double(quantityText) ?? 0

TextField("Weight", text: $quantityText)
    .keyboardType(.decimalPad)
```

### Focus Chain
```swift
fileprivate enum FormField: Hashable {
    case name, calories, protein, carbs, fat
    case micronutrient(String)
}
@FocusState private var focusedField: FormField?

// Chain fields:
TextField("Calories", text: $caloriesText)
    .focused($focusedField, equals: .calories)
    .submitLabel(.next)
    .onSubmit { focusedField = .protein }
```

### Picker Styles
| Style | Use Case |
|-------|----------|
| `.pickerStyle(.menu)` | Compact inline (meal type in cards) |
| `.pickerStyle(.segmented)` | 3–4 options (period picker) |
| Default wheel | In-form selection |

### History Micronutrient Pins
Long-press a History micronutrient chip to open a **Pin** / **Unpin** menu. Pins persist in `UserDefaults` (`history.pinnedMicronutrientIDs`) via `PinnedMicronutrientSettings` and appear in a dedicated row above the full chip scroller. Macros are not pinnable. Pinnable chips use `Menu` with `primaryAction` (tap selects, hold opens the menu) rather than `Button` + `contextMenu`, which does not present inside a horizontal `ScrollView` with interactive Liquid Glass.

### Confirmation Dialogs
```swift
.confirmationDialog(
    "Delete \(food.name)?",
    isPresented: $showDeleteConfirm,
    titleVisibility: .visible
) {
    Button("Delete", role: .destructive) { /* action */ }
}
```

## State Management Patterns

### Service Injection
```swift
// App creates @Observable services, injects via .environment()
@Environment(NutritionStore.self) private var store
@Environment(UserGoals.self) private var goals
```

### SwiftData Bindings
```swift
@Bindable var entry: NutritionEntry  // Two-way binding to @Model
TextField("Name", text: $entry.name)  // Auto-persists
```

### Derived State
```swift
// Compute from primary sources — never duplicate as @State
private var filteredFoods: [SavedFood] {
    searchText.isEmpty ? allFoods : allFoods.filter { ... }
}
```

### Persistence
```swift
// UserGoals uses AppStorage with @ObservationIgnored to avoid conflicts
@ObservationIgnored @AppStorage("goals.calories")
var dailyCalories: Double = 2000
```

## SF Symbols Reference

| Action | Symbol |
|--------|--------|
| Scan | `camera.fill` |
| Manual entry | `pencil` |
| Food Bank | `refrigerator` |
| Containers | `scalemass` |
| History | `chart.xyaxis.line` |
| Settings | `gearshape` |
| Delete | `trash` |
| Add | `plus` / `plus.circle` |
| Breakfast | `sunrise` |
| Lunch | `sun.max` |
| Dinner | `moon.stars` |
| Snack | `leaf` |
| Estimate mode | `wand.and.sparkles` |
| Label mode | `barcode.viewfinder` |

## Checklist for New Views

Before merging any new view:
- [ ] Uses glass effects (not `.background(.ultraThinMaterial)`)
- [ ] Uses executable `OFJ*` foundations instead of repeating an existing shared value
- [ ] Card corners use 20 pt radius
- [ ] Colors match macro color table above
- [ ] Sheets use enum-driven presentation
- [ ] Sheets have Cancel/Save toolbar + dismiss
- [ ] List rows use standard insets `(8, 16, 8, 16)`
- [ ] Animations use spring for user actions, easeInOut for data
- [ ] Numeric inputs use text-backed fields
- [ ] Tappable elements have 44+ pt hit targets
- [ ] Empty states use `ContentUnavailableView`
- [ ] Progress indicators use the status color thresholds
- [ ] Architecture-only work preserves current colors, density, typography, layout, and glass treatment except for explicitly reviewed design issues such as #45's calendar/header treatment
- [ ] Log Food changes preserve serving conversion, Food Bank linkage, micronutrient scaling, and the `NutritionStore.log(...)` mutation boundary

## UI Roadmap

### Containers list

The native Containers sheet retains its system title spacing and shows the native drag indicator. The toolbar plus is replaced by one pinned, text-only Start Tracking pill, reusing the Ask Assistant primary pill style (explicitly reading the selected accent theme) and the standard bottom safe-area bar. Use `FoodSummaryRowView` for Saved Foods and container rows: completed entries show snapshot brand/name, linked food icon (or neutral placeholder), consumed grams, actual consumed calories, and `FoodMacroPill`. Active rows show the starting weight and tracking duration with Weigh, not unmeasured consumption. Keep native List sections, deletion, and existing completion/retracking paths unchanged.

### Start Tracking

Pick a Food presents a separate Start Tracking sheet above the picker, with a native X dismissal; the picker stays mounted with its previous search/scroll state. Successful tracking/logging dismisses the child then the picker. Direct preselected entry points (completed container or scan) open the form without an intermediate picker. The compact header reuses the shared food summary row: icon/calories on the left, brand/name in the middle, known editable serving weight on the right; no divider, shelf suffix, serving subheading, or Change button. Unknown mass stays blank/unknown (no 1:1 guess). The existing form, weight methods and validation remain, with the shared outlined surface around the editable weight and its unit.

### Containers picker

Pick a Food retains its two native List sections. Recently Used is the unique top eight by latest container activity (start or completion); All Foods uses global Saved Foods Last Used order, including newly created items. Search shows one list in the same global order. A Recent shortcut can also appear at its naturally ranked position in the complete library. Do not broaden search or change archive/eligibility policy as part of ordering.

### Assistant serving approvals

Invalid serving proposals produce a failed tool activity, not an approval card. Valid food-writing approval cards show the actual nutrition basis and validated mappings; explicit food-specific weight evidence is displayed where supplied. Use the existing approval style and activity grouping, without changing ordinary CRUD or meal/destination behavior.

### Food Bank Improvements
- [ ] Remove source icons (barcode/fork/pencil) from `SavedFoodRowView` — they add visual noise without value
- [ ] Shift calorie count from right edge to where source icons were (left-center area)
- [ ] Add macro chips (P/C/F) to the right of each food row — same `MacroChip` pattern as `EntryRowView`
- [ ] Add "Last Used" sort option and make it the **default** — newly added foods count as "last used" even before being logged, so recently saved foods surface to the top for better glanceability
- [x] Food Bank and Archive search all normalized query words across name and brand in either order; search-result rows allow two lines for each field

### Keyboard UX
- [x] Tapping outside a text input dismisses the keyboard app-wide — handled once by `CursorEndModifier` with a non-canceling window tap recognizer, so normal button/list taps still work
- [ ] Every keyboard popup must have a "Done" button to dismiss — use `.toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { focusedField = nil } } }`

### Calendar Strip → Continuous Scrollable Calendar
- [ ] Replace fixed Sun–Sat `WeeklyCalendarStrip` with a continuously scrollable calendar
- [ ] Interaction design modeled after iOS Calendar monthly view: vertical continuous scroll with smooth momentum snapping to month boundaries
- [ ] Sticky month/year header that transitions smoothly as user scrolls between months
- [ ] Days show the same progress ring colors as current day cells
- [ ] Tapping a day selects it and scrolls the journal to that date

### Assistant composer menus and starters

Preview/Debug offers a reversible **Composer menu experiment** in Settings → AI & models → Assistant. Default and Release remain the current custom morph. Native System Menu reuses attachment actions and Fast/Smart selection; two real compact popover variants isolate the order of `matchedTransitionSource` and `glassEffect` on iOS 27+ and use the current custom fallback on iOS 26.x. This is an unverified runtime comparison, not a documented guarantee of equivalent animation. Keep the native recording matrix and Saved Foods reference; no adoption until owner reviews real recordings and focus/draft/selection/modal dismissal behavior. The top-right Temporary Chat toggle uses the existing Assistant navigation and composer. An explicit toggle carries unsent text and attachments in either direction. The selected thread resumes when temporary mode ends. Temporary replies and sent photos live in the session transcript, share ordinary chat styling, and never appear in regular history. Keep one About control explaining that the selected AI provider receives what the user sends. The composer retains attachment controls, Fast/Smart model choice and read-only insertion of existing saved prompts. Hide prompt creation and management in temporary mode. Backgrounding or navigating away clears temporary input. Normal New Chat remains in history.


Assistant tool activity uses an expandable text summary per run. Group lifecycle updates by invocation, keep separate searches and write approvals distinct, and preserve provider history.

The Assistant camera leaves the top of the viewfinder clear and keeps capture controls at the bottom. The motion composer grows its plus button into a continuous-corner regular Liquid Glass panel with 66 pt minimum rows and an opaque Reduce Transparency surface. The composer keeps its glass footprint stable. Its plus and model triggers are background-free. Both menu surfaces stay mounted at their anchors and fade their material continuously into the trigger during the fold. The transcript registers the measured composer height with a bottom safe-area bar and explicitly uses soft scroll edges at the top and bottom. Fast/Smart morphs from the measured chip and returns to its current width after selection. Open composer menus consume outside taps, including taps on the composer and tab bar. Both attachment menus use standalone, adaptive monochrome SF Symbols without icon backgrounds, retaining the 33 pt glyph layout and full row hit areas. Empty-state starters fill editable drafts. The health disclaimer and source link are in the Assistant introduction. Journal and Assistant use the selected custom SVG families, History uses a custom trend glyph, and Food Bank uses a matching two-door fridge template. Edited sends reuse the persisted photo thumbnail when available and mount fresh destination probes so stationary transcript rows participate in the same curved flight as new messages.

Assistant transcript day headers and history sidebar Today/Yesterday labels share `AssistantTranscriptDates.relativeDayTitle`: resolve actual calendar-day offsets first, then use named `RelativeDateTimeFormatter` with explicit day components and beginning-of-sentence capitalization. Do not use `DateFormatter.doesRelativeDateFormatting` with injected fixture dates; it uses the real wall clock and makes localization/CI time-dependent.

The Assistant transcript hides its vertical scroll indicator and offers a circular jump-to-latest control while scrolled away. Sidebar settling tracks the displayed fraction and relinquishes hit testing to the chat as soon as closing starts. Sidebar search expands in the bottom action bar above the keyboard and compacts New Chat to its glyph. The mode picker uses the attachment panel radius and marks selection with a checkmark. Scan review paints an edge-to-edge black layer behind its masked content to cover the live viewfinder beneath the home indicator.

Use the `FoodCollectionName` environment for collection and navigation labels (default “Saved Foods”, optional “Pantry”); keep “saved food” for an entry and “Save Food” for an action. The Appearance toggle is device-local and Settings search accepts both names. Do not rename model/storage/protocol IDs or historical copy.

On iPad, use the approved day-overview layout: meals and daily targets share wide windows, with stacked goal tiles in medium windows. Keep selection and unsaved edits across rotation. Assistant measures the window independently of device type. With a short-to-long side ratio of at least 0.63, it uses the iPad Chats list. At 600 available points or more the column stays beside the transcript; on a narrower canvas the history button or edge swipe opens the same list as a drawer. Elongated phone windows keep their existing history UI. The composer and send-time peek stay available in either layout. Saved Foods detail uses the same secondary “(on shelf)” suffix as the list.

### Experimental iPad Journal designs

The day-overview layout stays the default. Focus and Table are owner-requested experiments (2026-12-25) in Settings → Experiments, Preview and Debug only.

- **Shared**: full date beside the week strip, then a row of macro cards (ring, label, "47 g left"). Only the selected card has a surface. The chosen nutrient tints the page and sets the amount under every food.
- **Focus**: large gauge, one factual headline, half-hour bars for when food was eaten, and the day's food list.
- **Table**: large food pictures with no boxes. By meal uses one picture size for the whole day. By size scales picture *area* with the chosen nutrient and always says so in text. Side cards keeps the macro cards in place while meals scroll.
- Food stands on a shared line (`VerticalAlignment.foodBase`); names hang below it. Cutouts render uncropped, pictures with a background stay round, then the food's emoji, then a plain symbol.
- An empty meal is a plate that says "Add dinner" and logs to that meal.
- Sentences state amounts only and never judge intake. Do not reuse the rejected bento card grid.

The native Assistant text view applies focus when the request changes. Begin/end editing callbacks acknowledge UIKit focus changes, including transcript taps after saving selected text as a prompt.

On the Instructions page, one switch enables independent Assistant instructions and Food icon style editors. Each has a matching read-only default disclosure and can start from its own default. Restore Default clears both after confirmation.

Preview and Debug Assistant Memory opens from a labelled row at the top of the Chats sidebar and iPad chat list (`AssistantMemoryRow`), never a toolbar icon. It opens on the remembered list with a `ContentUnavailableView` when empty; + and row taps open a separate editor sheet, so forgetting one preference never clears another draft. Leave temporary mode free of preference controls. Approved by the owner 2026-12-24 (#287).

Debug and Preview Live belongs in the regular Assistant plus menu. `AssistantLivePanel` is one 28 pt glass card with three shapes: setup, viewfinder with controls on the video, and a single 64 pt voice row. Controls are 48 pt circles with a quiet fill, not glass on glass; End is red. On the video, photos sit at the leading edge like the Camera app (a dashed slot holds the place before the first one), then Mute, a centered shutter, Stop video and End. The transcript scrolls clear whenever the card changes height. Setup shows the saved OpenAI key and opens its Settings page. Keep a reviewable photo handoff. A sheet that enables buttons from state must be its own view, or it can read stale values. Use assistant-live and assistant-camera-sample screenshot routes with synthetic imagery only.
