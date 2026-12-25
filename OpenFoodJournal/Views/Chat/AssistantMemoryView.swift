#if DEBUG || PREVIEW
import SwiftUI
import CloudKit

struct AssistantMemoryView: View {
    let memory: AssistantMemory
    let latest: String
    @Environment(ChatService.self) private var service
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @State private var snapshot: AssistantMemory.Snapshot?
    @State private var draft = AssistantPreference()
    @State private var editing: String?
    @State private var notice = ""
    @State private var working = false
    @State private var operationTask: Task<Void, Never>?
    @State private var confirmSuggestion = false

    var body: some View {
        NavigationStack {
            Form {
                if let snapshot {
                    Section {
                        if !latest.isEmpty {
                            Button("Suggest from my last message", systemImage: "text.bubble") {
                                confirmSuggestion = true
                            }
                            .confirmationDialog("Share this message and existing topics with \(service.providerDisplayName)?",
                                                isPresented: $confirmSuggestion, titleVisibility: .visible) {
                                Button("Suggest preference") {
                                    perform {
                                        guard let current = service.memory else { throw AssistantMemory.Failure.unavailable }
                                        try await current.validate(snapshot)
                                        let suggestion = try await service.proposePreference(
                                            from: latest, topics: snapshot.rules.map(\.topic))
                                        try await current.validate(snapshot)
                                        draft = suggestion
                                        editing = nil
                                    }
                                }
                            } message: {
                                Text(latest + "\n\nThis request may incur provider charges. Nothing is remembered until you save.")
                            }
                        }
                        TextField("Topic", text: $draft.topic)
                        TextField("What should I remember?", text: $draft.preference, axis: .vertical)
                            .accessibilityIdentifier("memory.preference")
                        TextField("Matching words, or blank for all chats", text: $draft.keywords)
                        Button(snapshot.rules.contains { $0.id == draft.id } ? "Replace preference" : "Remember") {
                            perform {
                                self.snapshot = try await memory.change(snapshot, removing: editing, saving: draft)
                                clear()
                            }
                        }.disabled(!draft.valid)
                    } footer: {
                        Text("Preferences stay on this device for your iCloud account and \(service.providerDisplayName). Regular chats send matching rules to that provider. Temporary chats never use them. Tap a rule to edit or swipe to forget.")
                    }
                    if !snapshot.rules.isEmpty {
                        Section("Remembered") {
                            ForEach(snapshot.rules) { rule in
                                Button {
                                    editing = rule.id
                                    draft = rule
                                } label: {
                                    VStack(alignment: .leading, spacing: OFJSpace.s8) {
                                        Text(rule.topic).font(.headline)
                                        Text(rule.preference).foregroundStyle(.secondary)
                                    }
                                }.swipeActions {
                                    Button("Forget", role: .destructive) {
                                        perform {
                                            self.snapshot = try await memory.change(snapshot, removing: rule.id)
                                            clear()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if working { ProgressView() }
                if !notice.isEmpty { Text(notice) }
            }
            .disabled(working)
            .navigationTitle("Memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { dismiss() } }
            .task { perform { snapshot = try await memory.read() } }
            .onDisappear { operationTask?.cancel() }
            .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in dismiss() }
            .onChange(of: scene) { _, phase in if phase == .background { dismiss() } }
        }
    }

    private func clear() {
        draft = AssistantPreference()
        editing = nil
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        notice = ""
        operationTask = Task {
            defer { working = false }
            do { try await operation() }
            catch AssistantMemory.Failure.changed {
                snapshot = nil
                clear()
                notice = "Account or preferences changed. Reopen Memory."
            }
            catch AssistantMemory.Failure.invalid { notice = "Enter a shorter, explicit preference. Up to 30 can be saved." }
            catch { notice = "Couldn't complete this action. Check your account and reopen Memory." }
        }
    }
}
#endif
