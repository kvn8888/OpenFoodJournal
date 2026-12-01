// OpenFoodJournal — Temporary Chat, Preview/Debug.
import SwiftUI

struct AssistantTemporaryChatView: View {
    let session: AssistantTemporarySession
    let onEnd: () -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                disclosure
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: OFJSpace.s16) {
                            if session.messages.isEmpty {
                                ContentUnavailableView("No saved history", systemImage: "bubble.left", description: Text("Ask a general nutrition question to start."))
                                    .padding(.top, 36)
                            }
                            ForEach(session.messages) { message in
                                if message.role == .user {
                                    HStack {
                                        Spacer(minLength: 24)
                                        Text(message.text)
                                            .padding(12)
                                            .background(Color.accentColor.opacity(0.13), in: RoundedRectangle(cornerRadius: 18))
                                    }
                                } else {
                                    Text(message.text)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            if session.isStreaming {
                                if session.streamingText.isEmpty {
                                    ProgressView("Waiting for reply…")
                                } else {
                                    Text(session.streamingText)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            if let message = session.errorMessage {
                                Label(message, systemImage: "info.circle")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Color.clear.frame(height: 1).id("temporary.latest")
                        }
                        .padding(OFJSpace.s16)
                        .frame(maxWidth: OFJTabletMetrics.readableWidth)
                        .frame(maxWidth: .infinity)
                    }
                    .defaultScrollAnchor(.bottom)
                    .onChange(of: session.messages.count) { proxy.scrollTo("temporary.latest", anchor: .bottom) }
                    .onChange(of: session.streamingText) { proxy.scrollTo("temporary.latest", anchor: .bottom) }
                    .onChange(of: session.errorMessage) { proxy.scrollTo("temporary.latest", anchor: .bottom) }
                    .scrollDismissesKeyboard(.interactively)
                }
                composer
            }
            .navigationTitle("Temporary Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("End", action: end)
                        .accessibilityIdentifier("assistant.temporary.end")
                }
            }
        }
        .interactiveDismissDisabled()
        .privacySensitive()
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { end() }
        }
        .onDisappear {
            draft = ""
            session.end()
        }
    }

    private var disclosure: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s8) {
            Label("Temporary · Text only", systemImage: "eye.slash")
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("assistant.temporary.indicator")
            Text("Not saved in OFJ history or iCloud. Ends when you leave or background the app. No attachments, personal data access, research, or actions. Messages still go to \(session.providerName), which applies its own retention policy and may charge for requests. Temporary requests are not included in OFJ usage totals.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text("Using \(session.modelName)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(OFJSpace.s16)
        .background(Color.secondary.opacity(0.07))
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: OFJSpace.s8) {
            TextField("Ask a general question…", text: $draft, axis: .vertical)
                .lineLimit(1...5)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(12)
                .accessibilityIdentifier("assistant.temporary.input")
            if session.isStreaming {
                Button {
                    session.stop()
                } label: {
                    Image(systemName: "stop.fill")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glass)
                .accessibilityLabel("Stop reply")
                .accessibilityIdentifier("assistant.temporary.stop")
            } else {
                Button {
                    if session.send(draft) { draft = "" }
                } label: {
                    Image(systemName: "arrow.up")
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.glassProminent)
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityLabel("Send temporary message")
                .accessibilityIdentifier("assistant.temporary.send")
            }
        }
        .padding(6)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 25))
        .padding(.horizontal, OFJSpace.s16)
        .padding(.bottom, OFJSpace.s8)
        .frame(maxWidth: OFJTabletMetrics.readableWidth)
    }

    private func end() {
        focused = false
        draft = ""
        session.end()
        onEnd()
    }
}
