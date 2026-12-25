#if DEBUG || PREVIEW
import SwiftUI
import CloudKit

struct AssistantLivePanel: View {
    let service: ChatService
    let thread: () -> ChatThread
    let dismiss: () -> Void
    @State private var camera = AssistantLiveCamera()
    @State private var bridge: AssistantLiveTurn?
    @State private var reviewing = false
    @State private var request = ""
    @State private var waiting = false
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var pairing = false
    @State private var account: String?
    @State private var domain: String?
    @State private var checking = false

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

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s8) {
            ZStack {
                if let sampleImage {
                    Image(uiImage: sampleImage)
                        .resizable().scaledToFill()
                } else {
                    AssistantLivePreview(camera: camera)
                }
            }
                .frame(maxWidth: .infinity)
                .frame(height: camera.video && !waiting ? 214 : 0)
                .clipShape(.rect(cornerRadius: 22))
                .accessibilityHidden(true)
            if !camera.notice.isEmpty {
                Text(camera.notice).font(.footnote).foregroundStyle(.secondary)
            }
            switch camera.phase {
            case .idle:
                Text("GPT Live 1.2").font(.headline)
                Text("OpenAI receives your voice. Camera starts off. Review before saving requests to chat and sharing replies with Live. Usage is billed.")
                    .font(.footnote).foregroundStyle(.secondary)
                Button(domain ?? "Set up private relay", systemImage: "lock.shield") {
                    pairing = true
                }.font(.subheadline).disabled(account == nil)
                HStack {
                    Button("Cancel", action: dismiss)
                    Spacer()
                    Button("Start voice", systemImage: "waveform") {
                        if sample {
                            camera.video = true
                            camera.phase = .active
                        } else {
                            checking = true
                            Task { await checkPairing(start: true) }
                        }
                    }
                        .buttonStyle(.glassProminent)
                        .disabled(!sample && (checking || domain == nil))
                }
            case .connecting, .ending:
                HStack {
                    ProgressView()
                    Text(camera.phase == .ending ? "Ending…" : "Connecting…")
                    Spacer()
                    if camera.phase == .connecting { Button("Cancel") { end() } }
                }
            case .ended:
                Button("Close Live", action: dismiss)
            case .active:
                if sample {
                    Label("Sample camera · No connection", systemImage: "photo")
                        .font(.subheadline.weight(.medium))
                } else {
                    Text((camera.video ? "Camera on" : "Camera off") + " · " + (camera.muted ? "Muted" : "Mic on"))
                    .font(.subheadline.weight(.medium))
                    .accessibilityAddTraits(.updatesFrequently)
                }
                HStack(spacing: OFJSpace.s8) {
                    control(camera.video ? "Stop video" : "Share camera", camera.video ? "video.slash" : "video") {
                        if sample { camera.video.toggle() } else { camera.command("video") }
                    }
                    control(camera.muted ? "Unmute" : "Mute", camera.muted ? "mic.slash" : "mic") {
                        if sample { camera.muted.toggle() } else { camera.command("mic") }
                    }
                    if camera.video {
                        control("Add angle", "camera") {
                            if let sampleImage, let data = AssistantPhotoHandoffEncoder.jpegData(for: sampleImage) {
                                camera.frames.append(ChatDraftAttachment(data: data, mimeType: "image/jpeg", filename: "sample.jpg"))
                            } else { camera.command("frame") }
                        }
                            .disabled(camera.frames.count >= AssistantImageLimits.maximumImages || waiting)
                    }
                    Spacer()
                    Button("End", role: .destructive) { if sample { dismiss() } else { end() } }.buttonStyle(.glass)
                }
                if camera.delegation != nil && !waiting {
                    HStack {
                        Button("Review request (\(camera.frames.count) photos)") {
                            request = camera.spoken
                            reviewing = true
                        }
                        Spacer()
                        Button("Skip") {
                            if let id = camera.delegation {
                                camera.reply("User skipped this request. Nothing was submitted.", id: id)
                                camera.spoken = ""
                                camera.frames = []
                            }
                        }
                    }
                } else if !camera.frames.isEmpty {
                    Text(camera.frames.count == 1 ? "1 photo ready to review" : "\(camera.frames.count) photos ready to review").font(.footnote)
                }
            }
        }
        .padding(OFJSpace.s16)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .animation(reduceMotion ? nil : .spring(duration: 0.32), value: camera.video)
        .onAppear { bridge = AssistantLiveTurn(service: service) }
        .task { if !sample { await checkPairing(start: false) } }
        .sheet(isPresented: $pairing) {
            if let account {
                AssistantLivePairingView(account: account, domain: $domain)
            }
        }
        .onDisappear { end() }
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged)) { _ in pairing = false; end() }
        .onChange(of: scene) { _, phase in if phase == .background { end() } }
        .onChange(of: camera.phase) { _, phase in
            if phase == .ending || phase == .ended { reviewing = false; bridge?.close() }
        }
        .sheet(isPresented: $reviewing) {
            NavigationStack {
                Form {
                    Section {
                        TextField("Request", text: $request, axis: .vertical)
                    } footer: {
                        Text("These are earlier snapshots. Only the text and photos you submit are saved in chat. Your Assistant provider receives them and OpenAI receives the reply for speech. Changes still need approval.")
                    }
                    ForEach(camera.frames) { frame in
                        if let image = UIImage(data: frame.data) {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 150)
                                .swipeActions {
                                    Button("Remove", role: .destructive) { camera.frames.removeAll { $0.id == frame.id } }
                                }
                        }
                    }
                }
                .navigationTitle("Review request")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Back") { reviewing = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send") { submit() }
                            .disabled(request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || service.hasActiveRun)
                    }
                }
            }
        }
    }

    private func control(_ label: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).frame(width: 44, height: 44) }
            .buttonStyle(.glass).accessibilityLabel(label)
    }

    private func checkPairing(start: Bool) async {
        defer { checking = false }
        guard let owner = try? await service.memoryStore?.owner(), !owner.isEmpty else {
            camera.notice = "Live requires an available iCloud account."
            return
        }
        guard !Task.isCancelled, camera.phase == .idle else { return }
        let key = AssistantLiveRelay.account(owner)
        let relay = AssistantLiveRelay.load(key)
        if start {
            guard account == key, let relay, domain == relay.endpoint.host, !service.hasActiveRun else {
                end()
                return
            }
            camera.start(relay)
        } else {
            account = key
            domain = relay?.endpoint.host
        }
    }

    private func end() {
        pairing = false
        bridge?.close()
        camera.end()
    }

    private func submit() {
        guard let id = camera.delegation, let bridge, camera.phase == .active, !waiting else { return }
        let text = request
        let images = camera.frames
        let destination = thread()
        camera.frames = []
        camera.spoken = ""
        waiting = true
        reviewing = false
        Task {
            defer { waiting = false }
            do {
                let answer = try await bridge.submit(id: id, reviewedText: text, images: images, thread: destination)
                camera.reply(answer, id: id)
            } catch {
                camera.reply("The request was not confirmed. Check chat before retrying.", id: id)
            }
        }
    }
}
private struct AssistantLivePairingView: View {
    let account: String
    @Binding var domain: String?
    @State private var host = ""
    @State private var token = ""
    @State private var failed = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("relay.example.com", text: $host)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Pairing token", text: $token)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: {
                    Text("Private HTTPS relay")
                } footer: {
                    Text("Use a server you control. It receives connection details and chooses the media destination. Enter only its ofj_live_ token. Keep your OpenAI key on your server. Pairing stays on this device.")
                }
                if let domain {
                    Button("Forget " + domain, role: .destructive) {
                        if KeychainService.delete(for: account) {
                            self.domain = nil
                            dismiss()
                        } else { failed = true }
                    }
                }
                if failed { Text("Couldn’t update Keychain. Reopen Live before retrying.") }
            }
            .navigationTitle("Live relay")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        guard let relay = AssistantLiveRelay(domain: host, token: token) else { return }
                        if relay.save(account) {
                            domain = relay.endpoint.host
                            dismiss()
                        } else { failed = true }
                    }
                    .disabled(AssistantLiveRelay(domain: host, token: token) == nil)
                }
            }
            .onAppear { host = domain ?? "" }
            .onDisappear { token = "" }
        }
    }
}
#endif
