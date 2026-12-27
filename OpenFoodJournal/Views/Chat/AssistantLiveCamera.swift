#if DEBUG || PREVIEW
import SwiftUI
import WebKit

/// Owns one Live call. Only bundled script runs in its web view, and the
/// OpenAI key never enters web content.
@MainActor
@Observable
final class AssistantLiveCamera: NSObject, WKScriptMessageHandler, WKUIDelegate {
    enum Phase { case idle, connecting, active, ending, ended }
    static let host = "ofj-live.invalid"

    var phase: Phase = .idle
    var notice = ""
    var video = false
    var muted = false
    /// False while WebRTC is trying to recover from a short network drop.
    var steady = true
    var spoken = ""
    var delegation: String?
    var frames: [ChatDraftAttachment] = []
    private(set) var startedAt: Date?
    private var generation = 0
    @ObservationIgnored private var seen = Set<String>()
    @ObservationIgnored private weak var web: WKWebView?
    /// Keeps the page alive after its card is gone, until OpenAI confirms
    /// the call closed or the wait runs out.
    @ObservationIgnored private var closing: WKWebView?
    @ObservationIgnored private var connection: AssistantLiveConnection?
    @ObservationIgnored private var negotiation: Task<Void, Never>?

    func attach(_ view: WKWebView) {
        web = view
        view.uiDelegate = self
        view.configuration.userContentController.add(self, name: "live")
        view.loadHTMLString(Self.page, baseURL: URL(string: "https://" + Self.host))
    }

    func start(_ connection: AssistantLiveConnection) {
        guard phase == .idle else { return }
        self.connection = connection
        notice = ""
        phase = .connecting
        command("start")
        Task {
            try? await Task.sleep(for: .seconds(30))
            if phase == .connecting { end("The call took too long to connect.") }
        }
    }

    func command(_ action: String, value: String = "") {
        guard let web = web ?? closing else { return }
        Task {
            do {
                _ = try await web.callAsyncJavaScript("await control(action, value)",
                    arguments: ["action": action, "value": value], in: nil, contentWorld: .page)
            } catch {
                if phase == .connecting || phase == .active {
                    end("Live needs the microphone. Check its permission in the Settings app.")
                }
            }
        }
    }

    func end(_ message: String = "") {
        guard phase != .ending, phase != .ended else { return }
        notice = message
        connection = nil
        negotiation?.cancel()
        clearRequest()
        guard phase != .idle else { return finish() }
        phase = .ending
        closing = web
        command("stop")
        Task {
            try? await Task.sleep(for: .seconds(8))
            if phase == .ending {
                notice = [notice, "OpenAI didn’t confirm the call ended."].filter { !$0.isEmpty }.joined(separator: " ")
                finish()
            }
        }
    }

    func clearRequest() {
        spoken = ""
        frames = []
        delegation = nil
    }

    private func finish() {
        guard phase != .ended else { return }
        let page = web ?? closing
        page?.evaluateJavaScript("control('release')")
        page?.configuration.userContentController.removeScriptMessageHandler(forName: "live")
        closing = nil
        video = false
        phase = .ended
    }

    /// The card left the screen. An open call still gets to say goodbye.
    func detach() { end() }

    private func exchange(_ offer: String) {
        guard phase == .connecting, let connection else { return }
        self.connection = nil
        negotiation = Task {
            do {
                let answer = try await connection.exchange(offer)
                guard phase == .connecting, !Task.isCancelled else { return }
                command("answer", value: answer)
            } catch let failure as AssistantLiveConnection.Failure {
                end(failure.localizedDescription)
            } catch { end("Couldn’t reach OpenAI. Check your connection.") }
        }
    }

    func reply(_ content: String, id: String) {
        guard phase == .active, id == delegation else { return }
        let update = ["type": "session.commentary.append", "event_id": UUID().uuidString,
                      "delegation_id": id, "content": content]
        guard let data = try? JSONEncoder().encode(update) else { return }
        command("send", value: String(decoding: data, as: UTF8.self))
        delegation = nil
    }

    /// iOS already asks for the camera and microphone. This answers WebKit's
    /// second prompt, which would name an internal page address.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
                 initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        let trusted = frame.isMainFrame && origin.host == Self.host && (phase == .connecting || phase == .active)
        decisionHandler(trusted ? .grant : .deny)
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let source = message.webView, source === (web ?? closing),
              let event = message.body as? [String: Any], let type = event["type"] as? String else { return }
        receive(event, type: type)
    }

    func receive(_ event: [String: Any], type: String) {
        if type == "session.closed" {
            clearRequest()
            negotiation?.cancel()
            finish()
            return
        }
        guard phase == .connecting || phase == .active else { return }
        switch type {
        case "offer":
            if let sdp = event["sdp"] as? String { exchange(sdp) }
        case "session.started":
            phase = .active
            startedAt = .now
        case "connection": steady = event["steady"] as? Bool != false
        case "camera.unavailable":
            notice = "The camera isn’t available. You can keep talking, or allow it in the Settings app."
        case "video":
            guard let epoch = event["epoch"] as? Int, epoch > generation else { return }
            generation = epoch
            video = event["on"] as? Bool == true
            if video { notice = "" }
        case "mic": muted = event["muted"] as? Bool == true
        case "session.input_transcript.delta":
            if let delta = event["delta"] as? String { spoken = String((spoken + delta).suffix(1500)) }
        case "session.delegation.created":
            guard let item = event["delegation"] as? [String: Any], item["target"] as? String == "client",
                  let id = item["id"] as? String, !id.isEmpty, seen.insert(id).inserted else { return }
            guard delegation == nil else {
                notice = "Finish this request first, then ask again."
                return
            }
            delegation = id
        case "frame":
            if video, event["epoch"] as? Int == generation, frames.count < AssistantImageLimits.maximumImages,
               let text = event["data"] as? String, let bytes = Data(base64Encoded: text),
               let image = UIImage(data: bytes), let jpeg = AssistantPhotoHandoffEncoder.jpegData(for: image) {
                frames.append(ChatDraftAttachment(data: jpeg, mimeType: "image/jpeg", filename: "angle.jpg"))
            }
        case "error": end("The call was interrupted. Check the chat before trying again.")
        default: break
        }
    }

    static let page = #"""
    <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; media-src blob:">
    <style>body{margin:0;background:black}video{width:100%;height:100vh;object-fit:cover}</style>
    <audio autoplay></audio><video muted autoplay playsinline></video>
    <script>
    const post = data => webkit.messageHandlers.live.postMessage(data)
    const preview = document.querySelector('video')
    let pc, channel, mic, camera, sender, stopped = false, epoch = 0, switching = false, lost
    function stopCamera() {
      camera?.stop()
      camera = null
      preview.srcObject = null
    }
    function reportVideo() {
      post({type:'video',on:!!camera,epoch:++epoch})
      channel.send(JSON.stringify({
        type:'session.thinking.append',event_id:crypto.randomUUID(),delegation_id:null,
        content:camera ? 'Sharing started. Only new frames show the current view.' :
          'Sharing stopped. Earlier and buffered frames are historical. You cannot see a current view. Continue voice only.'
      }))
    }
    async function control(action, value) {
      if (action === 'stop' || action === 'release') {
        stopped = true
        mic?.stop()
        stopCamera()
        clearTimeout(lost)
        if (action === 'stop' && channel?.readyState === 'open') channel.send(JSON.stringify({type:'session.close'}))
        else {
          pc?.close()
          // Nothing was connected, so OpenAI has nothing left to confirm.
          if (action === 'stop') post({type:'session.closed'})
        }
        return
      }
      if (stopped) return
      if (action === 'start') {
        pc = new RTCPeerConnection()
        pc.ontrack = e => { if (e.track.kind === 'audio') document.querySelector('audio').srcObject = new MediaStream([e.track]) }
        channel = pc.createDataChannel('oai-events')
        channel.onmessage = e => {
          const event = JSON.parse(e.data)
          if (['session.started','session.closed','session.input_transcript.delta',
               'session.delegation.created','error'].includes(event.type)) post(event)
        }
        pc.onconnectionstatechange = () => {
          if (stopped) return
          clearTimeout(lost)
          if (['failed','closed'].includes(pc.connectionState)) post({type:'error'})
          // WebRTC often recovers from a short drop by itself.
          if (pc.connectionState === 'disconnected') {
            post({type:'connection',steady:false})
            lost = setTimeout(() => { if (!stopped) post({type:'error'}) }, 12000)
          }
          if (pc.connectionState === 'connected') post({type:'connection',steady:true})
        }
        channel.onclose = () => { if (!stopped) post({type:'error'}) }
        mic = (await navigator.mediaDevices.getUserMedia({audio:true})).getAudioTracks()[0]
        if (stopped) return mic.stop()
        mic.onended = () => { if (!stopped) post({type:'error'}) }
        pc.addTrack(mic)
        sender = pc.addTransceiver('video',{direction:'sendonly'}).sender
        const offer = await pc.createOffer()
        await pc.setLocalDescription(offer)
        post({type:'offer',sdp:offer.sdp})
      }
      if (action === 'answer') await pc.setRemoteDescription({type:'answer',sdp:value})
      if (action === 'send') channel.send(value)
      if (action === 'mic') { mic.enabled = !mic.enabled; post({type:'mic',muted:!mic.enabled}) }
      if (action === 'video' && !switching) {
        switching = true
        const turningOff = !!camera
        try {
          if (turningOff) {
            stopCamera()
            await sender.replaceTrack(null)
          } else {
            const stream = await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}}})
            const next = stream.getVideoTracks()[0]
            if (stopped) return next.stop()
            // End must be able to stop capture even while attachment is pending.
            camera = next
            await sender.replaceTrack(next)
            if (stopped) return
            if (next.readyState === 'ended') throw new Error('Camera ended during attachment')
            next.onended = () => {
              if (camera === next && !stopped) {
                stopCamera()
                reportVideo()
              }
            }
            preview.srcObject = stream
          }
        } catch {
          // Even if detach fails, local capture stopped. Report voice only below.
          if (!turningOff) {
            stopCamera()
            if (!stopped) post({type:'camera.unavailable'})
            return
          }
        } finally {
          switching = false
        }
        if (!stopped) reportVideo()
      }
      if (action === 'frame' && !switching && camera && preview.readyState >= 2 && preview.videoWidth) {
        const c = document.createElement('canvas')
        c.width = preview.videoWidth
        c.height = preview.videoHeight
        c.getContext('2d').drawImage(preview,0,0)
        post({type:'frame',epoch,data:c.toDataURL('image/jpeg',0.85).split(',')[1]})
      }
    }
    </script>
    """#
}

struct AssistantLivePreview: UIViewRepresentable {
    let camera: AssistantLiveCamera

    func makeCoordinator() -> AssistantLiveCamera { camera }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let view = WKWebView(frame: .zero, configuration: config)
        view.isUserInteractionEnabled = false
        view.isOpaque = false
        view.backgroundColor = .black
        view.scrollView.contentInsetAdjustmentBehavior = .never
        camera.attach(view)
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {}

    static func dismantleUIView(_ view: WKWebView, coordinator: AssistantLiveCamera) {
        coordinator.detach()
    }
}
#endif
