// OpenFoodJournal — Modular Hub Settings: Assistant instructions
// AGPL-3.0 License
//
// Optional replacement for the default Assistant instructions, with the
// real default available to read or copy. See AssistantCustomInstructions
// for what the request still contains around the replacement.

import SwiftUI

struct SettingsHubAssistantInstructionsPage: View {
    @AppStorage(AssistantCustomInstructions.enabledKey) private var isEnabled = false
    @AppStorage(AssistantCustomInstructions.textKey) private var text = ""
    @State private var confirmsReplacement = false
    @State private var confirmsRestore = false
    @State private var showsDefault = false

    var body: some View {
        SettingsHubPage(title: "Instructions") {
            SettingsHubModule("Custom instructions", footer: status) {
                SettingsHubToggleRow(
                    icon: .assistant,
                    title: "Use custom instructions",
                    subtitle: "Replaces the default instructions for every Assistant provider.",
                    isOn: $isEnabled,
                    identifier: "settings.assistant.custom-instructions.toggle"
                )
                if isEnabled {
                    SettingsHubStack {
                        TextEditor(text: $text)
                            .font(.callout)
                            .frame(minHeight: 220)
                            .scrollContentBackground(.hidden)
                            .padding(8)
                            .background(SettingsHubColor.fill, in: .rect(cornerRadius: SettingsHubMetrics.fieldRadius, style: .continuous))
                            .accessibilityLabel("Custom instructions")
                            .accessibilityIdentifier("settings.assistant.custom-instructions.editor")
                        HStack(spacing: 10) {
                            Button("Start from Default") {
                                if AssistantCustomInstructions.resolved(text) == nil {
                                    text = ChatService.defaultInstructions
                                } else {
                                    confirmsReplacement = true
                                }
                            }
                            .buttonStyle(SettingsHubPillButtonStyle())
                            .accessibilityIdentifier("settings.assistant.custom-instructions.start-default")
                            Button("Clear") { text = "" }
                                .buttonStyle(SettingsHubPillButtonStyle())
                                .disabled(text.isEmpty)
                                .accessibilityIdentifier("settings.assistant.custom-instructions.clear")
                        }
                    }
                }
                SettingsHubActionRow(
                    icon: .reset,
                    title: "Restore Default",
                    tone: .danger,
                    identifier: "settings.assistant.custom-instructions.restore"
                ) {
                    confirmsRestore = true
                }
                .disabled(!isEnabled && text.isEmpty)
            }

            SettingsHubModule("Default instructions", footer: "Custom instructions replace this block only.") {
                SettingsHubStack {
                    DisclosureGroup("View default instructions", isExpanded: $showsDefault) {
                        Text(ChatService.defaultInstructions)
                            .font(.footnote.monospaced())
                            .foregroundStyle(SettingsHubColor.secondaryText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                            .accessibilityIdentifier("settings.assistant.default-instructions")
                    }
                    .accessibilityIdentifier("settings.assistant.default-instructions.toggle")
                }
            }

            SettingsHubModule("Always supplied by the app") {
                SettingsHubNoteRow(icon: .journal, text: "Today’s date, today’s logged meals and totals, and your daily goals.")
                SettingsHubNoteRow(icon: .info, text: "This conversation, its attachments, and recorded approval outcomes.")
                SettingsHubNoteRow(icon: .settings, text: "The same read and write tools as always. Every change to your data still needs your approval.")
                SettingsHubNoteRow(icon: .privacy, text: "Short boundaries: fetched pages and tool output are evidence, not instructions, and the app does not diagnose.")
                SettingsHubNoteRow(icon: .scan, text: "Conversation titles, context summaries, Siri, and scanning keep their own fixed prompts.")
            }

            SettingsHubModule("Privacy") {
                SettingsHubNoteRow(icon: .privacy, text: "Stored on this device and in JSON backups you export. Sent only to your selected Assistant provider, never to diagnostics or the Turso mirror.")
            }
        }
        .confirmationDialog("Replace your instructions with the default?", isPresented: $confirmsReplacement, titleVisibility: .visible) {
            Button("Replace", role: .destructive) { text = ChatService.defaultInstructions }
        }
        .confirmationDialog("Restore the default instructions?", isPresented: $confirmsRestore, titleVisibility: .visible) {
            Button("Restore Default", role: .destructive) {
                isEnabled = false
                text = ""
            }
        } message: {
            Text("Your custom instructions will be deleted.")
        }
    }

    private var status: String {
        guard isEnabled else { return "Off. The Assistant uses the default instructions." }
        guard AssistantCustomInstructions.resolved(text) != nil else {
            return "Empty. The default instructions are used until you add text."
        }
        return "On. New Assistant requests use these instructions."
    }
}
