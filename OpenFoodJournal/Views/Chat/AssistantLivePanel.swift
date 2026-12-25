#if DEBUG || PREVIEW
import CloudKit
import SwiftUI

/// The Live call card above the composer. It has three shapes: a short setup
/// card, a viewfinder with its controls on the video, and a single row when
/// the camera is off. The web view that carries the call stays mounted
/// through all of them.
struct AssistantLivePanel: View {
    let service: ChatService
    /// Height the viewfinder may use without crowding out the transcript.
    let viewfinderHeight: CGFloat
    let thread: () -> ChatThread
    let onLayoutChange: () -> Void
    let dismiss: () -> Void

    @State private var camera = AssistantLiveCamera()
    @State private var bridge: AssistantLiveTurn?
    @State private var sheet: Sheet?
    /// Text the user edited but hasn't sent, kept across a failed send.
    @State private var edited: String?
    @State private var waiting = false
    @State private var hasKey = false
    @State private var credentials = SettingsHubCredentialStatus()
    @State private var flash = false
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private enum Sheet: String, Identifiable {
        case review, key
        var id: String { rawValue }
    }

    private static let radius: CGFloat = 28
    private static let control: CGFloat = 48

    private var sampleImage: UIImage? {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if env["OFJ_SCREENSHOT_MODE"] == "1", env["OFJ_LIVE_FIXTURE"] == "1", env["OFJ_UI_TEST_MODE"] == "1" {
            return AssistantComposerDemo.sampleImage(index: 0)
        }
        #endif
        return nil
    }

    private var sample: Bool { sampleImage != nil }
    private var showsVideo: Bool { camera.phase == .active && camera.video }
    private var showsRequest: Bool { camera.phase == .active && (camera.delegation != nil || waiting) }

    /// Everything that changes the card's height.
    private var layout: String { "\(camera.phase)|\(showsVideo)|\(showsRequest)|\(camera.notice.isEmpty)" }

    var body: some View {
        VStack(spacing: 0) {
            viewfinder
            switch camera.phase {
            case .idle: setup
            case .connecting: progress("Connecting…", cancel: true)
            case .ending: progress("Ending…", cancel: false)
            case .active:
                if !showsVideo { voiceRow }
                if showsRequest { requestRow }
                if !camera.notice.isEmpty { noticeText.padding([.horizontal, .bottom], OFJSpace.s16).padding(.top, OFJSpace.s8) }
            case .ended: ended
            }
        }
        .frame(maxWidth: .infinity)
        .clipShape(.rect(cornerRadius: Self.radius, style: .continuous))
        .background {
            let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
            if reduceTransparency {
                shape.fill(Color(.secondarySystemBackground))
            } else {
                Color.clear.glassEffect(.regular, in: shape)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : OFJMotion.composerSurfaceSpring, value: layout)
        .sensoryFeedback(.impact(weight: .light), trigger: camera.frames.count) { $1 > $0 }
        .sensoryFeedback(.impact(flexibility: .soft), trigger: camera.phase)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.live")
        .onAppear {
            bridge = AssistantLiveTurn(service: service)
            refreshKey()
        }
        .onDisappear { end() }
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in end() }
        .onChange(of: scene) { _, phase in if phase == .background { end() } }
        .onChange(of: layout) { onLayoutChange() }
        .onChange(of: camera.phase) { _, phase in
            guard phase == .ending || phase == .ended else { return }
            if sheet == .review { sheet = nil }
            bridge?.close()
            // A clean goodbye needs no extra tap.
            if phase == .ended, camera.notice.isEmpty { dismiss() }
        }
        .sheet(item: $sheet, onDismiss: refreshKey) { sheet in
            switch sheet {
            case .review:
                AssistantLiveReview(
                    camera: camera,
                    service: service,
                    waiting: waiting,
                    text: edited ?? camera.spoken.trimmingCharacters(in: .whitespacesAndNewlines),
                    onEdit: { edited = $0 },
                    onSend: submit
                )
            case .key:
                NavigationStack {
                    SettingsHubDestination(route: .key(.openAI))
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { self.sheet = nil }.fontWeight(.semibold)
                            }
                        }
                }
                .environment(credentials)
            }
        }
    }

    // MARK: Setup and transitions

    private var setup: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s12) {
            HStack {
                Text("Live voice").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                roundButton("Close", "xmark", action: dismiss)
            }
            Text("OpenAI hears you while the mic is on. The camera stays off until you turn it on. You review requests before they reach your chat. Calls are billed to your OpenAI account.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Button { sheet = .key } label: {
                HStack(spacing: OFJSpace.s8) {
                    Label("OpenAI key", systemImage: "key")
                    Spacer()
                    Text(hasKey ? "Saved" : "Not added").foregroundStyle(.secondary)
                    Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .font(.subheadline)
                .frame(minHeight: OFJLayout.minimumHitTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("assistant.live.key")
            Button {
                if hasKey { start() } else { sheet = .key }
            } label: {
                Label(hasKey ? "Start voice" : "Add OpenAI key", systemImage: hasKey ? "waveform" : "key")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: Self.control)
                    .background(Color.accentColor, in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .disabled(service.hasActiveRun)
            .opacity(service.hasActiveRun ? 0.5 : 1)
            if service.hasActiveRun {
                Text("Live can start when the current reply finishes.").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(OFJSpace.s16)
    }

    private func progress(_ title: String, cancel: Bool) -> some View {
        HStack(spacing: OFJSpace.s12) {
            ProgressView()
            Text(title).font(.body.weight(.medium))
            Spacer()
            if cancel { roundButton("Cancel", "xmark", action: end) }
        }
        .padding(.leading, OFJSpace.s20)
        .padding(.trailing, OFJSpace.s8)
        .frame(minHeight: 64)
    }

    private var ended: some View {
        HStack(spacing: OFJSpace.s12) {
            noticeText
            Spacer(minLength: 0)
            roundButton("Close", "xmark", action: dismiss)
        }
        .padding(.leading, OFJSpace.s20)
        .padding(.trailing, OFJSpace.s8)
        .padding(.vertical, OFJSpace.s8)
        .frame(minHeight: 64)
    }

    private var noticeText: some View {
        Text(camera.notice)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Viewfinder

    private var viewfinder: some View {
        ZStack {
            if let sampleImage {
                Image(uiImage: sampleImage).resizable().scaledToFill()
            } else {
                AssistantLivePreview(camera: camera)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: showsVideo ? viewfinderHeight : 0)
        .clipped()
        .accessibilityHidden(true)
        .overlay {
            Color.white.opacity(flash ? 0.7 : 0).allowsHitTesting(false).accessibilityHidden(true)
        }
        .overlay(alignment: .bottom) {
            if showsVideo {
                videoControls
                    .background(alignment: .bottom) {
                        LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 130)
                            .allowsHitTesting(false)
                    }
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topLeading) {
            if showsVideo {
                HStack(spacing: OFJSpace.s6) {
                    Circle().fill(.red).frame(width: 8, height: 8).accessibilityHidden(true)
                    status
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, OFJSpace.s12)
                .padding(.vertical, OFJSpace.s6)
                .background(.black.opacity(0.52), in: .capsule)
                .padding(OFJSpace.s12)
                .transition(.opacity)
            }
        }
        .clipShape(.rect(cornerRadius: showsVideo ? Self.radius : 0, style: .continuous))
    }

    private var videoControls: some View {
        HStack(spacing: 0) {
            // Photos sit at the leading edge, where the Camera app keeps them.
            ZStack {
                if camera.frames.isEmpty { emptyPhotoSlot }
                photoStack
            }
            .frame(width: Self.control, height: Self.control)
            Spacer(minLength: OFJSpace.s4)
            overlayButton(camera.muted ? "Unmute" : "Mute", camera.muted ? "mic.slash.fill" : "mic.fill",
                          inverted: camera.muted, action: toggleMute)
            Spacer(minLength: OFJSpace.s4)
            Button(action: capture) {
                Circle()
                    .fill(.white.opacity(0.94))
                    .frame(width: 65, height: 65)
                    .overlay { Circle().strokeBorder(.white.opacity(0.55), lineWidth: 5) }
                    .overlay { Circle().inset(by: 5).strokeBorder(.black.opacity(0.25), lineWidth: 1.5) }
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(atPhotoLimit || waiting)
            .opacity(atPhotoLimit || waiting ? 0.5 : 1)
            .accessibilityLabel("Add photo")
            .accessibilityHint(atPhotoLimit ? "Photo limit reached" : "Keeps this view for your next request")
            Spacer(minLength: OFJSpace.s4)
            overlayButton("Stop video", "video.slash.fill", action: toggleVideo)
            Spacer(minLength: OFJSpace.s4)
            endButton
        }
        .padding(.horizontal, OFJSpace.s14)
        .padding(.bottom, OFJSpace.s14)
    }

    /// Holds the thumbnail's place so nothing shifts when the first photo lands.
    private var emptyPhotoSlot: some View {
        RoundedRectangle(cornerRadius: OFJRadius.control, style: .continuous)
            .strokeBorder(.white.opacity(0.45), style: StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
            .overlay {
                Image(systemName: "photo").font(.body).foregroundStyle(.white.opacity(0.6))
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var photoStack: some View {
        if let last = camera.frames.last, let image = UIImage(data: last.data) {
            Button(action: openReview) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: Self.control, height: Self.control)
                    .clipShape(.rect(cornerRadius: OFJRadius.control, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: OFJRadius.control, style: .continuous)
                            .strokeBorder(.white, lineWidth: 2)
                    }
                    .overlay(alignment: .topTrailing) {
                        Text(camera.frames.count, format: .number)
                            .font(.caption.weight(.bold).monospacedDigit())
                            .foregroundStyle(.white)
                            .frame(minWidth: 21, minHeight: 21)
                            .background(Color.accentColor, in: .capsule)
                            .offset(x: 8, y: -8)
                    }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(camera.frames.count == 1 ? "Review 1 photo" : "Review \(camera.frames.count) photos")
            .transition(reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity))
        }
    }

    // MARK: Voice row

    private var voiceRow: some View {
        HStack(spacing: OFJSpace.s8) {
            Image(systemName: "waveform")
                .font(.title3.weight(.semibold))
                .foregroundStyle(camera.muted ? Color.secondary : Color.accentColor)
                .symbolEffect(.variableColor.iterative, isActive: !camera.muted && !reduceMotion)
                .frame(width: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("Live").font(.body.weight(.semibold))
                status.font(.footnote).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if !camera.frames.isEmpty { photoStack.padding(.trailing, OFJSpace.s4) }
            roundButton("Share camera", "video", action: toggleVideo)
            roundButton(camera.muted ? "Unmute" : "Mute", camera.muted ? "mic.slash.fill" : "mic", action: toggleMute)
            endButton
        }
        .padding(.leading, OFJSpace.s14)
        .padding([.trailing, .vertical], OFJSpace.s8)
        .frame(minHeight: 64)
    }

    private var status: some View {
        TimelineView(.periodic(from: camera.startedAt ?? .now, by: 1)) { timeline in
            let seconds = max(0, Int(timeline.date.timeIntervalSince(camera.startedAt ?? timeline.date)))
            Text(statusText(String(format: "%d:%02d", seconds / 60, seconds % 60)))
                .monospacedDigit()
                .lineLimit(1)
        }
    }

    private func statusText(_ elapsed: String) -> String {
        guard camera.steady else { return "Reconnecting…" }
        return elapsed + " · " + (camera.muted ? "Muted" : "Mic on")
    }

    // MARK: Request

    private var requestRow: some View {
        HStack(spacing: OFJSpace.s12) {
            if waiting {
                ProgressView()
                Text(service.pendingPermission == nil ? "Working on it…" : "Approve this in the chat")
                    .font(.body)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Live needs your OK").font(.footnote).foregroundStyle(.secondary)
                    Text(requestPreview).lineLimit(2).truncationMode(.head)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                roundButton("Skip request", "xmark", action: skip)
                Button(action: openReview) {
                    Text("Review")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, OFJSpace.s20)
                        .frame(minHeight: Self.control)
                        .background(Color.accentColor, in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("assistant.live.review")
            }
        }
        .padding(.leading, OFJSpace.s20)
        .padding(.trailing, OFJSpace.s8)
        .padding(.vertical, OFJSpace.s8)
        .frame(minHeight: 64)
        .transition(.opacity)
    }

    private var requestPreview: String {
        let text = (edited ?? camera.spoken).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Add what you’d like to do" : text
    }

    // MARK: Controls

    private var endButton: some View {
        Button { end() } label: {
            Image(systemName: "phone.down.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: Self.control, height: Self.control)
                .background(.red, in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("End")
        .accessibilityHint("Ends the Live call")
    }

    /// A control on the card's own surface. Quiet fill, not glass on glass.
    private func roundButton(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: Self.control, height: Self.control)
                .background(Color.primary.opacity(0.07), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func overlayButton(_ label: String, _ symbol: String, inverted: Bool = false,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(inverted ? .black : .white)
                .frame(width: Self.control, height: Self.control)
                .background(inverted ? Color.white : Color.black.opacity(0.45), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Actions

    private var atPhotoLimit: Bool { camera.frames.count >= AssistantImageLimits.maximumImages }

    private func refreshKey() {
        credentials.refresh()
        hasKey = sample || AssistantLiveConnection.saved() != nil
    }

    private func start() {
        guard camera.phase == .idle, !service.hasActiveRun else { return }
        if sample {
            camera.phase = .connecting
            camera.receive([:], type: "session.started")
        } else if let connection = AssistantLiveConnection.saved() {
            camera.start(connection)
        } else {
            refreshKey()
        }
    }

    private func end() {
        sheet = nil
        bridge?.close()
        if sample, camera.phase == .active { camera.receive([:], type: "session.closed") } else { camera.end() }
    }

    private func toggleVideo() {
        if sample { camera.video.toggle() } else { camera.command("video") }
    }

    private func toggleMute() {
        if sample { camera.muted.toggle() } else { camera.command("mic") }
    }

    private func capture() {
        guard !atPhotoLimit, !waiting else { return }
        if !reduceMotion {
            withAnimation(.easeOut(duration: 0.04)) { flash = true }
            withAnimation(.easeIn(duration: 0.16).delay(0.04)) { flash = false }
        }
        guard let sampleImage else { return camera.command("frame") }
        guard let data = AssistantPhotoHandoffEncoder.jpegData(for: sampleImage) else { return }
        withAnimation(reduceMotion ? nil : OFJMotion.quickSpring) {
            camera.frames.append(ChatDraftAttachment(data: data, mimeType: "image/jpeg", filename: "sample.jpg"))
        }
        if camera.delegation == nil {
            camera.receive(["delta": "Log one serving of this"], type: "session.input_transcript.delta")
            camera.receive(["delegation": ["id": UUID().uuidString, "target": "client"]], type: "session.delegation.created")
        }
    }

    private func openReview() { sheet = .review }

    private func skip() {
        guard let id = camera.delegation else { return }
        camera.reply("User skipped this request. Nothing was submitted.", id: id)
        camera.clearRequest()
        edited = nil
    }

    private func submit(_ text: String) {
        guard let id = camera.delegation, let bridge, camera.phase == .active, !waiting else { return }
        sheet = nil
        guard !sample else {
            camera.clearRequest()
            edited = nil
            return
        }
        edited = text
        let images = camera.frames
        let destination = thread()
        waiting = true
        camera.notice = ""
        Task {
            var accepted = false
            defer { waiting = false }
            do {
                let answer = try await bridge.submit(id: id, reviewedText: text, images: images, thread: destination) {
                    accepted = true
                    camera.spoken = ""
                    camera.frames = []
                    edited = nil
                }
                camera.reply(answer, id: id)
            } catch {
                if accepted {
                    camera.reply("The request was not confirmed. Check chat before retrying.", id: id)
                } else if camera.phase == .active {
                    camera.notice = "That didn’t send. Your text and photos are still here."
                }
            }
        }
    }
}

/// A view of its own so Send always reflects the current text and call state.
private struct AssistantLiveReview: View {
    let camera: AssistantLiveCamera
    let service: ChatService
    let waiting: Bool
    @State var text: String
    let onEdit: (String) -> Void
    let onSend: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    private var canSend: Bool {
        camera.delegation != nil && !waiting && !service.hasActiveRun
            && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func remove(_ id: UUID) { camera.frames.removeAll { $0.id == id } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What would you like to do?", text: $text, axis: .vertical)
                        .lineLimit(2...8)
                        .ofjEditableField()
                        .accessibilityIdentifier("assistant.live.request")
                } header: {
                    Text("Request")
                } footer: {
                    if camera.delegation == nil {
                        Text("Ask Live to do something with these photos, then send it from here.")
                    } else if service.hasActiveRun {
                        Text("You can send this when the current reply finishes.")
                    }
                }
                Section {
                    if camera.frames.isEmpty {
                        Text("No photos").foregroundStyle(.secondary)
                    }
                    ForEach(Array(camera.frames.enumerated()), id: \.element.id) { index, frame in
                        if let image = UIImage(data: frame.data) {
                            HStack(spacing: OFJSpace.s12) {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 96, height: 96)
                                    .clipShape(.rect(cornerRadius: AssistantMotionComposerMetrics.tileRadius, style: .continuous))
                                    .accessibilityLabel("Photo \(index + 1)")
                                Spacer()
                                Button("Remove photo \(index + 1)", systemImage: "trash", role: .destructive) {
                                    remove(frame.id)
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .frame(minWidth: OFJLayout.minimumHitTarget, minHeight: OFJLayout.minimumHitTarget)
                            }
                            .swipeActions { Button("Remove", role: .destructive) { remove(frame.id) } }
                        }
                    }
                } header: {
                    Text("Photos")
                } footer: {
                    Text("\(service.providerDisplayName) gets this text and these photos, and they’re saved in your chat. OpenAI gets the reply so it can read it aloud. Changes still need your approval.")
                }
            }
            .navigationTitle("Review")
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: text) { _, value in onEdit(value) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Back") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { onSend(text) }.fontWeight(.semibold).disabled(!canSend)
                }
            }
        }
    }
}
#endif
