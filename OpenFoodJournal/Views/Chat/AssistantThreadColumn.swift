// OpenFoodJournal — iPad Assistant thread column (Design A)
// AGPL-3.0 License
//
// On a wide iPad window the spare width beside a readable transcript holds
// the conversation list permanently, replacing the phone's full-screen
// history sidebar. It edits the same SwiftData threads with the same
// ChatService operations (open, new, regenerate title, delete).

import SwiftUI
import SwiftData

struct AssistantThreadColumn: View {
    @Binding var activeThread: ChatThread?
    let currentThreadID: UUID?
    var onMemory: (() -> Void)? = nil
    let onNewThread: () -> Void

    @Environment(ChatService.self) private var chatService
    @Query(sort: \ChatThread.updatedAt, order: .reverse) private var threads: [ChatThread]
    @State private var filter = ""
    @State private var pendingDelete: ChatThread?

    private var visibleThreads: [ChatThread] {
        let used = threads.filter { !($0.messages ?? []).isEmpty || $0.id == currentThreadID }
        let query = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return used }
        return used.filter { $0.displayTitle.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Chats")
                    .font(.title2.weight(.bold))
                Spacer()
                Button(action: onNewThread) {
                    Label("New Conversation", systemImage: "square.and.pencil")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .frame(width: OFJLayout.minimumHitTarget, height: OFJLayout.minimumHitTarget)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(chatService.isStreaming)
                .accessibilityIdentifier("assistant.column.new")
            }
            .padding(.horizontal, OFJSpace.s16)
            .padding(.top, OFJSpace.s8)

            HStack(spacing: OFJSpace.s6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search chats", text: $filter)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
            }
            .padding(.horizontal, OFJSpace.s12)
            .frame(height: 38)
            .background(Color.primary.opacity(0.06), in: .rect(cornerRadius: OFJRadius.control))
            .padding(.horizontal, OFJSpace.s16)
            .padding(.vertical, OFJSpace.s8)

            if let onMemory, filter.isEmpty {
                AssistantMemoryRow(action: onMemory).padding(.horizontal, OFJSpace.s8)
            }

            if visibleThreads.isEmpty {
                ContentUnavailableView {
                    Label(filter.isEmpty ? "No Conversations" : "No Matches", systemImage: "bubble.left.and.bubble.right")
                } description: {
                    Text(filter.isEmpty ? "Past conversations with the Assistant appear here." : "Try a different title.")
                }
                .frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: OFJSpace.s2) {
                        ForEach(visibleThreads) { thread in
                            row(thread)
                        }
                    }
                    .padding(.horizontal, OFJSpace.s8)
                    .padding(.bottom, OFJSpace.s16)
                }
            }
        }
        .background(Color(.secondarySystemBackground).opacity(0.55).ignoresSafeArea())
        .confirmationDialog(
            "Delete this conversation?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible,
            presenting: pendingDelete
        ) { thread in
            Button("Delete Conversation", role: .destructive) {
                if activeThread == thread { activeThread = nil }
                chatService.deleteConversation(thread)
                pendingDelete = nil
            }
        } message: { _ in
            Text("Its messages and attachments are removed from this device and iCloud.")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversations")
        .accessibilityIdentifier("assistant.column")
    }

    private func row(_ thread: ChatThread) -> some View {
        let isSelected = thread.id == currentThreadID
        return Button {
            activeThread = thread
        } label: {
            HStack(spacing: OFJSpace.s8) {
                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                    Text(thread.displayTitle)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .lineLimit(1)
                    Text(thread.updatedAt.formatted(.relative(presentation: .named)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: OFJSpace.s4)
                if chatService.activeThreadID == thread.id {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Assistant active")
                }
            }
            .padding(.horizontal, OFJSpace.s12)
            .padding(.vertical, OFJSpace.s9)
            .frame(maxWidth: .infinity, minHeight: OFJLayout.minimumHitTarget, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: OFJRadius.control, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("assistant.column.thread.\(thread.id.uuidString)")
        .contextMenu {
            Button {
                Task { await chatService.regenerateTitle(in: thread) }
            } label: {
                Label("Regenerate Title", systemImage: "sparkles")
            }
            .disabled(chatService.titleGenerationThreadIDs.contains(thread.id) || (thread.messages ?? []).isEmpty)
            Button(role: .destructive) {
                pendingDelete = thread
            } label: {
                Label("Delete", systemImage: "trash")
            }
            .disabled(chatService.activeThreadID == thread.id)
        }
    }
}
