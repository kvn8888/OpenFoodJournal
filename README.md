# OpenFoodJournal

OpenFoodJournal is an open-source food journal. Log a meal by hand, look up a barcode, or ask the Assistant to estimate a portion from photos. Track calories, macros, and micronutrients throughout the day. Manual logging, Saved Foods, and barcode lookup work without an AI key.

## Install

| Edition | Who it’s for | How to install |
| --- | --- | --- |
| OpenFoodJournal on the App Store | Everyday use. The public release was 1.5 as of November 30, 2026. | [Download on the App Store](https://apps.apple.com/us/app/openfoodjournal/id6761086648) |
| OpenFoodJournal public beta | Try 1.6 on iPhone or iPad. This is a beta of the regular app and uses the same journal. | Install TestFlight, then open the [public invitation](https://testflight.apple.com/join/sPW58RJr) on your device. |
| OFJ Preview | Invited internal testers. The 1.6.1 builds install alongside the regular app with a separate journal and private iCloud container. | Accept the **Preview UAT** invitation and select **OFJ Preview** in TestFlight. |

To try Preview with an empty journal, open **Settings → Build Environment → Add sample journal**. Use this option if you want sample meals for testing.

The features and screenshots below describe **1.6**. The app requires iOS 26.2 or later, or iPadOS 26.2 or later for the native iPad layout.

<p>
  <img src="docs/images/assistant-iphone.png" width="198" alt="The iPhone Assistant showing a conversation about a meal">
  <img src="docs/images/journal-ipad.png" width="320" alt="The iPad Journal showing meals beside the day’s nutrition overview">
</p>

## Log your first meal

1. Try **First Log** to practice with a sample food. The practice entry stays out of your journal. You can skip practice and set your daily targets directly.
2. Open **Journal** and tap **+**. Choose **Manual Entry** to enter a food and its nutrition, **Saved Foods** to reuse a serving, or **Scan** to look up a product barcode through Open Food Facts.
3. To use AI, open **Settings** from the Journal toolbar. Under **AI & models**, choose your **Assistant** provider and enter its key. OpenAI is the default for new setups. Other options include Gemini, Anthropic, Azure OpenAI, OpenRouter, and custom OpenAI-compatible endpoints.
4. For a meal or nutrition label, capture up to four photos and tap **Ask Assistant**. Review the photos in your draft, add details such as the portion size, then send. Photo and label analysis use your Assistant provider and require a model that accepts images. Check estimates against the package or portion before approving a journal entry.

## Around the app

- **Journal.** Browse meals by day, see progress against your calorie and nutrient goals, and choose which nutrients appear in the summary rings. In Settings you can override individual daily targets such as sodium and customize Journal gradients and calendar ring colors. On a wide iPad, meals sit beside remaining goals and protein by meal.
- **Saved Foods.** Search by brand and food name in either order, including partial words. Mark foods you have on your Shelf to see suggested portions based on your goals. Define serving conversions, combine ingredients into reusable foods, or build a nutrition calculator for a meal you customize often. Container tracking lets you log an amount from the difference between two scale readings.
- **History.** Use the calendar to revisit a day, or switch to weekly and monthly charts to see patterns in your logged nutrients. Wide iPad windows show the calendar beside the chart.
- **Assistant.** Ask about your journal, attach photos or a PDF, and expand the activity line to see which tools ran. The Assistant asks for approval before changing journal entries. Save selected draft text as a reusable prompt, search past chats, or customize instructions in Settings. When iOS grants background time, a Live Activity shows progress after you switch apps.
- **Siri and Shortcuts.** Log a saved food with a spoken portion and confirm the entry. If a meal needs more detail, continue in the Assistant.

## Data and privacy

The journal saves locally with SwiftData and syncs supported records through your private iCloud database when available. Apple Health sync is optional. You can export entries as CSV for a spreadsheet or use a JSON backup to restore data. An optional Turso integration mirrors data to a database you configure.

AI requests go from your device to the provider you choose. Sending a photo to the Assistant shares it with that provider. API keys stay in the device Keychain and are excluded from backups. Barcode lookups use Open Food Facts. Sharing a nutrition-label photo as a public contribution is a separate choice. [Privacy policy](PRIVACY.md)

## For contributors

The app uses SwiftUI, SwiftData, CloudKit, HealthKit, and App Intents. The source for the four main views is under [Views](OpenFoodJournal/Views), with [models](OpenFoodJournal/Models) and [services](OpenFoodJournal/Services) alongside it. The Saved Foods view lives in the historically named `FoodBank` directory.

The `testflight` branch feeds internal OFJ Preview builds. The `app-store` branch promotes tested source into a separately signed production build. Cloud CI compiles and tests with the Xcode version pinned in [release configuration](ci/release-config.json). See the [build and data isolation guide](.agents/skills/openfoodjournal/references/build-safety.md), [release workflow](docs/cloud-release-workflow.md), and [screenshot guide](docs/screenshots.md).

## License

OpenFoodJournal is licensed under the [GNU Affero General Public License v3.0](LICENSE).
