#if DEBUG || PREVIEW
import CloudKit
import SwiftUI

/// What the Assistant remembers. Opens on the list; adding and editing happen
/// in their own sheet so a half-written preference is never lost to an action
/// on another one.
struct AssistantMemoryView: View {
    let memory: AssistantMemory
    let latest: String
    @Environment(ChatService.self) private var service
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @State private var snapshot: AssistantMemory.Snapshot?
    @State private var unavailable = false
    @State private var notice = ""
    @State private var working = false
    @State private var operationTask: Task<Void, Never>?
    @State private var confirmSuggestion = false
    @State private var editor: Editor?

    private struct Editor: Identifiable {
        let id = UUID()
        /// The saved topic being changed, or nil for a new preference.
        let original: String?
        let draft: AssistantPreference
    }

    var body: some View {
        NavigationStack {
            Group {
                if let snapshot {
                    list(snapshot)
                } else if unavailable {
                    ContentUnavailableView {
                        Label("Memory Unavailable", systemImage: "icloud.slash")
                    } description: {
                        Text("Memory is kept separately for each iCloud account. Check that you’re signed in to iCloud, then try again.")
                    } actions: {
                        Button("Try Again", action: load).buttonStyle(.glassProminent)
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("Memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Add Preference", systemImage: "plus") {
                        editor = Editor(original: nil, draft: AssistantPreference())
                    }
                    .disabled(snapshot == nil || working)
                    .accessibilityIdentifier("memory.add")
                }
            }
        }
        .task { load() }
        .onDisappear { operationTask?.cancel() }
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in dismiss() }
        .onChange(of: scene) { _, phase in if phase == .background { dismiss() } }
        .sheet(item: $editor) { editor in
            AssistantPreferenceEditor(original: editor.original, draft: editor.draft) { rule in
                guard let snapshot else { throw AssistantMemory.Failure.unavailable }
                self.snapshot = try await memory.change(snapshot, removing: editor.original, saving: rule)
            } forget: {
                guard let snapshot, let original = editor.original else { return }
                self.snapshot = try await memory.change(snapshot, removing: original)
            }
        }
    }

    private func list(_ snapshot: AssistantMemory.Snapshot) -> some View {
        Form {
            if snapshot.rules.isEmpty {
                ContentUnavailableView {
                    Label("Nothing Remembered Yet", systemImage: "bookmark")
                } description: {
                    Text("Add how you like answers, such as “show grams first”.")
                }
                .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(snapshot.rules) { rule in
                        Button { editor = Editor(original: rule.id, draft: rule) } label: {
                            VStack(alignment: .leading, spacing: OFJSpace.s2) {
                                Text(rule.topic).font(.body.weight(.semibold))
                                Text(rule.preference).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Edits this preference")
                        .swipeActions {
                            Button("Forget", role: .destructive) { forget(rule, in: snapshot) }
                        }
                    }
                } footer: {
                    Text("Kept on this device for your iCloud account. Matching ones are sent to \(service.providerDisplayName) in regular chats, never in temporary chats.")
                }
            }

            if !latest.isEmpty {
                Section {
                    Button { confirmSuggestion = true } label: {
                        HStack {
                            Label("Suggest from my last message", systemImage: "text.bubble")
                            if working { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(working || suggestionTooLong)
                    .confirmationDialog("Share this message with \(service.providerDisplayName)?",
                                        isPresented: $confirmSuggestion, titleVisibility: .visible) {
                        Button("Suggest Preference") { suggest(snapshot) }
                    } message: {
                        Text(latest + "\n\nYour saved topic names are included. This may be billed. Nothing is remembered until you save it.")
                    }
                } footer: {
                    Text(suggestionTooLong
                         ? "Your last message is too long for a suggestion. Add the preference yourself with +."
                         : "Asks \(service.providerDisplayName), which may bill you. Nothing is saved until you say so.")
                }
            }

            if !notice.isEmpty {
                Section { Text(notice).foregroundStyle(.secondary) }
            }
        }
        .animation(.default, value: snapshot.rules)
    }

    private var suggestionTooLong: Bool { latest.count > AssistantMemory.maximumSuggestionLength }

    private func load() {
        unavailable = false
        perform { snapshot = try await memory.read() }
    }

    private func forget(_ rule: AssistantPreference, in snapshot: AssistantMemory.Snapshot) {
        perform { self.snapshot = try await memory.change(snapshot, removing: rule.id) }
    }

    private func suggest(_ snapshot: AssistantMemory.Snapshot) {
        perform {
            guard let current = service.memory else { throw AssistantMemory.Failure.unavailable }
            try await current.validate(snapshot)
            let suggestion = try await service.proposePreference(from: latest, topics: snapshot.rules.map(\.topic))
            try await current.validate(snapshot)
            // A matching topic updates that preference instead of adding a second one.
            let original = snapshot.rules.first { $0.id == suggestion.id }?.id
            editor = Editor(original: original, draft: suggestion)
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        notice = ""
        operationTask = Task {
            defer { working = false }
            do { try await operation() } catch AssistantMemory.Failure.changed {
                snapshot = nil
                unavailable = true
            } catch AssistantMemory.Failure.nothingFound {
                notice = "There’s no lasting preference in that message. You can add one yourself with +."
            } catch {
                if snapshot == nil { unavailable = true } else { notice = "That didn’t work. Nothing was changed. Try again." }
            }
        }
    }
}

private struct AssistantPreferenceEditor: View {
    let original: String?
    let save: (AssistantPreference) async throws -> Void
    let forget: () async throws -> Void

    private enum Field { case topic, preference, keywords }

    @State private var draft: AssistantPreference
    @State private var limited: Bool
    @State private var notice = ""
    @State private var working = false
    @FocusState private var focus: Field?
    @Environment(\.dismiss) private var dismiss

    init(original: String?, draft: AssistantPreference,
         save: @escaping (AssistantPreference) async throws -> Void,
         forget: @escaping () async throws -> Void) {
        self.original = original
        self.save = save
        self.forget = forget
        _draft = State(initialValue: draft)
        _limited = State(initialValue: !draft.keywords.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private var result: AssistantPreference {
        var value = draft
        if !limited { value.keywords = "" }
        return value
    }

    private var canSave: Bool {
        result.valid && !working && (!limited || !AssistantPreference.words(draft.keywords).isEmpty)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Topic") {
                    TextField("Topic", text: $draft.topic, prompt: Text("Recipe style"))
                        .ofjEditableField()
                        .focused($focus, equals: .topic)
                        .submitLabel(.next)
                        .onSubmit { focus = .preference }
                        .accessibilityIdentifier("memory.topic")
                }
                Section {
                    TextField("What should I remember?", text: $draft.preference,
                              prompt: Text("Put substitutions first"), axis: .vertical)
                        .lineLimit(3...6)
                        .ofjEditableField()
                        .focused($focus, equals: .preference)
                        .accessibilityIdentifier("memory.preference")
                } header: {
                    Text("What should I remember?")
                } footer: {
                    if draft.preference.count > 200 { Text("\(draft.preference.count) of 240 characters") }
                }
                Section {
                    Picker("When to use it", selection: $limited) {
                        Text("Every chat").tag(false)
                        Text("Certain words").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if limited {
                        TextField("Words", text: $draft.keywords, prompt: Text("recipe, cook, dinner"))
                            .ofjEditableField()
                            .focused($focus, equals: .keywords)
                            .accessibilityIdentifier("memory.keywords")
                    }
                } header: {
                    Text("When to use it")
                } footer: {
                    if limited { Text("Used only when your message contains one of these words.") }
                }
                if !notice.isEmpty { Text(notice).foregroundStyle(.secondary) }
                if original != nil {
                    Section { Button("Forget This Preference", role: .destructive) { run(forget) } }
                }
            }
            .disabled(working)
            .navigationTitle(original == nil ? "New Preference" : "Edit Preference")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { run { try await save(result) } }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focus = nil }
                }
            }
            .onAppear { if original == nil, draft.topic.isEmpty { focus = .topic } }
        }
        .interactiveDismissDisabled(working)
    }

    private func run(_ operation: @escaping () async throws -> Void) {
        guard !working else { return }
        working = true
        notice = ""
        Task {
            defer { working = false }
            do {
                try await operation()
                dismiss()
            } catch AssistantMemory.Failure.invalid {
                notice = "Another preference may already use this topic, or 30 are already saved. Change the topic or forget one first."
            } catch AssistantMemory.Failure.changed {
                notice = "Your preferences or iCloud account changed. Copy your text, then close and reopen Memory."
            } catch {
                notice = "Couldn’t save. Your text is still here. Try again."
            }
        }
    }
}
#endif
