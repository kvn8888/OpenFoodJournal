#if DEBUG || PREVIEW
import SwiftUI
import WebKit

/// Only bundled script runs in this view. The project key
/// stays on the trusted relay and the pairing token never enters web content.
@MainActor
@Observable
final class AssistantLiveCamera: NSObject, WKScriptMessageHandler {
    enum Phase { case idle, connecting, active, ending, ended }
    var phase: Phase = .idle
    var notice = ""
    private var generation = 0
    var video = false
    var muted = false
    var spoken = ""
    var delegation: String?
    var frames: [ChatDraftAttachment] = []
    @ObservationIgnored private var seen = Set<String>()
    @ObservationIgnored private(set) weak var web: WKWebView?
    @ObservationIgnored private var relay: AssistantLiveRelay?
    @ObservationIgnored private var negotiation: Task<Void, Never>?

    func attach(_ view: WKWebView) {
        web = view
        view.loadHTMLString(Self.page, baseURL: URL(string: "https://ofj-live.invalid"))
    }

    func start(_ relay: AssistantLiveRelay) {
        guard phase == .idle else { return }
        self.relay = relay
        notice = ""
        phase = .connecting
        command("start")
        Task {
            try? await Task.sleep(for: .seconds(30))
            if phase == .connecting { end("Live connection timed out.") }
        }
    }

    func command(_ action: String, value: String = "") {
        guard let web else { return }
        Task {
            do {
                _ = try await web.callAsyncJavaScript("await control(action, value)",
                    arguments: ["action": action, "value": value], in: nil, contentWorld: .page)
            } catch {
                if phase != .ended { end("Live media unavailable. Check permissions and connection.") }
            }
        }
    }

    func end(_ message: String = "") {
        guard phase != .ending, phase != .ended else { return }
        notice = message
        phase = .ending
        relay = nil
        negotiation?.cancel()
        spoken = ""
        frames = []
        delegation = nil
        command("stop")
        Task {
            try? await Task.sleep(for: .seconds(5))
            if phase == .ending {
                command("release")
                phase = .ended
                notice += " Session closure unconfirmed."
            }
        }
    }

    private func exchange(_ offer: String) {
        guard phase == .connecting, let relay else { return }
        self.relay = nil
        negotiation = Task {
            do {
                let answer = try await relay.exchange(offer)
                guard phase == .connecting, !Task.isCancelled else { return }
                command("answer", value: answer)
            } catch let failure as AssistantLiveRelay.Failure {
                end(failure.localizedDescription)
            } catch { end("Couldn’t connect. Check your relay and network.") }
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

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.webView === web,
              let event = message.body as? [String: Any], let type = event["type"] as? String else { return }
        receive(event, type: type)
    }

    func receive(_ event: [String: Any], type: String) {
        if type == "session.closed" {
            frames = []
            spoken = ""
            delegation = nil
            negotiation?.cancel()
            command("release")
            phase = .ended
            return
        }
        guard phase == .connecting || phase == .active else { return }
        switch type {
        case "offer":
            if let sdp = event["sdp"] as? String { exchange(sdp) }
        case "session.started": phase = .active
        case "video":
            guard let epoch = event["epoch"] as? Int, epoch > generation else { return }
            generation = epoch
            video = event["on"] as? Bool == true
        case "mic": muted = event["muted"] as? Bool == true
        case "session.input_transcript.delta":
            if let delta = event["delta"] as? String { spoken = String((spoken + delta).suffix(1500)) }
        case "session.delegation.created":
            guard let item = event["delegation"] as? [String: Any], item["target"] as? String == "client",
                  let id = item["id"] as? String, !id.isEmpty, seen.insert(id).inserted else { return }
            guard delegation == nil else {
                notice = "Finish the current request first. Repeat the new request afterwards."
                return
            }
            delegation = id
        case "frame":
            if video, event["epoch"] as? Int == generation, frames.count < AssistantImageLimits.maximumImages,
               let text = event["data"] as? String, let bytes = Data(base64Encoded: text),
               let image = UIImage(data: bytes), let jpeg = AssistantPhotoHandoffEncoder.jpegData(for: image) {
                frames.append(ChatDraftAttachment(data: jpeg, mimeType: "image/jpeg", filename: "angle.jpg"))
            }
        case "error": end("Live session interrupted. Check the chat before retrying.")
        default: break
        }
    }

    static let page = #"""
    <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">
    <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; media-src blob:">
    <style>body{margin:0;background:black}video{width:100%;height:100vh;object-fit:contain}</style>
    <audio autoplay></audio><video muted autoplay playsinline></video>
    <script>
    const post = data => webkit.messageHandlers.live.postMessage(data)
    const preview = document.querySelector('video')
    let pc, channel, mic, camera, sender, stopped = false, epoch = 0, switching = false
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
        camera?.stop()
        if (action === 'stop' && channel?.readyState === 'open') channel.send(JSON.stringify({type:'session.close'}))
        else pc?.close()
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
          if (!stopped && ['failed','closed','disconnected'].includes(pc.connectionState)) post({type:'error'})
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
        if (camera) {
          camera.stop()
          camera = null
          preview.srcObject = null
          await sender.replaceTrack(null)
        } else {
          const stream = await navigator.mediaDevices.getUserMedia({video:{facingMode:{ideal:'environment'}}})
          const next = stream.getVideoTracks()[0]
          if (stopped || camera) return next.stop()
          camera = next
          next.onended = () => {
            if (camera === next && !stopped) {
              camera = null
              preview.srcObject = null
              reportVideo()
            }
          }
          preview.srcObject = stream
          await sender.replaceTrack(camera)
        }
        switching = false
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
    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(camera, name: "live")
        let view = WKWebView(frame: .zero, configuration: config)
        view.isUserInteractionEnabled = false
        camera.attach(view)
        return view
    }
    func updateUIView(_ view: WKWebView, context: Context) {}
    static func dismantleUIView(_ view: WKWebView, coordinator: ()) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "live")
        view.evaluateJavaScript("control('release')")
        view.stopLoading()
    }
}
#endif
