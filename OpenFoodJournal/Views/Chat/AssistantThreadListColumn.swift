// OpenFoodJournal — Assistant thread list beside the conversation (iPad Design B)
// AGPL-3.0 License
//
// In a wide iPad window the Assistant keeps its threads in a leading column
// and the working conversation beside it. The selected thread expands a row
// of its own actions directly underneath (Rename, Regenerate Title, Delete),
// the way a selected project shows its actions under the title instead of
// hiding them in a long-press menu. Narrower windows keep the established
// swipe-in history sidebar.

import SwiftUI
import SwiftData
import UIKit

struct AssistantThreadListColumn: View {
    let currentThreadID: UUID?
    let canStartNewChat: Bool
    let onSelect: (ChatThread) -> Void
    let onNewChat: () -> Void
    let onDelete: (ChatThread) -> Void

    @Environment(ChatService.self) private var chatService
    @Environment(\.calendar) private var environmentCalendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale
    @Query(sort: \ChatThread.updatedAt, order: .reverse) private var threads: [ChatThread]

    @State private var query = ""
    /// Presentation clock: real time, or the fixture date in screenshot runs.
    @State private var now = AppPresentationDate.now
    @State private var renaming: ChatThread?
    @State private var renameText = ""
    @State private var deleting: ChatThread?

    private var calendar: Calendar {
        AssistantTranscriptDates.calendar(environmentCalendar, timeZone: timeZone)
    }

    /// Empty threads stay hidden until used, except the open one.
    private var visibleThreads: [ChatThread] {
        threads.filter { !($0.messages ?? []).isEmpty || $0.id == currentThreadID }
    }

    private var filteredThreads: [(thread: ChatThread, snippet: String?)] {
        visibleThreads.compactMap { thread in
            let texts = (thread.messages ?? []).filter { $0.role == .user || $0.role == .model }.map(\.text)
            let match = AssistantSidebarSections.match(query: query, title: thread.displayTitle, messages: texts)
            return match.matches ? (thread, match.snippet) : nil
        }
    }

    var body: some View {
        let results = filteredThreads
        let byID = Dictionary(uniqueKeysWithValues: results.map { ($0.thread.id, $0) })
        let sections = AssistantSidebarSections.group(
            results.map { (id: $0.thread.id, updatedAt: $0.thread.updatedAt) }, now: now, calendar: calendar
        )
        VStack(spacing: 0) {
            HStack {
                Text("Chats")
                    .font(.title2.weight(.bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button(action: onNewChat) {
                    Label("New Chat", systemImage: "square.and.pencil")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut("n", modifiers: [.command, .option])
                .disabled(!canStartNewChat)
                .accessibilityIdentifier("assistant.threads.new")
            }
            .padding(.horizontal, OFJSpace.s16)
            .padding(.top, OFJSpace.s12)

            HStack(spacing: OFJSpace.s8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search chats", text: $query)
                    .textFieldStyle(.plain)
                    .submitLabel(.search)
                    .accessibilityIdentifier("assistant.threads.search")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, OFJSpace.s12)
            .frame(minHeight: 40)
            .background(Color.secondary.opacity(0.12), in: .rect(cornerRadius: OFJRadius.control))
            .padding(.horizontal, OFJSpace.s16)
            .padding(.vertical, OFJSpace.s12)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: OFJSpace.s2, pinnedViews: [.sectionHeaders]) {
                    if results.isEmpty {
                        Text(query.isEmpty ? "No chats yet. Start one with New Chat." : "No chats match “\(query)”.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(OFJSpace.s16)
                    }
                    ForEach(sections, id: \.bucket) { section in
                        Section {
                            ForEach(section.ids, id: \.self) { id in
                                if let row = byID[id] {
                                    threadRow(row.thread, snippet: row.snippet)
                                }
                            }
                        } header: {
                            Text(AssistantSidebarSections.title(for: section.bucket, now: now, calendar: calendar, locale: locale))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .textCase(.uppercase)
                                .padding(.horizontal, OFJSpace.s16)
                                .padding(.vertical, OFJSpace.s6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.bar)
                        }
                    }
                }
                .padding(.bottom, OFJSpace.s24)
            }
        }
        .background(Color(uiColor: .secondarySystemBackground).ignoresSafeArea())
        .overlay(alignment: .trailing) {
            Rectangle().fill(.separator).frame(width: 0.5).ignoresSafeArea()
        }
        .onAppear { now = AppPresentationDate.now }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.threads")
        .alert("Rename Conversation", isPresented: Binding(
            get: { renaming != nil },
            set: { if !$0 { renaming = nil } }
        )) {
            TextField("Title", text: $renameText)
                .submitLabel(.done)
                .onSubmit(commitRename)
            Button("Cancel", role: .cancel) { renaming = nil }
            Button("Save") { commitRename() }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .confirmationDialog(
            "Delete “\(deleting?.displayTitle ?? "")”?",
            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Conversation", role: .destructive) {
                if let deleting { onDelete(deleting) }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        } message: {
            Text("This removes the conversation, including its photos and files, from all your devices.")
        }
    }

    @ViewBuilder
    private func threadRow(_ thread: ChatThread, snippet: String?) -> some View {
        let isSelected = thread.id == currentThreadID
        VStack(alignment: .leading, spacing: OFJSpace.s8) {
            Button { onSelect(thread) } label: {
                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                    HStack(spacing: OFJSpace.s6) {
                        Text(thread.displayTitle)
                            .font(.body.weight(isSelected ? .semibold : .regular))
                            .lineLimit(2)
                        if chatService.activeThreadID == thread.id {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    Text(snippet ?? thread.updatedAt.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier("assistant.threads.row.\(thread.id.uuidString)")

            if isSelected && !(thread.messages ?? []).isEmpty {
                HStack(spacing: OFJSpace.s6) {
                    inlineAction("Rename", "pencil") {
                        renameText = thread.title
                        renaming = thread
                    }
                    inlineAction("Title", "sparkles") {
                        Task { await chatService.regenerateTitle(in: thread) }
                    }
                    .disabled(chatService.titleGenerationThreadIDs.contains(thread.id))
                    .accessibilityLabel("Regenerate Title")
                    inlineAction("Delete", "trash", role: .destructive) { deleting = thread }
                        .disabled(chatService.activeThreadID == thread.id)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
                .accessibilityIdentifier("assistant.threads.actions")
            }
        }
        .padding(.horizontal, OFJSpace.s12)
        .padding(.vertical, OFJSpace.s8)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: OFJRadius.control, style: .continuous)
                    .fill(Color.accentColor.opacity(0.14))
            }
        }
        .padding(.horizontal, OFJSpace.s8)
        .hoverEffect(.highlight)
        .contextMenu {
            Button { renameText = thread.title; renaming = thread } label: { Label("Rename", systemImage: "pencil") }
            Button { Task { await chatService.regenerateTitle(in: thread) } } label: {
                Label("Regenerate Title", systemImage: "sparkles")
            }
            Divider()
            Button(role: .destructive) { deleting = thread } label: { Label("Delete", systemImage: "trash") }
                .disabled(chatService.activeThreadID == thread.id)
        }
        .animation(OFJMotion.standardSpring, value: isSelected)
    }

    private func inlineAction(_ title: String, _ systemImage: String, role: ButtonRole? = nil,
                              action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Label(title, systemImage: systemImage)
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    private func commitRename() {
        guard let thread = renaming else { return }
        let title = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = nil
        guard !title.isEmpty, title != thread.title else { return }
        thread.title = String(title.prefix(80))
        try? thread.modelContext?.save()
    }
}
