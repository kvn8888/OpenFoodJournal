// Preset-first appearance, with the existing advanced editor one tap away.
import SwiftUI

struct JournalBackgroundPresetsPage: View {
    @AppStorage(JournalPalette.storageKey) private var data = Data()
    @State private var pendingPreset: JournalGradientPreset?

    private var palette: JournalPalette { JournalPalette.read(data) }

    var body: some View {
        SettingsHubPage(title: "Background gradient") {
            SettingsHubModule("Presets", footer: "Colors are visual preferences only. They do not indicate whether intake is healthy or adequate. Presets apply to Journal, History and Nutrition backgrounds; calendar ring colors stay as they are.") {
                ForEach(JournalGradientPreset.allCases) { preset in
                    presetRow(preset)
                }
                if JournalGradientPreset.selected(in: palette) == nil {
                    SettingsHubNoteRow(icon: .appearance, text: "Your custom gradient is selected.")
                        .accessibilityIdentifier("settings.gradient.custom")
                }
            }
            SettingsHubModule {
                NavigationLink {
                    JournalBackgroundEditor()
                } label: {
                    HStack {
                        SettingsHubRowLabel(icon: .appearance, title: "Advanced customization", subtitle: "Colors, calendar rings and strength")
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(SettingsHubColor.tertiaryText)
                    }
                    .settingsHubRowFrame()
                }
                .buttonStyle(SettingsHubRowButtonStyle())
                .accessibilityIdentifier("settings.gradient.advanced")
            }
        }
        .confirmationDialog(
            "Replace custom gradient colors?",
            isPresented: Binding(get: { pendingPreset != nil }, set: { if !$0 { pendingPreset = nil } }),
            titleVisibility: .visible,
            presenting: pendingPreset
        ) { preset in
            Button("Use \(preset.title)") {
                apply(preset)
                pendingPreset = nil
            }
            Button("Cancel", role: .cancel) { pendingPreset = nil }
        } message: { _ in
            Text("This replaces the custom background colors. Calendar rings and nonzero strength stay unchanged.")
        }
    }

    private func presetRow(_ preset: JournalGradientPreset) -> some View {
        let selected = JournalGradientPreset.selected(in: palette) == preset
        let preview = preset.applying(to: JournalPalette())
        return Button {
            if preset.replacesCustomGradient(in: palette) {
                pendingPreset = preset
            } else {
                apply(preset)
            }
        } label: {
            HStack(spacing: SettingsHubMetrics.rowSpacing) {
                JournalGradientSwatch(palette: preview)
                    .frame(width: 56, height: 38)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(preset.title)
                        .font(.body)
                        .foregroundStyle(SettingsHubColor.primaryText)
                    Text(preset.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(SettingsHubColor.secondaryText)
                }
                .padding(.vertical, 8)
                Spacer(minLength: 4)
                if selected {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .settingsHubRowFrame()
        }
        .buttonStyle(SettingsHubRowButtonStyle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("settings.gradient.\(preset.rawValue)")
    }

    private func apply(_ preset: JournalGradientPreset) {
        data = preset.applying(to: palette).encoded
    }
}

/// Preview the real background renderer with abstract swatches and no food
/// values, target numbers, or claims about health. Default and Weight Loss show
/// the goal-relative states; uniform presets remain the same across all four.
private struct JournalGradientSwatch: View {
    let palette: JournalPalette

    var body: some View {
        HStack(spacing: 0) {
            ForEach(JournalPalette.State.allCases, id: \.self) { state in
                JournalCalorieBackground(radiusScale: 0.12, state: state)
                    .environment(\.journalPalette, palette)
            }
        }
        .clipShape(.rect(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(SettingsHubColor.hairline, lineWidth: 1)
        }
    }
}
