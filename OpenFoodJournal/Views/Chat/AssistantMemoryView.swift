#if DEBUG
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

    var body: some View {
        NavigationStack {
            Form {
                if let snapshot {
                    Section {
                        if !latest.isEmpty {
                            Button("Suggest from my last message", systemImage: "text.bubble") {
                                perform {
                                    draft = try await service.proposePreference(
                                        from: latest, topics: snapshot.rules.map(\.topic))
                                    editing = nil
                                }
                            }
                        }
                        TextField("Topic", text: $draft.topic)
                        TextField("What should I remember?", text: $draft.preference, axis: .vertical)
                        TextField("Matching words, or blank for all chats", text: $draft.keywords)
                        Button(snapshot.rules.contains { $0.id == draft.id } ? "Replace preference" : "Remember") {
                            perform {
                                self.snapshot = try await memory.change(snapshot, removing: editing, saving: draft)
                                clear()
                            }
                        }.disabled(!draft.valid)
                    } footer: {
                        Text("Suggest shares your last message and topics with your provider. Saved rules stay on this device for your iCloud account. Only regular chats share matching rules.")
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
        Task {
            defer { working = false }
            do { try await operation() }
            catch AssistantMemory.Failure.invalid { notice = "Enter a shorter, explicit preference. Up to 30 can be saved." }
            catch { notice = "Couldn't complete this action. Check your account and reopen Memory." }
        }
    }
}
#endif
