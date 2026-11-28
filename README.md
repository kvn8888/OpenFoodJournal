# OpenFoodJournal

A privacy-first iOS food journal with AI-powered nutrition scanning, an integrated nutrition assistant, and Siri AI App Skills. Point your camera at a nutrition label, a barcode, or a plate of food, or manage your journal and Food Bank through Siri with minimal manual entry.

Built with SwiftUI, SwiftData, App Intents, Siri AI App Skills, and Liquid Glass for iOS 27.3+.

---

## Features

### Siri AI App Skills and App Intents
- **Bundled Siri AI App Skills (`Skills.skillsbundle`)**: Ships four structured workflow skills that guide Siri across multi-step food journal tasks without inventing nutrition or skipping confirmation:
  - `log-food`: Log saved Food Bank items, freeform spoken meals, or known label nutrition with brand clarification and portion checks.
  - `compare-saved-foods`: Search and compare saved foods or brands across matching units, composite ingredients, and calculator options.
  - `correct-journal-entry`: Locate a previously logged entry to update its portion, nutrition, meal, or date, or remove an accidental entry.
  - `manage-food-bank`: Save logged portions to the Food Bank, create or edit saved foods, manage Shelf and Archive state, or delete templates.
- **Authenticated Siri tool surface**: Exposes 19 read and write App Intents alongside App Shortcuts (`LogFoodBankItemIntent`, `LogFoodWithSiriIntent`, `OpenAssistantFoodLogIntent`):
  - **Read intents**: Find saved foods, read saved food nutrition and serving details, read journal entries and daily summaries, inspect nutrition goals, view tracked containers, search and read Assistant conversations, read nutrition settings, and read Apple Health active energy.
  - **Write intents**: Log food with known nutrition, edit or delete journal entries, create, edit, or delete saved foods, save journal entries to the Food Bank, and edit nutrition goals.
- **Safety and consistency**: All Siri tools require device authentication, prompt for confirmation on writes, and commit idempotently through the same SwiftData and Apple Health pipeline as the app.

### AI-Powered Scanning and Barcode Lookup
- **Nutrition label scan**: Capture up to 4 angles of a product label to extract macros, serving details, and micronutrients.
- **Food photo recognition**: Capture up to 4 angles of a meal with an optional text prompt to estimate calories, macros, and common micronutrients in Lite or Pro mode.
- **Camera controls**: Opens directly to the live preview with 0.5x, 1x, and 2x zoom controls, torch and photo library buttons, exact visible-frame cropping, and redo support without recapturing photos.
- **Barcode scanning**: Detects barcodes on-device with Vision and looks up product nutrition via the Open Food Facts API.
- **Multi-provider BYOK scanning**: Connects directly from your device to Google Gemini (with streamed thinking summaries), OpenRouter (with editable model slugs and optional Google Vertex routing), or any OpenAI-compatible endpoint.
- **Review before logging**: Every scan or barcode result opens in an editable review card before saving to your journal, or directly to your Food Bank and Container Tracker.

### AI Nutrition Assistant
- **Persistent synced conversations**: Chat over your nutrition data in CloudKit-synced threads with streaming responses and an activity banner when switching tabs.
- **Bring your own model**: Supports Google Gemini, OpenRouter, Azure OpenAI, OpenAI, Anthropic, Meta Muse Spark, or any OpenAI-compatible endpoint (such as LiteLLM or self-hosted vLLM).
- **Independent web research**: Pair any conversation model with model-native search, Tavily, Parallel, or Exa, plus direct URL fetching and saved conversation source artifacts.
- **Tool-assisted actions**: Query daily summaries, entries, goals, saved foods, nutrition calculators, and Apple Health active energy; create or update journal entries, foods, goals, and calculators with confirmation and idempotency safeguards.
- **Attachments, context, and background recovery**: Attach images or PDFs, choose a context budget (`Efficient`, `Balanced`, or `Maximum`), rely on automatic context compaction that preserves original thread history, resume cleanly across backgrounding, and inspect per-response tokens, cost, and request details from the Response Info sheet.

### Daily Journal
- **Weekly calendar strip**: Horizontally scrollable 52-week strip with momentum snapping, adaptive calorie progress rings, and a subtle selected-day calorie gradient.
- **Macro summary bar**: Daily calorie total, macro progress rings, and configurable nutrient ring slots (long-press to customize).
- **Meal sections and schedule**: Breakfast, lunch, dinner, and snack sections with configurable local-time meal windows in Settings. Swipe to edit, delete, or save any logged entry to the Food Bank.
- **Food imagery**: Optionally display Food Bank icons alongside logged journal entries.
- **Radial action menu**: Bottom-center Liquid Glass menu (tap or press-and-drag) fanning out into Scan, Manual Entry, Containers, and Food Bank shortcuts.

### Food Bank
- **Personal food library**: Save scanned, searched, or manually entered foods for reuse, with search, sorting (including Last Used, Alphabetical, and Brand Name), brand filters, and bulk brand consolidation (`Manage Brands`).
- **Open Food Facts search**: Search the Open Food Facts database directly from the Food Bank `+` menu, with zero-nutrition placeholder entries filtered out automatically.
- **Shelf Recommendations ("Good Fits")**: Mark foods you currently have on hand. Once your daily calories reach a configurable threshold, an on-device deterministic engine suggests portion-sized fits based on your Energy Intent (`Cut`, `Maintain`, `Bulk`, `Custom`), Nutrition Emphasis (`Balanced`, `Protein Focus`, `Fiber Focus`, `Low Sodium`, `Custom`), optional guarded rolling-week context, and optional calorie or sodium hard caps. Runs completely locally without AI or network calls.
- **Composite foods**: Combine saved foods into reusable multi-ingredient portions whose snapshots stay independent from later edits to source foods.
- **Nutrition calculators**: Build restaurant or brand meal calculators with ingredient portions, AI OCR import from screenshots or photos, reusable saved customizations, and snapshot-based journal logging.
- **Generated food icons**: Optionally generate text emojis or circular food icon images (via Gemini or an OpenAI-compatible `/images/generations` endpoint) with on-device Apple Vision foreground masking for transparent icons.
- **Cosmetic archive**: Foods unused for more than 14 days (unless placed on the Shelf) hide from the active list while remaining searchable and accessible from the Archive view.
- **Serving conversions and repeat logging**: Supports mass, volume, and custom per-food serving mappings (such as "1 cup = 244g"), locale-aware numeric entry, and automatic recall of your last-used quantity and unit when re-logging.

### Container Tracking
- **Weight-based tracking**: Track bulk items such as protein tubs or cereal boxes by entering a starting weight and recording the final weight to calculate exact consumption, with the last completed weight prefilled for repeat runs.
- **Immediate tare logging**: Use the `Use Tare` flow to weigh an empty and loaded container and log a gram-based entry immediately without keeping an active container open.
- **Quick restart**: The food picker prioritizes foods by recent container activity, and completed containers can launch a new run directly.

### Micronutrient Tracking, History, and Charts
- **37 tracked micronutrients**: Covers 13 vitamins, 14 minerals, and 10 other nutrients (fiber, total and added sugars, saturated/mono/polyunsaturated/trans fats, cholesterol, water, and caffeine) with FDA Daily Value targets.
- **Calendar and trend views**: Month calendar grid with color-coded progress indicators, plus Week and Month macro bar charts with recorded-day averages and visible coverage.
- **Drill-downs and pinned nutrients**: Browse an alphabetical strip of tracked micronutrients (long-press to pin favorites), tap any day for full breakdowns, or inspect all nutrients contributed by a specific food.

### Health, Sync, Privacy, and Data
- **Apple HealthKit**: Opt-in idempotent sync for calories, macros, and 35 dietary micronutrients using deterministic sample identifiers so edits replace OpenFoodJournal-owned samples instead of creating duplicates. Includes automatic reconciliation on launch/foreground, incremental sync and repair tools in Settings, and active energy burned read support.
- **iCloud sync**: Local-first SwiftData storage with automatic CloudKit private database sync across your Apple devices.
- **Optional Turso integration**: Push a debuggable SQL mirror of local/iCloud data and append 14-day redacted AI diagnostics to your own Turso database over SQL-over-HTTP. SwiftData and CloudKit remain the sole source of truth.
- **Exports and backups**: Export spreadsheet-friendly CSV files, create and restore versioned JSON backups (idempotent by UUID, excluding API keys and HealthKit state), or export 14 days of redacted AI diagnostic CSV telemetry from Turso.
- **Appearance and cost tracking**: Choose from Blue, Harvest Orange, Leaf Green, or Berry Purple themes, and track local running estimates of token usage and cost in Settings.
- **Sources and disclaimers**: Includes FDA 21 CFR 101.9 Daily Value citations, Atwater system references, inline AI estimation notices, and a "Not Medical Advice" disclaimer. See [PRIVACY.md](PRIVACY.md) for full data handling details.

---

## Architecture

```text
+-------------------------------------------------------------------+
|  iOS App (SwiftUI + SwiftData + App Intents + Liquid Glass)       |
|                                                                   |
|  MacrosApp (OpenFoodJournalApp.swift)                             |
|    |- NutritionStore (CRUD, journal/HealthKit sync, backup/CSV)   |
|    |- ScanService (camera/OCR/icons -> Gemini/OpenRouter/Custom)  |
|    |- ChatService (provider-neutral Assistant agent + tools)      |
|    |- SiriFoodLoggingService + SiriJournalData (App Intents +     |
|    |    Skills.skillsbundle workflows)                            |
|    |- OpenFoodFactsService (product search + barcode lookup)      |
|    |- ShelfRecommendationEngine (local deterministic scorer)      |
|    |- HealthKitService (idempotent Apple Health read/write)       |
|    |- TursoMirrorService (optional SQL mirror + redacted logs)    |
|    |- RuntimeModelCatalog (models.dev metadata cache + fallback)  |
|    |- KeychainService (API keys + optional Turso credentials)     |
|    `- UserGoals / MealTimeSettings (@Observable + @AppStorage)    |
|                                                                   |
|  ContentView (4-tab TabView)                                      |
|    |- Journal   -> DailyLogView (pushes SettingsView in toolbar)  |
|    |- Food Bank -> FoodBankView                                   |
|    |- History   -> HistoryView                                    |
|    `- Assistant -> ChatView                                       |
+----------------+-----------------------+--------------------------+
                 |                       |
   Direct HTTPS (BYOK / public APIs)     | CloudKit (automatic)
                 v                       v
+-------------------------------+  +----------------------------+
| AI & Research Providers       |  | iCloud Private Database    |
| (Gemini, OpenRouter, OpenAI,  |  | (SwiftData sync across     |
|  Azure, Anthropic, Muse Spark,|  |  your Apple devices)       |
|  OpenAI-compatible, Tavily,   |  +----------------------------+
|  Parallel, Exa, OFF,          |
|  models.dev, optional Turso)  |
+-------------------------------+
```

- **Local-first**: SwiftData writes happen immediately for responsive UI, and CloudKit syncs your private database across devices automatically. Debug builds use a separate development CloudKit container (`iCloud.k3vnc.OpenFoodJournal.dev`) so local testing stays isolated from production data.
- **No backend proxy**: The app communicates directly from the device to the AI, research, and database services you choose. API keys and optional Turso credentials stay in the iOS Keychain and are never included in backups or diagnostics.
- **Environment injection**: All services are initialized in `MacrosApp` and injected via SwiftUI `@Environment` rather than global singletons.

---

## Data Models

| Model | Purpose |
|-------|---------|
| `DailyLog` | One record per calendar day (midnight-normalized). Owns `NutritionEntry` rows via cascade delete. |
| `NutritionEntry` | Logged food item with macros, dynamic micronutrients, serving info/mappings, optional calculator summary, and Apple Health sync metadata. |
| `SavedFood` | Reusable Food Bank item supporting single foods, composite foods, nutrition calculators, saved customizations, Shelf membership, icons, last-used tracking, and archive state. |
| `TrackedContainer` | Weight-based container tracker that snapshots food nutrition at creation and derives consumption from weight deltas. |
| `Preferences` | Synced singleton storing configurable macro-bar nutrient ring slots and Shelf recommendation policies. |
| `ChatThread`, `ChatMessage`, `ChatAttachment`, `ChatContextCheckpoint`, `ChatSourceArtifact`, `ChatAgentRun` | CloudKit-safe Assistant conversation history, uploads, durable web/file sources, compaction checkpoints, and run-recovery state. |
| `AIDiagnosticEvent` | Redacted telemetry payload written to optional Turso diagnostics (prompts, answers, journal/HealthKit values, sources, attachments, and keys are omitted). |
| `GeminiCostAccumulator` | Local running estimate of token counts and USD cost shown in Settings. |
| `UserGoals` / `MealTimeSettings` | Daily macro targets and local-time meal boundaries persisted via `@AppStorage`. |

---

## Tech Stack

| Layer | Technology |
|-------|------------|
| Platform | iOS 27.3+ (iPhone), zero third-party SPM dependencies |
| UI | SwiftUI + Liquid Glass |
| Persistence | SwiftData (`@Model`) |
| State | `@Observable` + `@Environment` |
| Sync | CloudKit (iCloud Private Database), optional push-only Turso SQL-over-HTTP mirror |
| System Integration | App Intents, Siri AI App Skills (`Skills.skillsbundle`), Apple HealthKit |
| Scanning & OCR | AVFoundation, Vision, Google Gemini / OpenRouter / OpenAI-compatible APIs, Open Food Facts REST API |
| Assistant & Research | Gemini, OpenRouter, Azure OpenAI, OpenAI, Anthropic, Meta Muse Spark, OpenAI-compatible endpoints; native, Tavily, Parallel, or Exa search |
| Model Metadata | Runtime `models.dev` cache with bundled offline fallback |
| Security | iOS Keychain (Security framework) |

---

## Getting Started

### Prerequisites

- **Xcode 27.2+** on macOS (targeting iOS 27.3+)
- Optional **AI provider API key** for scanning, Assistant, or Siri fallback features (for example, a Google Gemini key from [aistudio.google.com](https://aistudio.google.com/apikey), OpenRouter, OpenAI, Anthropic, Azure OpenAI, Meta Muse Spark, or a custom OpenAI-compatible server)

### Build and Test

```bash
# Clone the repo
git clone https://github.com/kvn8888/OpenFoodJournal.git
cd OpenFoodJournal

# Compile the iOS app target
xcodebuild -project OpenFoodJournal.xcodeproj \
  -scheme OpenFoodJournal \
  -destination generic/platform=iOS \
  build

# Compile the Siri AI Preview scheme
xcodebuild -project OpenFoodJournal.xcodeproj \
  -scheme OpenFoodJournalSiriAIPreview \
  -destination generic/platform=iOS \
  build

# Build unit tests (or run with a simulator destination)
xcodebuild -project OpenFoodJournal.xcodeproj \
  -scheme OpenFoodJournalUnitTests \
  -destination generic/platform=iOS \
  build-for-testing
```

You can also open `OpenFoodJournal.xcodeproj` in Xcode and run `OpenFoodJournal` or `OpenFoodJournalSiriAIPreview` on an iOS 27.3+ simulator or physical iPhone. Live provider contract tests are opt-in and skipped by default unless explicitly enabled with credentials.

---

## Project Structure

```text
OpenFoodJournal/
├── Intents/               # App Shortcuts, Siri entities, food logging and read/write journal intents
├── Models/                # SwiftData models, settings types, nutrient references, analytics
├── Services/              # Store, Scan, Chat/Assistant, Siri logging/journal data, HealthKit, OFF, Shelf, Turso, Keychain, Catalog
├── Views/
│   ├── Chat/              # Assistant tab, streaming messages, attachments, tool/source views
│   ├── Container/         # Weight-based container tracking and tare logging
│   ├── DailyLog/          # Journal tab: calendar strip, macro bar, meal sections, row imagery
│   ├── FoodBank/          # Saved foods, Shelf Good Fits, composites, calculators, OFF search, archive
│   ├── History/           # Calendar grid, macro charts, pinned micronutrient trends
│   ├── ManualEntry/       # Manual logging and entry editor
│   ├── Onboarding/        # 6-page onboarding flow, radial menu demo, What's New sheet
│   ├── Scan/              # Live camera controls, capture flow, editable scan result card
│   ├── Settings/          # Goals, providers, meal schedule, Shelf, Turso, data/export, disclaimers
│   └── Shared/            # Design system tokens, numeric input, rings, breakdowns, radial menu, mappings
├── Assets.xcassets/       # App icon and visual assets
├── ContentView.swift      # Root 4-tab navigation and active Assistant banner
└── OpenFoodJournalApp.swift

Skills.skillsbundle/       # Siri AI App Skills (log-food, compare-saved-foods, correct-journal-entry, manage-food-bank)
OpenFoodJournalTests/      # Unit, Siri, and provider-contract tests (OpenFoodJournalUnitTests scheme)
OpenFoodJournalUITests/    # UI tests and automated light/dark screenshot capture
DesignPlaygrounds/         # Isolated macOS visual design scratchpad for Journal/History exploration
docs/                      # Architecture notes, release workflow docs, and session retrospectives
```

---

## License

This project is licensed under the [GNU Affero General Public License v3.0 (AGPL-3.0)](LICENSE) with an [App Store Exception](LICENSE_NOTICE.md).
