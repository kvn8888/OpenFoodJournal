// OpenFoodJournal — Assistant saved prompt bar, editor and manager
// AGPL-3.0 License
//
// Saved prompts sit directly above the composer. Tapping one fills the
// editable draft at the caret and never sends. Touch and hold opens edit,
// rename, icon, reorder and delete; VoiceOver gets the same actions.

import SwiftUI

// MARK: - Bar

struct AssistantSavedPromptsBar: View {
    @Environment(AssistantSavedPromptStore.self) private var store
    var allowsManagement = true
    let onUse: (AssistantSavedPrompt) -> Void
    let onEdit: (AssistantSavedPrompt) -> Void
    let onManage: () -> Void

    @State private var renaming: AssistantSavedPrompt?
    @State private var renameText = ""
    @State private var deleting: AssistantSavedPrompt?
    @Namespace private var glassNamespace

    static let suggestedGlyphs = ["🥑", "🍳", "🥗", "🍎", "💪", "📊", "⭐️", "✦"]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                GlassEffectContainer(spacing: 6) {
                    // HStack, not LazyHStack: recycled lazy cells in a
                    // horizontal scroller drop the long-press Menu needs.
                    HStack(spacing: 6) {
                        ForEach(Array(store.prompts.enumerated()), id: \.element.id) { index, prompt in
                            Group {
                                if allowsManagement {
                                    chip(prompt, index: index)
                                } else {
                                    Button { onUse(prompt) } label: { AssistantSavedPromptChipLabel(prompt: prompt) }
                                        .buttonStyle(.plain)
                                        .glassEffect(.regular, in: .capsule)
                                        .accessibilityLabel(prompt.displayLabel)
                                        .accessibilityHint("Fills your message without sending.")
                                        .accessibilityIdentifier("assistant.saved-prompt.\(index)")
                                        .ofjPreservesKeyboardFocus()
                                }
                            }
                            .id(prompt.id)
                        }
                    }
                    .padding(.vertical, 2)
                    .padding(.horizontal, 3)
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            .onChange(of: store.prompts.first?.id) { _, newest in
                guard let newest else { return }
                withAnimation(.smooth(duration: 0.25)) { proxy.scrollTo(newest, anchor: .leading) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Saved prompts")
        .accessibilityIdentifier("assistant.saved-prompts")
        .alert("Rename Prompt", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )) {
            TextField("Label", text: $renameText)
                .accessibilityIdentifier("assistant.saved-prompt.rename-field")
            Button("Save") {
                if let renaming { store.update(renaming.id, title: renameText) }
                renaming = nil
            }
            Button("Use Full Prompt") {
                if let renaming { store.update(renaming.id, title: "") }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Leave empty to show the full prompt.")
        }
        .confirmationDialog(
            "Delete this saved prompt?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible,
            presenting: deleting
        ) { prompt in
            Button("Delete", role: .destructive) { store.delete(prompt.id) }
        } message: { prompt in
            Text(prompt.displayLabel)
        }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: store.prompts.map(\.id))
    }

    private func chip(_ prompt: AssistantSavedPrompt, index: Int) -> some View {
        Menu {
            Button { onUse(prompt) } label: { Label("Use Prompt", systemImage: "text.insert") }
            Button { onEdit(prompt) } label: { Label("Edit Prompt…", systemImage: "pencil") }
            Button { beginRename(prompt) } label: { Label("Rename…", systemImage: "character.cursor.ibeam") }
            iconMenu(prompt)
            Divider()
            Button { store.move(prompt.id, by: -1) } label: { Label("Move Earlier", systemImage: "arrow.left") }
                .disabled(!store.canMove(prompt.id, by: -1))
            Button { store.move(prompt.id, by: 1) } label: { Label("Move Later", systemImage: "arrow.right") }
                .disabled(!store.canMove(prompt.id, by: 1))
            Button(action: onManage) { Label("Manage Prompts…", systemImage: "list.bullet") }
            Divider()
            Button(role: .destructive) { deleting = prompt } label: { Label("Delete", systemImage: "trash") }
        } label: {
            AssistantSavedPromptChipLabel(prompt: prompt)
        } primaryAction: {
            onUse(prompt)
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .glassEffect(.regular, in: .capsule)
        .glassEffectID(prompt.id, in: glassNamespace)
        .accessibilityLabel(prompt.displayLabel)
        .accessibilityHint("Fills your message without sending. Touch and hold for more options.")
        .accessibilityIdentifier("assistant.saved-prompt.\(index)")
        .accessibilityAction(named: "Edit Prompt") { onEdit(prompt) }
        .accessibilityAction(named: "Rename") { beginRename(prompt) }
        .accessibilityAction(named: "Move Earlier") { store.move(prompt.id, by: -1) }
        .accessibilityAction(named: "Move Later") { store.move(prompt.id, by: 1) }
        .accessibilityAction(named: "Delete") { deleting = prompt }
        .ofjPreservesKeyboardFocus()
    }

    private func iconMenu(_ prompt: AssistantSavedPrompt) -> some View {
        Menu {
            Button { store.update(prompt.id, glyph: "") } label: {
                Label("Text Only", systemImage: prompt.glyph.isEmpty ? "checkmark" : "textformat")
            }
            if let initial = AssistantSavedPromptChipLabel.initial(for: prompt) {
                Button { store.update(prompt.id, glyph: initial) } label: { Text("Initial  \(initial)") }
            }
            ForEach(Self.suggestedGlyphs, id: \.self) { glyph in
                Button { store.update(prompt.id, glyph: glyph) } label: {
                    Text(prompt.glyph == glyph ? "\(glyph)  ✓" : glyph)
                }
            }
            Button { onEdit(prompt) } label: { Label("Custom…", systemImage: "face.smiling") }
        } label: {
            Label("Icon", systemImage: "face.smiling")
        }
    }

    private func beginRename(_ prompt: AssistantSavedPrompt) {
        renameText = prompt.title
        renaming = prompt
    }
}

struct AssistantSavedPromptChipLabel: View {
    let prompt: AssistantSavedPrompt
    var maximumWidth: CGFloat = 240

    var body: some View {
        HStack(spacing: 6) {
            if !prompt.glyph.isEmpty {
                Text(prompt.glyph)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            Text(prompt.displayLabel)
                .font(.subheadline)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .frame(maxWidth: maximumWidth)
        .fixedSize(horizontal: true, vertical: false)
        .foregroundStyle(.primary)
        .contentShape(.capsule)
    }

    /// First letter or number of the label, used as a quiet initial glyph.
    static func initial(for prompt: AssistantSavedPrompt) -> String? {
        prompt.displayLabel.first(where: { $0.isLetter || $0.isNumber }).map { String($0).uppercased() }
    }
}

// MARK: - Editor

struct AssistantSavedPromptEditor: View {
    @Environment(AssistantSavedPromptStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let prompt: AssistantSavedPrompt

    @State private var text: String
    @State private var title: String
    @State private var glyph: String

    init(prompt: AssistantSavedPrompt) {
        self.prompt = prompt
        _text = State(initialValue: prompt.text)
        _title = State(initialValue: prompt.title)
        _glyph = State(initialValue: prompt.glyph)
    }

    private var preview: AssistantSavedPrompt {
        var value = prompt
        value.text = text
        value.title = AssistantSavedPrompt.normalizedTitle(title)
        value.glyph = AssistantSavedPrompt.normalizedGlyph(glyph)
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $text)
                        .scrollContentBackground(.hidden)
                        .ofjEditableField()
                        .frame(minHeight: 120)
                        .accessibilityLabel("Prompt text")
                        .accessibilityIdentifier("assistant.saved-prompt.editor.text")
                } header: {
                    Text("Prompt")
                } footer: {
                    Text("Tapping the prompt fills your message with this text. It never sends on its own.")
                }

                Section {
                    TextField("Label", text: $title, prompt: Text(AssistantSavedPrompt.flattened(text)))
                        .ofjEditableField()
                        .accessibilityIdentifier("assistant.saved-prompt.editor.title")
                } header: {
                    Text("Label")
                } footer: {
                    Text("Leave empty to show the full prompt on one line.")
                }

                Section {
                    TextField("Glyph", text: $glyph, prompt: Text("None"))
                        .ofjEditableField()
                        .onChange(of: glyph) { _, value in
                            let normalized = AssistantSavedPrompt.normalizedGlyph(value)
                            if normalized != value { glyph = normalized }
                        }
                        .accessibilityIdentifier("assistant.saved-prompt.editor.glyph")
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            glyphButton("", label: "None")
                            if let initial = AssistantSavedPromptChipLabel.initial(for: preview) {
                                glyphButton(initial, label: initial)
                            }
                            ForEach(AssistantSavedPromptsBar.suggestedGlyphs, id: \.self) { value in
                                glyphButton(value, label: value)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .scrollIndicators(.hidden)
                } header: {
                    Text("Icon")
                } footer: {
                    Text("One emoji, letter, or symbol before the label, or text only.")
                }

                Section("Preview") {
                    AssistantSavedPromptChipLabel(prompt: preview, maximumWidth: 280)
                        .glassEffect(.regular, in: .capsule)
                        .accessibilityElement(children: .combine)
                }
            }
            .navigationTitle("Edit Prompt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        store.update(prompt.id, text: text, title: title, glyph: glyph)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!AssistantSavedPrompt.isSavable(text))
                    .accessibilityIdentifier("assistant.saved-prompt.editor.save")
                }
            }
        }
    }

    private func glyphButton(_ value: String, label: String) -> some View {
        let selected = AssistantSavedPrompt.normalizedGlyph(glyph) == value
        return Button(label) { glyph = value }
            .font(.body)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .background(
                selected ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.10),
                in: .capsule
            )
            .buttonStyle(.plain)
            .accessibilityLabel(value.isEmpty ? "Text only" : "Icon \(label)")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Manager

/// Ordered list of saved prompts plus the built-in starter controls. Pushed
/// from Settings and presented as a sheet from the composer.
struct AssistantSavedPromptsManager: View {
    @Environment(AssistantSavedPromptStore.self) private var store
    @State private var editing: AssistantSavedPrompt?

    var body: some View {
        List {
            Section {
                if store.prompts.isEmpty {
                    Text("No saved prompts yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.prompts) { prompt in
                        Button { editing = prompt } label: { row(prompt) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Edit this prompt")
                    }
                    .onMove { store.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { offsets in
                        for id in offsets.map({ store.prompts[$0].id }) { store.delete(id) }
                    }
                }
            } header: {
                Text("Saved prompts")
            } footer: {
                Text("Select text in the Assistant message field, then choose Save as Prompt. Prompts appear above the message field in this order and stay on this device and in your backups.")
            }

            Section {
                Toggle("Show on new conversations", isOn: Binding(
                    get: { !store.startersHidden },
                    set: { store.startersHidden = !$0 }
                ))
                .accessibilityIdentifier("assistant.starters.visible")
                ForEach(AssistantStarterPrompt.defaults) { starter in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(starter.title)
                            Text(starter.text)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        Spacer(minLength: 8)
                        Button("Save Copy") { store.add(text: starter.text) }
                            .buttonStyle(.borderless)
                            .disabled(store.prompts.contains { $0.text == starter.text })
                    }
                }
            } header: {
                Text("Suggested starters")
            } footer: {
                Text("Photos from a scan still show their own suggestions.")
            }
        }
        .navigationTitle("Saved Prompts")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !store.prompts.isEmpty {
                ToolbarItem(placement: .primaryAction) { EditButton() }
            }
        }
        .sheet(item: $editing) { prompt in
            AssistantSavedPromptEditor(prompt: prompt)
        }
    }

    private func row(_ prompt: AssistantSavedPrompt) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(prompt.glyph.isEmpty ? " " : prompt.glyph)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(prompt.displayLabel)
                    .lineLimit(2)
                if prompt.hasCustomTitle {
                    Text(AssistantSavedPrompt.flattened(prompt.text))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}
