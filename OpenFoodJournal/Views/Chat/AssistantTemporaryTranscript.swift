// OpenFoodJournal — value-only Temporary Chat transcript in the shared Assistant.
// No ChatMessage objects, persistent model context, or durable message actions.
import SwiftUI
import UIKit

struct AssistantTemporaryTranscript: View {
    let session: AssistantTemporarySession
    @State private var showsAbout = false

    private var isEmpty: Bool { session.messages.isEmpty && !session.isStreaming }

    var body: some View {
        header
            .id("assistant.temporary.empty")
        ForEach(session.messages) { message in
            messageRow(message.text, isUser: message.role == .user, attachments: message.attachments)
        }
        if session.isStreaming {
            if session.streamingText.isEmpty {
                HStack {
                    ProgressView()
                    Text("Waiting for \(session.providerName)…")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            } else {
                messageRow(session.streamingText, isUser: false)
            }
        }
        if let error = session.errorMessage {
            Label(error, systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        VStack(spacing: OFJSpace.s8) {
            if isEmpty {
                ContentUnavailableView {
                    Label("Temporary Chat", systemImage: "eye.slash")
                        .accessibilityIdentifier("assistant.temporary.indicator")
                } description: {
                    Text("This chat won’t appear in OFJ history or iCloud.")
                }
                .padding(.top, 40)
            }
            HStack {
                if !isEmpty {
                    Label("Temporary Chat", systemImage: "eye.slash")
                        .font(.caption.weight(.semibold))
                        .accessibilityIdentifier("assistant.temporary.indicator")
                    Spacer()
                }
                Button {
                    showsAbout.toggle()
                } label: {
                    Label("About", systemImage: "info.circle")
                        .font(.caption)
                        .frame(minHeight: OFJLayout.minimumHitTarget)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("About Temporary Chat")
            }
            .foregroundStyle(.secondary)
            if showsAbout {
                Text("Your messages and attachments go to \(session.providerName), whose own data policy applies. OFJ keeps the conversation in memory until you end Temporary Chat, leave Assistant or background the app.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, OFJSpace.s16)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func messageRow(_ text: String, isUser: Bool, attachments: [ChatDraftAttachment] = []) -> some View {
        let photos = attachments.filter(\.isImage)
        let files = attachments.filter { !$0.isImage }
        return HStack {
            if isUser { Spacer(minLength: 40) }
            VStack(alignment: isUser ? .trailing : .leading, spacing: 7) {
                if !photos.isEmpty {
                    AssistantTrailingFlowLayout(spacing: 8) {
                        ForEach(photos) { photo in
                            AssistantSentPhoto(source: .temporary(photo))
                                .accessibilityIdentifier("assistant.temporary.photo")
                        }
                    }
                }
                if !text.isEmpty || !files.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(files) { file in
                            Label(file.filename, systemImage: "doc.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !text.isEmpty { AssistantBubbleText(text: text, isUser: isUser) }
                    }
                    .assistantGlassBubble(isUser: isUser)
                    .modifier(ChatBubbleMenu(cornerRadius: AssistantBubbleStyle.radius, menu: text.isEmpty ? nil : {
                        AnyView(Button {
                            UIPasteboard.general.string = text
                        } label: {
                            Label("Copy", systemImage: "doc.on.doc")
                        })
                    }))
                }
            }
            if !isUser { Spacer(minLength: 40) }
        }
        .frame(maxWidth: .infinity)
    }
}
