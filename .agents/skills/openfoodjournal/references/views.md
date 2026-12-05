# Views Reference

## View Hierarchy

```
MacrosApp
└─ ContentView (TabView, 5 tabs, .tabBarMinimizeBehavior(.onScrollDown))
   ├─ "Journal" → DailyLogView
   │  ├─ DateSelectorView (chevrons, "Today"/"Yesterday" labels)
   │  ├─ MacroSummaryBar (glass card, calorie headline, 3× MacroRingView)
   │  ├─ MealSectionView (per MealType, collapsible)
   │  │  └─ EntryRowView (name, calories, confidence badge, P/C/F chips, swipe-to-delete)
   │  └─ FloatingScanButton (FAB, glass, namespace animation, expands to show Manual option)
   │
├─ "History" → HistoryView
│  ├─ DatePicker (graphical, bounded ≤ Date.now)
│  ├─ MacroChartView (segmented selector, stat pills, bar chart + goal rule line)
│  └─ NavigationLink → DayDetailView
   │
   └─ "Settings" → SettingsView
      ├─ Goals section → GoalsEditorView (4 GoalRow inputs, derived calorie check)
      ├─ Integrations (HealthKit toggle, iCloud status)
      ├─ Data (spreadsheet CSV export, JSON backup export/import, Gemini log CSV export)
      └─ About (version, source, license)
```

## Sheet Presentations (from DailyLogView)

```swift
enum DailyLogSheet: Identifiable {
    case scan                       → ScanCaptureView
    case manualEntry                → ManualEntryView
    case editEntry(NutritionEntry)  → EditEntryView
}
```

## Key View Details

### DailyLogView (`Views/DailyLog/DailyLogView.swift`)
- **State**: `selectedDate`, `presentedSheet`, `selectedEntry`
- **Environment**: `NutritionStore`, `ScanService`, `HealthKitService`, `UserGoals`
- Shows `EmptyLogView` when no entries for selected date
- Deletes remove OpenFoodJournal-owned HealthKit samples before deleting the local entry when HealthKit is enabled

### ScanCaptureView (`Views/Scan/ScanCaptureView.swift`)
- **State**: `mode` (ScanMode), `capturedEntry`, `cameraPermissionDenied`
- **CameraController**: `@Observable @MainActor`, owns `AVCaptureSession`
  - Uses `CheckedContinuation` to bridge delegate callback to async
  - `nonisolated` delegate method hops back to MainActor
- **UI**: mode toggle, torch button, capture button (ring + fill), ProgressView while scanning
- **Result**: `ScanResultCard` with editable fields, Retake/Add buttons
- **Review**: Barcode uses the legacy `promptOverlay`. Scan Food and Food Label use `ScanLightboxReview` when `AssistantScanHandoffFeature` is enabled (all build environments) (`Views/Scan/ScanLightboxReview.swift`) layered over the still-running viewfinder; the root `ZStack` defines the `ScanLightboxMetrics.coordinateSpace` shared by the viewfinder, hero card, camera-reveal mask, and the `ScanCaptureFlightLayer` overlay. The review is masked by `ScanLightboxCameraRevealMask` while Add angle/Retake opens the camera over it. The mask converts the named-space origins to its local coordinate space and covers the union of the viewfinder and review safe area; at the fully open endpoint it paints nothing, regardless of stale frame data. The separate black safe-area cover fades out only while opening and returns with the review. `CapturedScanPhoto` (full image, stable ID) is shared by both reviews.

### ManualEntryView (`Views/ManualEntry/ManualEntryView.swift`)
- **Form sections**: Food info, core macros (MacroInputRow), additional details (DisclosureGroup)
- **Validation**: name non-empty && all 4 core macros are valid Double
- **Keyboard**: `@FocusState` per field with submitLabel routing
- Uses `fileprivate enum ManualEntryField` (not private — shared across structs in file)
- Logs to the selected journal date and calls `HealthKitService.sync` when Apple Health writes are enabled

### EditEntryView (`Views/ManualEntry/EditEntryView.swift`)
- **`@Bindable`** NutritionEntry for two-way binding
- Shows scan mode + confidence if not manual
- Save replaces OpenFoodJournal-owned HealthKit samples when needed; delete removes those samples before local deletion

### FoodBankView (`Views/FoodBank/FoodBankView.swift`)
- **Default list**: active foods only; foods auto-hide when `SavedFood.lastUsedAt` is older than 14 days (unless effectively on Shelf) or `archivedAt != nil`
- **Search**: `FoodBankSearchQuery` matches every normalized word against the name or brand (case/accent/width-insensitive, order-independent, partial-word matching, punctuation as separators except apostrophes). No searchable words means normal browsing; searches include archived foods. The result list and brand-option counts use the same candidates before the existing exact brand filter; the selected sort is unchanged. An empty filtered result offers a Clear Brand Filter action. Search-result rows allow two lines for both name and brand.
- **Plus menu**: Composite Food, Nutrition Calculator, Search Open Food Facts, Manual Entry, Archive, Manage Brands. AI Search is retired.
- **Rows**: tap or leading swipe opens `LogFoodSheet` for single/composite foods or `NutritionCalculatorBuildView` for calculators; trailing swipe archives/unarchives or opens `LogFoodSheet` directly in inline edit mode for singles, `CompositeFoodBuilderView` for composites, or `NutritionCalculatorEditorView` for calculators
- **Shelf Suggestions**: each expanded recommendation row has a trailing Remove from Shelf swipe action through `NutritionStore.setShelfMembership(false, for:)`. The shared suggestions, list suffix, preview pane and menu read effective seven-day Shelf membership; expired foods are not deleted.

### LogFoodSheet (`Views/FoodBank/LogFoodSheet.swift`)
- **Logging**: compact/default identity and quantity card scroll normally. Expanded art and identity are pinned behind scrolling cards; measure actual header height, crossfade/shrink the name and brand into an accessible principal toolbar title, stretch only the art on downward overscroll, and fade pinned quantity controls before cards overlap them. Use native compact DatePicker for date/time and amount-preserving unit selection.
- **Nutrition preview**: one shared segment calculation uses recorded day/portion values for all four bars, existing target settings where present, and the existing composition fallback for absent/zero macro targets. Keep quantity conversion, displayed unit labels, accessibility, and `NutritionStore.log(...)` scaling consistent.
- **Inline single-food edit**: operate on a local draft in the same view tree. Identity, per-serving macro/micronutrient fields, serving size, mapping rows, mapping conversion alert, and explicit destructive Delete are editable. Meal/Date and bars collapse. Save commits the template and mappings, schedules the existing mirror reason, recalculates the current log quantity/unit, and returns to logging without adding an entry. Dirty X asks to discard; no edits leak without Save. Composite/calculator retain separate editors. The Food Bank row menu owns Shelf state.
- **Assistant hint**: a one-time shared `OFJToast` HUD above the sheet offers Ask Assistant, using the same regular Liquid Glass surface as the Log Food nutrition card, with adaptive foregrounds and a Body-style message. Resolve pending draft changes before closing Log Food. The existing navigation handoff immediately sends a new conversation prompt naming the saved food and asking for micronutrient lookup; write tools retain their ordinary approval paths.

### CompositeFoodBuilderView (`Views/FoodBank/CompositeFoodBuilderView.swift`)
- **Purpose**: creates or edits a `SavedFood(kind: .composite)` from Food Bank ingredient snapshots
- **Ingredient behavior**: picker copies selected `SavedFood` nutrition into `CompositeIngredientSnapshot`; no source-food references are stored
- **Portion behavior**: each ingredient row has editable quantity/unit; summary recalculates the composite's `1 portion` nutrition live
- **Save behavior**: updates the composite saved-food template only; existing `NutritionEntry` rows stay unchanged

### NutritionCalculatorView (`Views/FoodBank/NutritionCalculatorView.swift`)
- **Library**: `NutritionCalculatorLibraryView` lists `SavedFood(kind: .calculator)` rows from the Food Bank and opens build/edit sheets
- **Editor**: `NutritionCalculatorEditorView` creates or edits calculator identity and a flat list of ingredients with portion names and macro/micro values
- **OCR import**: the ingredient editor can choose an image from the library or camera, then calls `ScanService.extractCalculatorIngredient(named:from:useProModel:)`; the typed ingredient name anchors Gemini, returned nutrients are appended as unnamed portions, and users must name portions before saving
- **Builder**: `NutritionCalculatorBuildView` lets users pick one portion per ingredient, adjust quantities, see live totals, and add the calculated result to the journal
- **Logging behavior**: logs a normal `NutritionEntry` with copied macros/micros and `selectionSummary`; previous entries are not connected to later calculator edits

### FoodBankArchiveView (`Views/FoodBank/FoodBankArchiveView.swift`)
- **Purpose**: browse foods hidden from the active Food Bank list
- **Actions**: search archived foods with the same `FoodBankSearchQuery`, log, edit, or unarchive; search never includes active foods. Single-food Edit opens `LogFoodSheet` in inline edit mode, and composite/calculator Edit continues to use its explicit editor
- **Unarchive behavior**: clears `archivedAt` and refreshes `lastUsedAt` so the food appears in the active list

### HistoryView / MacroChartView (`Views/History/`)
- MacroChartView: segmented picker (cal/protein/carbs/fat), stat pills (avg, goal, vs goal %), bar marks with goal RuleMark

### SettingsHubView (`Views/Settings/Hub/`, Preview and Debug)
- Modular Hub redesign: root search + Environment + Daily targets macro bar + AI readiness + category module; `SettingsHubRoute` destinations are registered once on the root with `navigationDestination(for:)`.
- Pages: Build Environment, Appearance (accent, Journal background, Show food images), Goals & Meals (inline targets saved as typed, meal start times), AI & Models (Assistant, Web Research, API Keys, per-key page), Usage & Cost, Food Bank (Shelf, Food Icons), Health & Connections (Apple Health with Preview guard, Sync & repair, Open Food Facts, Turso), Data & Backup, Privacy & Safety, About.
- Backup export/import uses `SettingsHubBackupSettings`, whose AppStorage keys and defaults mirror `SettingsView`; keep the two in step until the production form is retired. Saved prompts and custom instructions are optional backup fields: an older backup without them leaves current values untouched.
- Assistant page → Instructions & prompts: `SettingsHubAssistantInstructionsPage` (switch, editor, Start from Default, Clear, Restore Default, read-only real default, list of context the app still supplies) and `AssistantSavedPromptsManager`.

### SettingsView (`Views/Settings/SettingsView.swift`, Release)
- **Data exports**: spreadsheet CSV via `NutritionStore.exportCSV()`, restore-grade JSON backup via `NutritionStore.exportBackup(...)`, and redacted Turso diagnostics CSV via `TursoMirrorService.exportDiagnosticCSV()`
- **AI logs**: export flushes the bounded delivery outbox and reads scan, AI Search, icon-generation, Assistant, and research diagnostics from Turso's 14-day append-only event table; empty/missing-configuration state shows a "No AI logs" alert
- **Assistant web research**: separate Model Provider/Tavily/Parallel picker. Tavily exposes Keychain-backed save/remove, fast/balanced/deep depth, a zero-search `/usage` connection test, and key-management link. Parallel exposes its own Keychain key, Turbo/Basic/Advanced mode, and an explicitly billed Turbo Test Search because no free credential-health endpoint is documented.
- **Gemini usage**: shows estimated token cost, request counts, input/output/thinking tokens, grounded AI Search prompt count, last estimate, and a reset action backed by `GeminiCostAccumulator`
- **Apple Health**: shows pending HealthKit sync count and a "Sync Missing Nutrition to Apple Health" backfill action for unsynced/stale `NutritionEntry` rows

### ChatView (`Views/Chat/ChatView.swift`)
- Observes the active thread through a message-level `@Query`; do not derive the transcript only from the thread relationship because CloudKit relationship merges can lag direct message insertion.
- Button and keyboard sends share synchronous `ChatService.submit(...)`, which makes the user bubble and queued activity visible in the same UI frame.
- The live glass run card shows persisted phase, elapsed time, real reasoning summaries, grouped tools, Stop, Retry, and suspended Continue. It never displays fabricated chain-of-thought, percentages, or synthetic progress.
- The context panel shows a frozen next-request estimate while streaming, selected cap, output/tool reserves, provider-reported input/cached input, and compaction/pruning/cache-reconciliation notes.
- Completed-run disclosures expose rounds, TTFT, tool duration, usage/cost, retries, and request IDs. Other tabs show a compact global Assistant banner; the Assistant tab and originating conversation retain an active marker.
- **Saved prompts (Preview/Debug, `AssistantSavedPromptsFeature`)**: the motion composer's field is `AssistantComposerTextView`, a `UITextView` bridge, because SwiftUI `TextField` exposes neither the edit menu nor UTF-16 selection. Its delegate `textView(_:editMenuForTextInRanges:suggestedActions:)` (iOS 26; the single-range variant is deprecated) prepends **Save as Prompt** for a non-blank selection. VoiceOver gets "Save Selection/Message as Prompt" custom actions. Focus is a plain `Binding<Bool>` (`ChatView.inputFocused`); Release's `TextField` mirrors it through `legacyInputFocused`. Never overwrite the view's text while `markedTextRange` is set.
- `AssistantSavedPromptsBar` sits directly above the composer, newest first. Chips use `Menu(primaryAction:)` (tap fills the draft, hold opens Use/Edit/Rename/Icon/Move Earlier/Move Later/Manage/Delete) with matching accessibility actions; `contextMenu` does not present in a horizontal glass scroller. Filling inserts at the caret through `AssistantComposerTextController` (joins UIKit undo) and never replaces typed text or sends. The bar hides in compact-height while the keyboard is up.
- Built-in starters come from `AssistantStarterPrompt.defaults`; holding one offers Save as Prompt or Hide Suggestions. Scan suggestion trays are unchanged. `AssistantSavedPromptsManager` (sheet from the bar, Settings → Assistant → Saved prompts) reorders, deletes, edits, and toggles the starters.
- The resting composer has a 12 pt bottom gap above the tab bar and 4 pt above the keyboard (`AssistantMotionComposerMetrics.restingBottomGap/keyboardBottomGap`), driven by keyboard will-show/hide notifications. The transcript's bottom safe-area bar measures the whole stack, so scroll clearance follows.

### Shared Components
| Component | File | Purpose |
|-----------|------|---------|
| `MacroRingView` | `Views/Shared/MacroRingView.swift` | Circular progress, orange if over goal |
| `MacroSummaryBar` | `Views/DailyLog/MacroSummaryBar.swift` | Glass card with calorie headline + 3 rings |
| `EntryRowView` | `Views/DailyLog/EntryRowView.swift` | List cell with swipe-to-delete |
| `MealSectionView` | `Views/DailyLog/MealSectionView.swift` | Collapsible per-MealType section |
| `CameraPreviewView` | `Views/Scan/CameraPreviewView.swift` | UIViewRepresentable for AVCaptureVideoPreviewLayer |
| `ScanLightboxReview` | `Views/Scan/ScanLightboxReview.swift` | Photo post-capture review: hero pager, angle strip, context, Ask Assistant |
| `ScanLightboxMotion` | `Views/Scan/ScanLightboxMotion.swift` | Pure Lightbox metrics, capture flight, camera reveal, rules, Debug demo gate |
| `AssistantMomentumLanding` | `Views/Chat/AssistantMomentumLanding.swift` | Analytic springs + measured-launch momentum landing for scan → composer flights |
| `GoalsEditorView` | `Views/Settings/GoalsEditorView.swift` | 4 goal inputs with derived calorie sanity check |

### First Log onboarding and Food Bank shelf status

Debug and Preview use First Log at first launch and Settings → About → Show onboarding. Practice entries live only in the view. Completing reviewed targets saves them; skipping targets preserves existing goals. These builds omit Apple Health authorization from this flow. The Debug and Preview app targets support both iPhone and iPad. Release retains its existing onboarding and device family.

SavedFoodRowView renders “(on shelf)” as a secondary text run after the food name. The macro summary stays at the trailing edge. Shelf status never changes the stored name.

In Preview and Debug, onboarding and Settings configure the same Assistant provider. Food and label photos are staged for sending in Assistant. Calculator OCR, nutrition lookup, and text emojis reuse the Assistant model adapters and Keychain credential. Generated Food Bank images have an independent image backend. Release retains its existing scan flow.

The Assistant message context menu renders a separate preview of the bubble. Its root supplies the transcript’s ChatService explicitly so photo thumbnail and viewer dependencies resolve when UIKit measures the detached preview.

The What’s New sheet defaults to the 1.6 tab and keeps a 1.5 recap. Both Settings About screens can reopen it (hub row `settings.hub.about.whats-new`). `WhatsNewContent.highlights(for:environment:isPad:)` is the single, unit-tested list: iPad support appears only on iPad, and the scan handoff, composer, saved prompts and nutrient-goals rows follow their feature gates. The App Store’s longer version-specific copy lives in metadata/releases/1.6/en-US/whats-new.txt.
