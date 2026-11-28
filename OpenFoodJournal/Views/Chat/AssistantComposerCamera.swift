// OpenFoodJournal — Assistant composer camera (Preview/Debug)
// AGPL-3.0 License
//
// "Take Photo" keeps growing the attachment panel's surface into a camera
// card anchored to the bottom of the app. The shutter freezes the exact
// framed image (the existing CameraController crops to the visible
// preview), and the frozen frame contracts into its draft tile through the
// shared attachment transition coordinator. Nothing is sent or stored until
// the user sends the draft.

import SwiftUI
import UIKit

/// What opened the camera and from where (window coordinates).
struct AssistantComposerCameraRequest: Identifiable {
    let id = UUID()
    let origin: CGRect?
    let originRadius: CGFloat
    let usesSample: Bool
}

/// A capture ready for the composer: an upright snapshot for the
/// contraction and the upload-policy JPEG for the draft.
nonisolated struct AssistantCapturedPhoto: Sendable {
    let snapshot: UIImage
    let jpeg: Data
}

nonisolated enum AssistantComposerCaptureEncoder {
    static func prepare(_ image: UIImage) async -> AssistantCapturedPhoto? {
        await Task.detached(priority: .userInitiated) {
            guard let snapshot = AssistantPhotoHandoffEncoder.redraw(image, maxDimension: 900),
                  let jpeg = AssistantPhotoHandoffEncoder.jpegData(for: image)
            else { return nil }
            return AssistantCapturedPhoto(snapshot: snapshot, jpeg: jpeg)
        }.value
    }
}

/// Clip that interpolates from the panel's rect to the card's bounds.
nonisolated struct AssistantCameraRevealShape: Shape {
    var progress: Double
    let origin: CGRect?
    let startRadius: CGFloat
    let endRadius: CGFloat

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let start = origin ?? rect
        let clip = AssistantCameraReveal.clipRect(origin: start, card: rect, progress: progress)
        let radius = AssistantMorphCurve.lerp(startRadius, endRadius, AssistantMorphCurve.clamp(progress))
        return Path(
            roundedRect: clip,
            cornerRadius: max(0, min(radius, clip.width / 2, clip.height / 2)),
            style: .continuous
        )
    }
}

struct AssistantComposerCameraSurface: View {
    let request: AssistantComposerCameraRequest
    let transition: AssistantAttachmentTransitionCoordinator
    /// Debug demo autoplay presses the shutter through this counter.
    var shutterSignal: Int = 0
    let onCapture: (AssistantCapturedPhoto) -> Void
    let onDismiss: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var camera = CameraController()
    @State private var reveal: Double = 0
    @State private var veilOpacity: Double = 1
    @State private var controlsVisible = false
    @State private var flash: Double = 0
    @State private var frozen: UIImage?
    @State private var isBusy = false
    @State private var isClosing = false
    @State private var isHandingOffCapture = false
    @State private var captureSurfaceHidden = false
    @State private var permissionDenied = false
    @State private var sampleIndex = 0

    private typealias M = AssistantMotionComposerMetrics

    var body: some View {
        GeometryReader { proxy in
            let global = proxy.frame(in: .global)
            let bounds = CGRect(origin: .zero, size: proxy.size)
            let card = AssistantCameraReveal.cardFrame(in: bounds, bottomInset: 15)
            let origin = request.origin.map {
                $0.offsetBy(dx: -global.minX - card.minX, dy: -global.minY - card.minY)
            }

            ZStack(alignment: .topLeading) {
                Color.black
                    // Clear the backdrop before dismissing the cover. Its
                    // system dismissal otherwise carries a dark band down
                    // the screen after the photo has already contracted.
                    .opacity(isClosing || isHandingOffCapture ? 0 : 0.22 * reveal)
                    .contentShape(Rectangle())
                    .onTapGesture { close() }
                    .accessibilityHidden(true)

                cardContent
                    .frame(width: card.width, height: card.height)
                    .clipShape(AssistantCameraRevealShape(
                        progress: reduceMotion ? 1 : reveal,
                        origin: origin,
                        startRadius: request.originRadius,
                        endRadius: M.cameraRadius
                    ))
                    .shadow(color: .black.opacity(0.2 * reveal), radius: 16, y: 10)
                    .opacity(isClosing || captureSurfaceHidden ? 0 : (reduceMotion ? reveal : 1))
                    .scaleEffect(isClosing && !reduceMotion ? 0.95 : 1, anchor: .bottom)
                    .offset(y: isClosing && !reduceMotion ? 20 : 0)
                    .position(x: card.midX, y: card.midY)
            }
        }
        .ignoresSafeArea()
        .onAppear(perform: open)
        .task {
            guard !request.usesSample else { return }
            await camera.setup()
            permissionDenied = camera.permissionDenied
        }
        .onDisappear {
            if !request.usesSample { camera.stop() }
        }
        .onChange(of: shutterSignal) {
            Task { await capture() }
        }
        .accessibilityAction(.escape, close)
    }

    // MARK: Card

    private var cardContent: some View {
        ZStack {
            preview
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()

            if let frozen {
                Image(uiImage: frozen)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .accessibilityHidden(true)
            }

            controls
                .opacity(controlsVisible ? 1 : 0)
                .offset(y: controlsVisible || reduceMotion ? 0 : 6)

            // The panel's face rides on top and dissolves as the clip grows.
            Rectangle()
                .fill(.regularMaterial)
                .opacity(veilOpacity)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            Color.white
                .opacity(flash)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background(Color.black)
        .background {
            AssistantTransitionAnchor(key: .cameraCapture, coordinator: transition)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.camera")
    }

    @ViewBuilder
    private var preview: some View {
        if request.usesSample {
            #if DEBUG
            Image(uiImage: AssistantComposerDemo.sampleImage(index: sampleIndex))
                .resizable()
                .scaledToFill()
                .accessibilityLabel("Sample camera preview")
            #else
            Color.black
            #endif
        } else if permissionDenied {
            VStack(spacing: OFJSpace.s12) {
                Image(systemName: "camera.slash.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.white.opacity(0.7))
                Text("Camera access is off")
                    .font(.headline)
                    .foregroundStyle(.white)
                Text("Allow camera access in Settings to take a photo here.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
                .buttonStyle(.glass)
            }
            .padding(OFJSpace.s24)
        } else {
            CameraPreviewView(
                session: camera.session,
                onVisibleCaptureRectChanged: camera.setVisibleCaptureRect
            )
            .accessibilityLabel("Camera preview")
        }
    }

    private var controls: some View {
        VStack {
            HStack {
                HStack(spacing: OFJSpace.s6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Text(request.usesSample ? "Sample camera" : "Camera")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(.black.opacity(0.45), in: Capsule())
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 15)

            Spacer()

            HStack {
                roundButton(systemImage: "xmark", label: "Cancel camera", identifier: "assistant.camera.cancel") {
                    close()
                }
                Spacer()
                Button {
                    Task { await capture() }
                } label: {
                    Circle()
                        .fill(.white.opacity(0.94))
                        .frame(width: 65, height: 65)
                        .overlay { Circle().strokeBorder(.white.opacity(0.55), lineWidth: 5) }
                        .overlay { Circle().inset(by: 5).strokeBorder(.black.opacity(0.25), lineWidth: 1.5) }
                        .contentShape(.circle)
                }
                .buttonStyle(.plain)
                .disabled(isBusy || (!request.usesSample && (!camera.isReady || permissionDenied)))
                .accessibilityLabel("Capture photo")
                .accessibilityIdentifier("assistant.camera.shutter")
                Spacer()
                if request.usesSample {
                    roundButton(
                        systemImage: "arrow.triangle.2.circlepath",
                        label: "Next sample",
                        identifier: "assistant.camera.next-sample"
                    ) {
                        sampleIndex += 1
                    }
                } else {
                    Color.clear.frame(width: 44, height: 44)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 18)
        }
    }

    private func roundButton(
        systemImage: String,
        label: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.body.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.45), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    // MARK: Actions

    private func open() {
        guard !reduceMotion else {
            withAnimation(.easeInOut(duration: 0.15)) {
                reveal = 1
                veilOpacity = 0
                controlsVisible = true
            }
            return
        }
        withAnimation(AssistantCameraReveal.openCurve) { reveal = 1 }
        withAnimation(.easeOut(duration: 0.2).delay(0.03)) { veilOpacity = 0 }
        withAnimation(.easeOut(duration: 0.17).delay(0.13)) { controlsVisible = true }
    }

    private func close() {
        guard !isBusy, !isClosing else { return }
        isBusy = true
        let duration = reduceMotion ? 0.12 : AssistantCameraReveal.closeDuration
        withAnimation(.easeIn(duration: duration)) {
            isClosing = true
        } completion: {
            onDismiss()
        }
    }

    private func capture() async {
        guard !isBusy, !isClosing else { return }
        isBusy = true
        if !reduceMotion {
            withAnimation(.easeOut(duration: 0.03)) { flash = 0.15 }
            withAnimation(.easeIn(duration: 0.06).delay(0.03)) { flash = 0 }
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        let raw: UIImage?
        if request.usesSample {
            #if DEBUG
            raw = AssistantComposerDemo.sampleImage(index: sampleIndex)
            #else
            raw = nil
            #endif
        } else {
            raw = await camera.capturePhoto()
        }
        guard let raw, let prepared = await AssistantComposerCaptureEncoder.prepare(raw) else {
            isBusy = false
            return
        }
        // Freeze the framed image. Clear the controls and dimming before
        // asking the parent to dismiss the full-screen presentation, so
        // the shrinking snapshot is the only surface left in motion.
        frozen = prepared.snapshot
        withAnimation(.easeOut(duration: 0.10)) {
            controlsVisible = false
            isHandingOffCapture = true
        } completion: {
            // The parent stages the identical snapshot in its overlay and
            // lays out the destination. Only then clear this original
            // surface. Dismiss once that clear has rendered, rather than
            // letting UIKit slide the original photo offscreen underneath
            // the contracting copy.
            onCapture(prepared)
            withAnimation(.easeOut(duration: 0.05)) {
                captureSurfaceHidden = true
            } completion: {
                onDismiss()
            }
        }
    }
}
