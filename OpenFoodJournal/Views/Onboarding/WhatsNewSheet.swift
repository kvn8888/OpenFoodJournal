// OpenFoodJournal — What's New Sheet
// Shown once after updating to a new version. Highlights new features
// so users discover what's changed. Dismissed with a single button.
// AGPL-3.0 License

import SwiftUI

/// A scrollable sheet that showcases new features in the current release.
/// Presented once per version using an @AppStorage("lastSeenVersion") flag.
/// Each feature is displayed as a row with an icon, title, and description.
struct WhatsNewSheet: View {
    @Environment(\.dismiss) private var dismiss

    private enum Version: String, CaseIterable {
        case current = "1.6"
        case previous = "1.5"
    }

    @State private var version = Version.current

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Release version", selection: $version) {
                    ForEach(Version.allCases, id: \.self) { version in
                        Text(verbatim: version.rawValue).tag(version)
                    }
                }
                .pickerStyle(.segmented)
                .padding()

                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if version == .current { currentHighlights } else { previousHighlights }
                    }
                    .padding(24)
                }
                .id(version)
            }
            .navigationTitle("What’s New")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var currentHighlights: some View {
        FeatureRow(icon: "waveform.path", color: .teal, title: "Follow the Assistant in the background",
                   description: "Switch apps while the Assistant works. When iOS grants background time, a Live Activity shows its progress. If it pauses, reopen the chat and tap Continue.")
        if UIDevice.current.userInterfaceIdiom == .pad {
            FeatureRow(icon: "ipad", color: .indigo, title: "iPad support!",
                       description: "Turn your iPad to landscape to see meals and remaining goals side by side. In Saved Foods, tap a food to preview what one serving would add.")
        }
        FeatureRow(icon: "magnifyingglass", color: .green, title: "Food Bank is now Saved Foods",
                   description: "Search by brand and food together. Try the words in either order, even in the archive.")
        if AssistantScanHandoffFeature.isEnabled() {
            FeatureRow(icon: "camera", color: .blue, title: "Ask about a meal or label",
                       description: "Review your photos, add another angle, then send them to an Assistant draft. Add a question before you hit Send.")
        }
        if AssistantComposerMotionFeature.isEnabled() {
            FeatureRow(icon: "plus.bubble", color: .blue, title: "New controls in the composer",
                       description: "Tap + for attachments or Fast/Smart to switch modes. Each menu opens from its button. Photos move from the camera into your draft, then into the conversation when you send.")
        }
        if AssistantSavedPromptsFeature.isEnabled() {
            FeatureRow(icon: "text.badge.plus", color: .purple, title: "Keep a prompt you use often",
                       description: "Select text in the composer and choose Save as Prompt. Tap it to use it again, or touch and hold to rename or reorder it.")
        }
        if SettingsHubFeature.isEnabled() {
            FeatureRow(icon: "slider.horizontal.3", color: .orange, title: "Set your own nutrient goals",
                       description: "Open Goals & Meals in Settings to set daily targets for nutrients such as sodium. In Appearance, choose the colors for your Journal and calendar rings.")
        }
        FeatureRow(icon: "waveform", color: .teal, title: "Log a serving with Siri",
                   description: "Tell Siri the saved food and how much you ate. You can continue in the Assistant if Siri can’t find the food.")
    }

    @ViewBuilder private var previousHighlights: some View {
        FeatureRow(icon: "calendar", color: .orange, title: "Journal and History",
                   description: "The Journal gained calorie-aware backgrounds and food photos. History added daily, weekly, and monthly trends with pinned nutrients.")
        FeatureRow(icon: "bubble.left", color: .indigo, title: "Nutrition conversations",
                   description: "The Assistant gained saved conversations, multiple AI providers, web research, and support for photos and PDFs.")
        FeatureRow(icon: "fork.knife", color: .green, title: "Food logging",
                   description: "Shelf suggestions, container tracking, serving conversions, and reusable calculators made it easier to log repeat meals.")
    }
}

// MARK: - Feature Row

/// A single feature highlight row with a colored icon, title, and description.
/// Laid out horizontally: icon circle on the left, text stack on the right.
private struct FeatureRow: View {
    let icon: String       // SF Symbol name
    let color: Color       // Background color for the icon circle
    let title: String      // Feature name (bold)
    let description: String // One-sentence explanation

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            // Colored circle with SF Symbol icon
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.white)
                .frame(width: 48, height: 48)
                .background(color.gradient, in: RoundedRectangle(cornerRadius: 12))

            // Text stack — title above description
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)

                Text(description)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 0)
        }
    }
}

// MARK: - Preview

#Preview {
    WhatsNewSheet()
}
