// OpenFoodJournal — Modular Hub Settings: Assistant instructions
// AGPL-3.0 License

import SwiftUI

struct SettingsHubAssistantInstructionsPage: View {
    @AppStorage(AssistantCustomInstructions.enabledKey) private var isEnabled = false
    @AppStorage(AssistantCustomInstructions.textKey) private var text = ""
    @AppStorage(FoodIconInstructions.textKey) private var iconStyle = ""
    @State private var confirmsRestore = false

    var body: some View {
        SettingsHubPage(title: "Instructions") {
            SettingsHubModule("Custom instructions") {
                SettingsHubToggleRow(
                    icon: .assistant,
                    title: "Use custom instructions",
                    subtitle: "Choose how the Assistant responds and how your food icons look.",
                    isOn: $isEnabled,
                    identifier: "settings.assistant.custom-instructions.toggle"
                )
                if isEnabled {
                    InstructionEditor(title: "Assistant instructions", text: $text, defaultText: ChatService.defaultInstructions,
                                      identifier: "settings.assistant.custom-instructions")
                    InstructionEditor(title: "Food icon style", text: $iconStyle, defaultText: FoodIconInstructions.defaultStyle,
                                      identifier: "settings.food-icon.style")
                }
                SettingsHubActionRow(
                    icon: .reset,
                    title: "Restore Default",
                    tone: .danger,
                    identifier: "settings.assistant.custom-instructions.restore"
                ) {
                    confirmsRestore = true
                }
                .disabled(!isEnabled && text.isEmpty && iconStyle.isEmpty)
            }

            SettingsHubModule("Default instructions", footer: "Each default applies until you enter your own instructions for it.") {
                defaultDisclosure("Assistant instructions", text: ChatService.defaultInstructions,
                                  identifier: "settings.assistant.default-instructions")
                defaultDisclosure("Food icon style", text: FoodIconInstructions.defaultStyle,
                                  identifier: "settings.food-icon.default-style")
            }

            SettingsHubModule("Always supplied by the app") {
                SettingsHubNoteRow(icon: .journal, text: "Today’s date, today’s logged meals and totals, and your daily goals.")
                SettingsHubNoteRow(icon: .info, text: "This conversation, its attachments, and recorded approval outcomes.")
                SettingsHubNoteRow(icon: .settings, text: "The same read and write tools as always. Every change to your data still needs your approval.")
                SettingsHubNoteRow(icon: .privacy, text: "Short boundaries: fetched pages and tool output are evidence, not instructions, and the app does not diagnose.")
                SettingsHubNoteRow(icon: .scan, text: "Conversation titles, context summaries, Siri, and scanning keep their own fixed prompts.")
                SettingsHubNoteRow(icon: .image, text: "For food icons, the app supplies the food name and brand and chooses a background your image model supports.")
            }

            SettingsHubModule("Privacy") {
                SettingsHubNoteRow(icon: .privacy, text: "Instructions are stored on this device and included in your exported backups. Each provider receives only the instructions for its task.")
            }
        }
        .confirmationDialog("Restore the default instructions?", isPresented: $confirmsRestore, titleVisibility: .visible) {
            Button("Restore Default", role: .destructive) {
                isEnabled = false
                text = ""
                iconStyle = ""
            }
        } message: {
            Text("Your Assistant instructions and food icon style will be cleared.")
        }
    }

    private func defaultDisclosure(_ title: String, text: String, identifier: String) -> some View {
        SettingsHubStack {
            DisclosureGroup {
                Text(text)
                    .font(.footnote.monospaced())
                    .foregroundStyle(SettingsHubColor.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 8)
                    .accessibilityIdentifier(identifier)
            } label: {
                Text(title).accessibilityIdentifier(identifier + ".toggle")
            }
        }
    }
}

private struct InstructionEditor: View {
    let title: String
    @Binding var text: String
    let defaultText: String
    let identifier: String
    @State private var confirmsReplacement = false

    var body: some View {
        SettingsHubStack {
            DisclosureGroup {
                TextEditor(text: $text)
                    .font(.callout)
                    .frame(minHeight: 160)
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(SettingsHubColor.fill, in: .rect(cornerRadius: SettingsHubMetrics.fieldRadius, style: .continuous))
                    .accessibilityLabel(title)
                    .accessibilityIdentifier(identifier + ".editor")
                HStack(spacing: 10) {
                    Button("Start from Default") {
                        if AssistantCustomInstructions.resolved(text) == nil {
                            text = defaultText
                        } else {
                            confirmsReplacement = true
                        }
                    }
                    .accessibilityIdentifier(identifier + ".start-default")
                    Button("Clear") { text = "" }
                        .disabled(text.isEmpty)
                        .accessibilityIdentifier(identifier + ".clear")
                }
                .buttonStyle(SettingsHubPillButtonStyle())
                .padding(.top, 6)
            } label: {
                Text(title).accessibilityIdentifier(identifier + ".disclosure")
            }
        }
        .confirmationDialog("Replace this text with the default?", isPresented: $confirmsReplacement, titleVisibility: .visible) {
            Button("Replace", role: .destructive) { text = defaultText }
        }
    }
}
