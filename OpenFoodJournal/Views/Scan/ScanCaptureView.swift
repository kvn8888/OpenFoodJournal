// Macros — Food Journaling App
// AGPL-3.0 License

import SwiftUI
import SwiftData
import AVFoundation
import Combine
import ImageIO
import PhotosUI
import Vision

struct ScanCaptureView: View {
    var logDate: Date = .now

    var body: some View {
        #if DEBUG
        // The Add Angle screenshot uses the real Lightbox on the existing
        // Debug-only synthetic camera, not the inert controls-only fixture.
        if ScreenshotConfiguration.isEnabled && !ScanLightboxDemo.isActive {
            ScreenshotScanCaptureView()
        } else {
            LiveScanCaptureView(logDate: logDate)
        }
        #else
        LiveScanCaptureView(logDate: logDate)
        #endif
    }
}

#if DEBUG
/// Exercises the production controls without constructing CameraController,
/// requesting permissions, opening Photos, or submitting an image for analysis.
private struct ScreenshotScanCaptureView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mode = ScanMode.foodPhoto
    @State private var zoom = CameraZoomLevel.one
    @State private var torchOn = false

    var body: some View {
        ZStack {
            Color.white
                .ignoresSafeArea()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("White camera preview for screenshots")
                .accessibilityIdentifier("scan.screenshot-preview")

            ScanCameraControls(
                mode: $mode,
                zoomLevel: zoom,
                availableZoomLevels: CameraZoomLevel.allCases,
                torchOn: torchOn,
                torchAvailable: true,
                canRetry: false,
                isBusy: false,
                onExit: { dismiss() },
                onRetry: {},
                onZoom: { zoom = $0 },
                onTorch: { torchOn.toggle() },
                onCapture: {},
                onLibrary: {}
            )
        }
    }
}
#endif

private struct LiveScanCaptureView: View {
    @Environment(NutritionStore.self) private var nutritionStore
    @Environment(ScanService.self) private var scanService
    @Environment(OpenFoodFactsService.self) private var offService
    @Environment(AppNavigationRouter.self) private var navigation
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss

    /// The date the scanned entry will be logged to (passed from DailyLogView)
    var logDate: Date = .now

    @AppStorage("scan.useProModel") private var useProModel: Bool = false

    @State private var mode: ScanMode = .foodPhoto
    @State private var cameraPermissionDenied = false
    @State private var showPhotoPicker = false
    @State private var photoSelections: [PhotosPickerItem] = []
    @State private var photoLoadToken: UUID?

    // After capture/selection, holds the photos for the review and prompt step.
    @State private var capturedPhotos: [CapturedScanPhoto] = []
    @State private var selectedPhotoID: CapturedScanPhoto.ID?
    @State private var isCapturingAdditionalPhoto = false
    @State private var promptText = ""
    @FocusState private var isPromptFocused: Bool

    // CameraController manages the AVCaptureSession lifetime
    @StateObject private var camera = CameraController()

    // Barcode scanning state
    private struct BarcodeReview: Identifiable {
        let id: String
        let product: OFFProduct?
        let allowsContribution: Bool
    }
    @State private var barcodeReview: BarcodeReview?
    @State private var isLookingUpBarcode = false

    // Preview-lane Assistant handoff state
    /// Non-nil while photos are being encoded for the Assistant. Retake or a
    /// mode change clears it, so a stale encode can never hand off photos the
    /// user already discarded.
    @State private var assistantHandoffToken: UUID?
    @State private var assistantHandoffError: String?
    @State private var captureFeedbackCount = 0
    @State private var showCaptureFlash = false

    // Lightbox review (Scan Food and Food Label)
    /// Non-nil while the camera is open over existing photos (Add Angle or
    /// Retake). The photos stay untouched until the shutter fires.
    @State private var lightboxCamera: ScanLightboxCameraIntent?
    /// 0: the review covers the camera. 1: the camera hole is fully open.
    @State private var cameraReveal: Double = 0
    @State private var cameraRevealOrigin: CGRect = .zero
    @State private var cameraRevealOriginRadius: CGFloat = 0
    @State private var cameraCloseToken: UUID?
    @State private var viewfinderFrame: CGRect = .zero
    @State private var heroFrame: CGRect = .zero
    @State private var retakeOrigin: CGRect = .zero
    @State private var addAngleOrigin: CGRect = .zero
    @State private var captureFlight: ScanCaptureFlight?
    @State private var captureFlightProgress: Double = 0
    /// Review photos lifted into the Assistant transition layer; hidden here
    /// while the scan sheet slides away so nothing is shown twice.
    @State private var handoffConcealedPhotoIDs: Set<UUID> = []
    @State private var isCapturing = false
    @Environment(\.displayScale) private var displayScale
    #if DEBUG
    @State private var demoSampleIndex = 0
    #endif

    var body: some View {
        ZStack {
            if cameraPermissionDenied && !usesDemoCamera {
                CameraPermissionView()
            }

            if usesLightboxReview && !capturedPhotos.isEmpty {
                // Keep the home-indicator area dark during review. This
                // independent cover fades fully away as the camera opens.
                Color.black
                    .ignoresSafeArea(.container)
                    .opacity(1 - cameraReveal)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                lightboxReview
                    .transition(.opacity)

                if let intent = lightboxCamera {
                    cameraOverlay
                        .overlay(alignment: .top) { cameraIntentChip(intent) }
                        .opacity(ScanLightboxCameraReveal.controlsOpacity(progress: cameraReveal))
                }
            } else if !capturedPhotos.isEmpty && !isCapturingAdditionalPhoto {
                // After capturing/selecting photos, show confirmation with prompt field
                promptOverlay
                    .transition(.opacity)
            } else {
                // Camera UI overlay — only visible after mode selected, before capture
                cameraOverlay
                    .transition(.opacity)
            }

            // Error banner — show scan errors or OFF lookup errors
            if let error = scanService.error {
                VStack {
                    Spacer()
                    Text(error.localizedDescription)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding()
                        .glassEffect(.regular.tint(.red.opacity(0.4)), in: .rect(cornerRadius: 16))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 120)
                }
            }

            if let offError = offService.errorMessage {
                VStack {
                    Spacer()
                    Text(offError)
                        .font(.subheadline)
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding()
                        .glassEffect(.regular.tint(.red.opacity(0.4)), in: .rect(cornerRadius: 16))
                        .padding(.horizontal, 24)
                        .padding(.bottom, 120)
                }
            }

            // Loading overlay for barcode lookups
            if isLookingUpBarcode {
                VStack(spacing: 12) {
                    ProgressView()
                        .tint(.white)
                    Text("Looking up product…")
                        .font(.subheadline)
                        .foregroundStyle(.white)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.5))
            }

            // Shutter acknowledgement for the Assistant handoff lane: a soft
            // flash (skipped with Reduce Motion) plus a light haptic.
            if showCaptureFlash {
                Color.white
                    .opacity(0.35)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if cameraPermissionDenied && !usesDemoCamera {
                Color.black.ignoresSafeArea()
            } else {
                viewfinder
            }
        }
        .coordinateSpace(.named(ScanLightboxMetrics.coordinateSpace))
        // The frozen capture travelling from the viewfinder to the hero.
        // Above everything (including the shutter flash) and never hittable.
        .overlay { captureFlightLayer }
        .sensoryFeedback(.impact(weight: .light), trigger: captureFeedbackCount)
        // The sheet's own swipe-down is the Lightbox exit; hold it while a
        // flight or handoff owns the photos, or while the camera is open
        // over them (its X returns to the review instead).
        .interactiveDismissDisabled(!ScanLightboxRules.allowsInteractiveDismiss(
            isCaptureFlightActive: captureFlight != nil,
            isPreparingHandoff: assistantHandoffToken != nil,
            isCameraOpenOverPhotos: lightboxCamera != nil
        ))
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { isPromptFocused = false }
            }
        }
        .task {
            guard !usesDemoCamera else { return }
            await camera.setup()
            if camera.permissionDenied {
                cameraPermissionDenied = true
            }
        }
        #if DEBUG
        .task {
            await runLightboxDemoAutoplayIfNeeded()
        }
        #endif
        .onChange(of: heroFrame) {
            startCaptureFlightIfReady()
        }
        .task(id: captureFlight?.photoID) {
            // A hero that never reports a frame must not strand the photo
            // in the air: reveal it in place.
            guard let id = captureFlight?.photoID else { return }
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled, captureFlight?.photoID == id, captureFlight?.hasStarted == false else { return }
            finishCaptureFlight(id)
        }
        .onDisappear {
            assistantHandoffToken = nil
            photoLoadToken = nil
            camera.stop()
        }
        .alert("Could not attach photos", isPresented: Binding(
            get: { assistantHandoffError != nil },
            set: { if !$0 { assistantHandoffError = nil } }
        )) {
            Button("OK", role: .cancel) { assistantHandoffError = nil }
        } message: {
            Text(assistantHandoffError ?? "")
        }
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $photoSelections,
            maxSelectionCount: max(1, pickerSelectionLimit),
            selectionBehavior: .ordered,
            matching: .images
        )
        .onChange(of: photoSelections) { _, newItems in
            loadLibraryPhotos(newItems)
        }
        // Sheet for barcode lookup results — pre-fills ManualEntryView with OFF product data
        .sheet(item: $barcodeReview) { review in
            ManualEntryView(defaultDate: logDate, barcode: review.id, product: review.product,
                            allowsContribution: review.allowsContribution)
        }
    }

    // MARK: - Camera Overlay

    /// The live camera is also the mode-selection screen. This keeps all three
    /// capture paths one tap away without duplicating a separate chooser.
    private var cameraOverlay: some View {
        ScanCameraControls(
            mode: $mode,
            zoomLevel: camera.zoomLevel,
            availableZoomLevels: camera.availableZoomLevels,
            torchOn: camera.torchOn,
            torchAvailable: camera.isTorchAvailable,
            // Retrying a previous scan would discard photos under review.
            canRetry: !AssistantScanHandoffFeature.isEnabled() && scanService.lastSubmittedScan != nil,
            isBusy: scanService.isScanning || photoLoadToken != nil || (usesLightboxReview && isCapturing) || !(usesDemoCamera || camera.isReady),
            onExit: exitCamera,
            onRetry: retryLastScan,
            onZoom: camera.setZoom,
            onTorch: camera.toggleTorch,
            onCapture: { Task { await capture() } },
            onLibrary: openLibrary
        )
        .onChange(of: mode) {
            resetCapturedPhotos()
        }
    }

    // MARK: - Prompt Overlay

    /// Shown after capture/selection. Displays the selected photo and the full
    /// set of angles before sending them to Gemini together.
    private var promptOverlay: some View {
        ZStack {
            // Dim the camera preview behind
            Color.black.opacity(0.7)
                .ignoresSafeArea()

            VStack(spacing: 20) {
                // Photo preview
                if let photo = selectedCapturedPhoto {
                    Image(uiImage: photo.image)
                        .resizable()
                        .scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: Self.reviewPhotoCornerRadius))
                        .frame(maxHeight: supportsMultiplePhotos ? 230 : 300)
                        .padding(.horizontal, 24)
                }

                if supportsMultiplePhotos {
                    VStack(spacing: 12) {
                        HStack {
                            Text("\(capturedPhotos.count) of \(ScanService.maxImagesPerScan) photos")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)

                            Spacer()

                            if capturedPhotos.count > 1 {
                                Button {
                                    removeSelectedPhoto()
                                } label: {
                                    Image(systemName: "trash")
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.glass)
                                .accessibilityLabel("Remove selected photo")
                            }
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(Array(capturedPhotos.enumerated()), id: \.element.id) { index, photo in
                                    Button {
                                        selectedPhotoID = photo.id
                                    } label: {
                                        Image(uiImage: photo.image)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 64, height: 64)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 8)
                                                    .stroke(photo.id == selectedPhotoID ? .white : .clear, lineWidth: 2)
                                            }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Photo \(index + 1)")
                                }
                            }
                        }

                        if canAddAnotherPhoto {
                            HStack(spacing: 12) {
                                Button {
                                    withAnimation { isCapturingAdditionalPhoto = true }
                                } label: {
                                    Label("Add Angle", systemImage: "camera")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glass)

                                Button {
                                    showPhotoPicker = true
                                } label: {
                                    Label("Library", systemImage: "photo.on.rectangle")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.glass)
                            }
                        }
                    }
                    .padding(.horizontal, 32)
                    .disabled(assistantHandoffToken != nil)
                }

                // Optional prompt — only shown for food photos, not label scans.
                // Label scans extract structured data from the nutrition facts panel;
                // extra context would just confuse the OCR model.
                if mode == .foodPhoto {
                    HStack(spacing: 8) {
                        TextField("Add context, e.g. \"walnut shrimp\"", text: $promptText)
                            .font(.subheadline)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .focused($isPromptFocused)
                            .submitLabel(.done)
                            .onSubmit { isPromptFocused = false }
                        if !promptText.isEmpty {
                            Button {
                                promptText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.white.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                            .padding(.trailing, 8)
                        }
                    }
                    .glassEffect(in: .capsule)
                    .padding(.horizontal, 32)
                    .disabled(assistantHandoffToken != nil)
                }

                // Action buttons
                HStack(spacing: 16) {
                    // Retake — go back to camera
                    Button {
                        withAnimation {
                            resetCapturedPhotos()
                        }
                    } label: {
                        Text(capturedPhotos.count > 1 ? "Start Over" : "Retake")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glass)

                    if mode == .barcode {
                        // Barcode mode — detect barcode from photo, look up on OFF
                        Button {
                            if let photo = selectedCapturedPhoto {
                                Task { await detectAndLookupBarcode(from: photo.image) }
                            }
                        } label: {
                            Label("Look Up", systemImage: "barcode.viewfinder")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(isLookingUpBarcode)
                    } else {
                        // Label/Food Photo mode — send to Gemini
                        Button {
                            startLegacyAnalysis()
                        } label: {
                            Label(analyzeButtonTitle, systemImage: "wand.and.sparkles")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glassProminent)
                    }
                }
                .padding(.horizontal, 32)
            }
        }
    }

    // MARK: - Lightbox Review

    /// Scan Food and Food Label use the Lightbox review and the Assistant
    /// handoff when enabled. Barcode keeps the legacy overlay.
    private var usesLightboxReview: Bool { assistantHandoffEnabled }

    /// Synthetic, network-free camera for the Debug Lightbox demo.
    private var usesDemoCamera: Bool { ScanLightboxDemo.isActive }

    /// The full-bleed viewfinder. Its measured frame is where a frozen
    /// capture starts its flight; the still is cropped to exactly this view.
    private var viewfinder: some View {
        Group {
            #if DEBUG
            if usesDemoCamera {
                Image(uiImage: AssistantComposerDemo.sampleImage(index: demoSampleIndex))
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .accessibilityLabel("Sample camera preview")
            } else {
                CameraPreviewView(
                    session: camera.session,
                    onVisibleCaptureRectChanged: camera.setVisibleCaptureRect
                )
            }
            #else
            CameraPreviewView(
                session: camera.session,
                onVisibleCaptureRectChanged: camera.setVisibleCaptureRect
            )
            #endif
        }
        .ignoresSafeArea()
        // The camera is behind the review rather than an accessible sibling
        // while reviewing: its aspect-filled image can exceed the screen.
        .accessibilityHidden(usesLightboxReview && !capturedPhotos.isEmpty && lightboxCamera == nil)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named(ScanLightboxMetrics.coordinateSpace))
        } action: { frame in
            viewfinderFrame = frame
        }
    }

    private var lightboxReview: some View {
        ScanLightboxReview(
            mode: mode,
            photos: $capturedPhotos,
            selectedPhotoID: $selectedPhotoID,
            context: $promptText,
            isContextFocused: $isPromptFocused,
            concealedPhotoIDs: lightboxConcealedPhotoIDs,
            isPreparingHandoff: assistantHandoffToken != nil,
            isLoadingLibrary: photoLoadToken != nil,
            transition: navigation.attachmentTransition,
            onRetake: { openLightboxCamera(.retake) },
            onAddAngle: { openLightboxCamera(.addAngle) },
            onLibrary: openLibrary,
            onAskAssistant: handOffToAssistant,
            onDismiss: { dismiss() },
            onHeroFrame: { heroFrame = $0 },
            onOriginFrames: { retake, addAngle in
                retakeOrigin = retake
                addAngleOrigin = addAngle
            }
        )
        // Add Angle / Retake: the live camera opens through a hole that
        // grows from the control that asked for it.
        .mask {
            if reduceMotion {
                Rectangle().padding(-4_000)
            } else {
                GeometryReader { proxy in
                    ScanLightboxCameraRevealMask(
                        progress: cameraReveal,
                        origin: cameraRevealOrigin,
                        originRadius: cameraRevealOriginRadius,
                        viewfinder: viewfinderFrame,
                        reviewFrame: proxy.frame(in: .named(ScanLightboxMetrics.coordinateSpace)),
                        safeArea: proxy.safeAreaInsets
                    )
                    .fill(style: FillStyle(eoFill: true))
                }
            }
        }
        .opacity(reduceMotion ? 1 - cameraReveal : 1)
        .allowsHitTesting(lightboxCamera == nil && captureFlight == nil)
        .accessibilityHidden(lightboxCamera != nil)
    }

    private var lightboxConcealedPhotoIDs: Set<UUID> {
        var ids = handoffConcealedPhotoIDs
        if let captureFlight { ids.insert(captureFlight.photoID) }
        return ids
    }

    @ViewBuilder
    private var captureFlightLayer: some View {
        if let flight = captureFlight {
            ScanCaptureFlightLayer(
                image: flight.image,
                source: flight.source,
                target: AssistantAttachmentFlightPlan.isUsable(heroFrame) ? heroFrame : flight.source,
                targetRadius: ScanLightboxMetrics.cardRadius,
                progress: captureFlightProgress
            )
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func cameraIntentChip(_ intent: ScanLightboxCameraIntent) -> some View {
        let chip = ScanLightboxRules.cameraChip(intent: intent, count: capturedPhotos.count, mode: mode)
        return Text(chip.text)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(chip.isWarning ? Color(red: 1, green: 0.82, blue: 0.54) : .white)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .glassEffect(
                .regular.tint(chip.isWarning ? Color.orange.opacity(0.3) : Color.black.opacity(0.2)),
                in: .capsule
            )
            .padding(.top, OFJLayout.cameraTopBarInset + (OFJLayout.cameraTopControlSize - 32) / 2)
            .accessibilityIdentifier("scan.camera.intent")
    }

    private func exitCamera() {
        photoLoadToken = nil
        if lightboxCamera != nil {
            closeLightboxCamera()
        } else {
            dismiss()
        }
    }

    private func openLibrary() {
        guard photoLoadToken == nil, !isCapturing, assistantHandoffToken == nil, pickerSelectionLimit > 0 else { return }
        #if DEBUG
        if usesDemoCamera {
            addDemoLibraryPhoto()
            return
        }
        #endif
        showPhotoPicker = true
    }

    /// Opens the live camera over the review without touching the photos.
    private func openLightboxCamera(_ intent: ScanLightboxCameraIntent) {
        guard lightboxCamera == nil, captureFlight == nil, assistantHandoffToken == nil,
              photoLoadToken == nil else { return }
        if intent == .addAngle, !ScanLightboxRules.canAddPhoto(count: capturedPhotos.count) { return }
        isPromptFocused = false
        cameraCloseToken = nil
        cameraRevealOrigin = intent == .retake ? retakeOrigin : addAngleOrigin
        cameraRevealOriginRadius = intent == .retake
            ? ScanLightboxMetrics.pillHeight / 2
            : ScanLightboxMetrics.thumbnailRadius
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            lightboxCamera = intent
            cameraReveal = 0
        }
        withAnimation(reduceMotion ? .easeInOut(duration: 0.18) : ScanLightboxCameraReveal.openCurve) {
            cameraReveal = 1
        }
    }

    /// Cancel: the camera folds back into its control; photos are unchanged.
    private func closeLightboxCamera() {
        guard lightboxCamera != nil, cameraCloseToken == nil else { return }
        let token = UUID()
        cameraCloseToken = token
        withAnimation(reduceMotion ? .easeInOut(duration: 0.16) : ScanLightboxCameraReveal.closeCurve) {
            cameraReveal = 0
        } completion: {
            guard cameraCloseToken == token else { return }
            cameraCloseToken = nil
            lightboxCamera = nil
        }
    }

    /// Shutter in the Lightbox: the review is laid out instantly behind the
    /// frozen frame, the new hero is concealed, and the frame flies into it.
    private func presentLightboxCapture(_ image: UIImage) {
        let intent = lightboxCamera
        if intent != .retake, !ScanLightboxRules.canAddPhoto(count: capturedPhotos.count) {
            closeLightboxCamera()
            return
        }
        let photo = CapturedScanPhoto(image: image)
        let flies = !reduceMotion && AssistantAttachmentFlightPlan.isUsable(viewfinderFrame)
        var transaction = Transaction(animation: flies ? nil : .easeInOut(duration: 0.2))
        transaction.disablesAnimations = flies
        withTransaction(transaction) {
            if intent == .retake {
                // Retake / Start Over replaces every photo and the context.
                capturedPhotos = [photo]
                promptText = ""
            } else {
                capturedPhotos.append(photo)
            }
            selectedPhotoID = photo.id
            cameraCloseToken = nil
            lightboxCamera = nil
            cameraReveal = 0
            isCapturingAdditionalPhoto = false
            if flies {
                captureFlightProgress = 0
                captureFlight = ScanCaptureFlight(photoID: photo.id, image: image, source: viewfinderFrame)
            }
        }
        startCaptureFlightIfReady()
        AccessibilityNotification.Announcement(
            intent == .retake
                ? "Photo retaken. Details cleared."
                : "Photo \(capturedPhotos.count) of \(capturedPhotos.count) added."
        ).post()
    }

    private func startCaptureFlightIfReady() {
        guard let flight = captureFlight, !flight.hasStarted,
              AssistantAttachmentFlightPlan.isUsable(heroFrame)
        else { return }
        captureFlight?.hasStarted = true
        let id = flight.photoID
        // Linear in time: the sampled path already carries its own easing.
        withAnimation(.linear(duration: ScanLightboxCaptureMotion.duration)) {
            captureFlightProgress = 1
        } completion: {
            finishCaptureFlight(id)
        }
    }

    /// The copy is exactly on the hero: swap to the real photo in the same
    /// frame (no fade), so there is never a duplicate or an empty card.
    private func finishCaptureFlight(_ id: UUID) {
        guard captureFlight?.photoID == id else { return }
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            captureFlight = nil
            captureFlightProgress = 0
        }
    }

    private func loadLibraryPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photoSelections = []
        guard photoLoadToken == nil, items.count <= pickerSelectionLimit else {
            assistantHandoffError = "Choose only the remaining photo slots."
            return
        }
        let token = UUID()
        photoLoadToken = token
        let isLightbox = usesLightboxReview
        let replaces = isLightbox && lightboxCamera == .retake
        Task {
            defer {
                if photoLoadToken == token { photoLoadToken = nil }
            }
            var images: [UIImage] = []
            for item in items {
                guard photoLoadToken == token else { return }
                // Load in selection order and downsample before retaining each
                // image. Do not decode ten full-resolution library originals.
                guard let data = try? await item.loadTransferable(type: Data.self) else {
                    if photoLoadToken == token {
                        assistantHandoffError = "Could not load every selected photo. Your existing photos are unchanged."
                    }
                    return
                }
                let image = await Task.detached(priority: .userInitiated) {
                    isLightbox ? AssistantImageLimits.reviewImage(from: data) : UIImage(data: data)
                }.value
                guard photoLoadToken == token else { return }
                guard let image else {
                    assistantHandoffError = "Could not load every selected photo. Your existing photos are unchanged."
                    return
                }
                images.append(image)
            }
            guard photoLoadToken == token, images.count <= pickerSelectionLimit else { return }
            if isLightbox {
                addLightboxLibraryPhotos(images, replacing: replaces)
            } else {
                withAnimation {
                    for image in images { addCapturedPhoto(image) }
                }
            }
        }
    }

    /// Commit the complete ordered library batch once it is ready. A retake
    /// never clears the previous review if any selected image cannot be loaded.
    private func addLightboxLibraryPhotos(_ images: [UIImage], replacing: Bool) {
        let baseCount = replacing ? 0 : capturedPhotos.count
        guard !images.isEmpty, baseCount + images.count <= ScanLightboxMetrics.maximumPhotos else { return }
        let photos = images.map { CapturedScanPhoto(image: $0) }
        let wasCameraOpen = lightboxCamera != nil
        // Retake has always replaced the set with a short ease-in-out;
        // adding angles keeps the existing spring (or Reduce Motion fade).
        withAnimation(replacing || reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.38, dampingFraction: 1)) {
            if replacing {
                capturedPhotos = photos
                promptText = ""
            } else {
                capturedPhotos.append(contentsOf: photos)
            }
            selectedPhotoID = photos.last?.id
            if wasCameraOpen { cameraReveal = 0 }
        }
        if wasCameraOpen {
            cameraCloseToken = nil
            lightboxCamera = nil
        }
        isCapturingAdditionalPhoto = false
    }

    // MARK: - Analysis / Assistant Handoff

    private static let reviewPhotoCornerRadius: CGFloat = 16

    /// The two photo modes use the Assistant handoff when enabled. Barcode
    /// keeps its direct Open Food Facts lookup in every build.
    private var assistantHandoffEnabled: Bool {
        AssistantScanHandoffFeature.isEnabled() && AssistantScanHandoffSource(scanMode: mode) != nil
    }

    /// The legacy production path: background Gemini scan → ScanResultCard.
    private func startLegacyAnalysis() {
        isPromptFocused = false
        #if DEBUG
        // The demo never reaches a provider.
        if usesDemoCamera {
            dismiss()
            return
        }
        #endif
        let prompt = promptText.isEmpty ? nil : promptText
        scanService.scanInBackground(
            images: capturedPhotos.map(\.image),
            mode: mode,
            prompt: prompt,
            useProModel: useProModel
        )
        dismiss()
    }

    /// Encodes the photos once (stable attachment IDs), lifts the visible
    /// hero and every other angle into the shared-element layer, stages the
    /// handoff, and only then dismisses. No scan request, network call, or
    /// journal write happens. A rejected or failed handoff keeps the photos
    /// and the context exactly as they were.
    private func handOffToAssistant() {
        guard assistantHandoffToken == nil,
              captureFlight == nil,
              lightboxCamera == nil,
              photoLoadToken == nil,
              let source = AssistantScanHandoffSource(scanMode: mode),
              !capturedPhotos.isEmpty
        else { return }
        guard capturedPhotos.count <= navigation.assistantRemainingImageSlots else {
            assistantHandoffError = "The Assistant composer does not have room for all these photos. Remove a photo here or free up space in the Assistant draft."
            return
        }
        let token = UUID()
        assistantHandoffToken = token
        // The hero grows back while the keyboard hides; lift it only once
        // that layout has settled so the copy matches what is on screen.
        let keyboardSettles = isPromptFocused
            ? ContinuousClock.now.advanced(by: .milliseconds(380))
            : nil
        isPromptFocused = false

        let photoIDs = capturedPhotos.map(\.id)
        let images = capturedPhotos.map(\.image)
        let leadIndex = capturedPhotos.firstIndex { $0.id == selectedCapturedPhoto?.id } ?? 0
        let leadDimension = AssistantPhotoHandoffEncoder.leadSnapshotDimension(
            imageSize: images[leadIndex].size,
            displaySize: heroFrame.size,
            displayScale: displayScale
        )
        let context = mode == .foodPhoto ? promptText : nil
        let logDate = logDate

        Task {
            let payload = await AssistantPhotoHandoffEncoder.prepare(
                images: images,
                leadIndex: leadIndex,
                leadSnapshotDimension: leadDimension
            )
            if let keyboardSettles {
                try? await Task.sleep(until: keyboardSettles)
            }
            guard assistantHandoffToken == token else { return }
            guard payload.attachments.count == images.count else {
                assistantHandoffToken = nil
                assistantHandoffError = "One or more photos could not be prepared. Your captured photos are still here; please try again."
                return
            }
            let handoff = AssistantPhotoHandoff(
                source: source,
                attachments: payload.attachments,
                leadAttachmentID: payload.leadAttachmentID,
                logDate: logDate,
                userContext: context
            )
            guard navigation.openAssistant(withPhotos: handoff) else {
                assistantHandoffToken = nil
                assistantHandoffError = "The Assistant composer is busy or does not have room for all these photos. Your photos are still here."
                return
            }
            // The hero flies from the card; every other angle from its own
            // thumbnail. Attachment order matches photo order.
            let sources = payload.attachments.enumerated().compactMap { index, attachment -> AssistantTransitionFlightSource? in
                guard photoIDs.indices.contains(index),
                      let snapshot = payload.transitionSnapshots[attachment.id]
                else { return nil }
                let isLead = attachment.id == payload.leadAttachmentID
                return AssistantTransitionFlightSource(
                    attachmentID: attachment.id,
                    snapshot: snapshot,
                    anchor: isLead ? .scanSource : .scanPhoto(photoIDs[index]),
                    cornerRadius: isLead ? ScanLightboxMetrics.cardRadius : ScanLightboxMetrics.thumbnailRadius
                )
            }
            let lifted = navigation.attachmentTransition.stage(
                handoffID: handoff.id,
                sources: sources,
                motion: .momentum
            )
            if lifted {
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    handoffConcealedPhotoIDs = Set(photoIDs)
                }
            }
            dismiss()
        }
    }

    private func playCaptureFeedback() {
        guard assistantHandoffEnabled else { return }
        captureFeedbackCount += 1
        guard !reduceMotion else { return }
        withAnimation(.easeOut(duration: 0.06)) { showCaptureFlash = true }
        Task {
            try? await Task.sleep(for: .milliseconds(90))
            withAnimation(.easeIn(duration: 0.18)) { showCaptureFlash = false }
        }
    }

    // MARK: - Capture

    /// Takes a photo and transitions to the review step.
    private func capture() async {
        guard !scanService.isScanning, !isCapturing, captureFlight == nil, photoLoadToken == nil else { return }
        guard usesDemoCamera || camera.isReady else { return }
        guard !usesLightboxReview || lightboxCamera == .retake ||
                ScanLightboxRules.canAddPhoto(count: capturedPhotos.count) else { return }
        let captureMode = mode
        let captureIntent = lightboxCamera
        isCapturing = true
        defer { isCapturing = false }
        if usesLightboxReview {
            // Acknowledge the shutter press itself, not the later still.
            playCaptureFeedback()
        }
        let image = await captureStill()
        guard let image, mode == captureMode, lightboxCamera == captureIntent, cameraCloseToken == nil else { return }
        if usesLightboxReview {
            // The crop is already fixed by CameraController at shutter time.
            // Resize only, never re-crop; bound retained review pixels as the
            // angle count grows, without lowering the 1200px upload quality.
            let review = await Task.detached(priority: .userInitiated) {
                AssistantPhotoHandoffEncoder.redraw(image, maxDimension: AssistantImageLimits.maximumReviewDimension)
            }.value
            guard let review, mode == captureMode, lightboxCamera == captureIntent, cameraCloseToken == nil else { return }
            presentLightboxCapture(review)
        } else {
            playCaptureFeedback()
            withAnimation { addCapturedPhoto(image) }
        }
    }

    private func captureStill() async -> UIImage? {
        #if DEBUG
        if usesDemoCamera {
            return demoCapture()
        }
        #endif
        return await camera.capturePhoto()
    }

    // MARK: - Captured Photos

    private var selectedCapturedPhoto: CapturedScanPhoto? {
        capturedPhotos.first(where: { $0.id == selectedPhotoID }) ?? capturedPhotos.last
    }

    private var supportsMultiplePhotos: Bool {
        mode == .label || mode == .foodPhoto
    }

    private var canAddAnotherPhoto: Bool {
        supportsMultiplePhotos && capturedPhotos.count < ScanService.maxImagesPerScan
    }

    private var pickerSelectionLimit: Int {
        guard supportsMultiplePhotos else { return 1 }
        if usesLightboxReview && lightboxCamera == .retake {
            return ScanService.maxImagesPerScan
        }
        return max(0, ScanService.maxImagesPerScan - capturedPhotos.count)
    }

    private var analyzeButtonTitle: String {
        capturedPhotos.count > 1 ? "Analyze \(capturedPhotos.count) Photos" : "Analyze"
    }

    private func addCapturedPhoto(_ image: UIImage) {
        let photo = CapturedScanPhoto(image: image)
        if supportsMultiplePhotos {
            guard capturedPhotos.count < ScanService.maxImagesPerScan else { return }
            capturedPhotos.append(photo)
        } else {
            capturedPhotos = [photo]
        }
        selectedPhotoID = photo.id
        isCapturingAdditionalPhoto = false
    }

    private func removeSelectedPhoto() {
        guard let selectedPhotoID else { return }
        capturedPhotos.removeAll(where: { $0.id == selectedPhotoID })
        self.selectedPhotoID = capturedPhotos.last?.id
    }

    private func resetCapturedPhotos() {
        assistantHandoffToken = nil
        photoLoadToken = nil
        capturedPhotos.removeAll()
        selectedPhotoID = nil
        isCapturingAdditionalPhoto = false
        promptText = ""
        lightboxCamera = nil
        cameraCloseToken = nil
        cameraReveal = 0
        captureFlight = nil
        captureFlightProgress = 0
        handoffConcealedPhotoIDs = []
    }

    private func retryLastScan() {
        guard scanService.lastSubmittedScan != nil else { return }
        scanService.redoLastScanInBackground()
        dismiss()
    }

    // MARK: - Debug demo

    #if DEBUG
    /// The synthetic viewfinder shows the sample aspect-filled; the "still"
    /// is that exact visible crop, like `CameraPreviewCrop` on a device.
    private func demoCapture() -> UIImage? {
        let sample = AssistantComposerDemo.sampleImage(index: demoSampleIndex)
        demoSampleIndex += 1
        guard let cgImage = sample.cgImage else { return sample }
        let crop = ScanLightboxRules.aspectFillCrop(
            imageSize: CGSize(width: cgImage.width, height: cgImage.height),
            viewportSize: viewfinderFrame.size
        )
        guard let cropped = cgImage.cropping(to: crop) else { return sample }
        return UIImage(cgImage: cropped)
    }

    private func addDemoLibraryPhoto() {
        let image = AssistantComposerDemo.sampleImage(index: demoSampleIndex)
        demoSampleIndex += 1
        addLightboxLibraryPhotos([image], replacing: usesLightboxReview && lightboxCamera == .retake)
    }

    /// Presses the same handlers a person would: capture → add an angle →
    /// add from the library → pick the first angle → type context → Ask.
    private func runLightboxDemoAutoplayIfNeeded() async {
        guard ScanLightboxDemo.mode == .autoplay, usesLightboxReview else { return }
        func pause(_ milliseconds: Int) async -> Bool {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            return !Task.isCancelled
        }
        guard await pause(1_600) else { return }
        await capture()
        guard await pause(1_600) else { return }
        openLightboxCamera(.addAngle)
        guard await pause(1_300) else { return }
        await capture()
        guard await pause(1_500) else { return }
        addDemoLibraryPhoto()
        guard await pause(1_200) else { return }
        if let first = capturedPhotos.first?.id {
            withAnimation(.spring(response: 0.38, dampingFraction: 1)) { selectedPhotoID = first }
        }
        guard await pause(1_000) else { return }
        if mode == .foodPhoto {
            for character in "Chicken katsu with rice" {
                promptText.append(character)
                guard await pause(45) else { return }
            }
        }
        guard await pause(900) else { return }
        handOffToAssistant()
    }
    #endif

    // MARK: - Barcode Detection

    /// Detects a barcode from the captured image using Vision framework,
    /// then looks up the product on Open Food Facts.
    /// If found, opens ManualEntryView pre-filled with the product data.
    private func detectAndLookupBarcode(from image: UIImage) async {
        guard let cgImage = image.cgImage else {
            offService.errorMessage = "Could not process image"
            return
        }

        isLookingUpBarcode = true
        defer { isLookingUpBarcode = false }

        // Step 1: Detect barcodes using Vision framework
        let request = VNDetectBarcodesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])

        do {
            try handler.perform([request])
        } catch {
            offService.errorMessage = "Barcode detection failed"
            return
        }

        // Get the first detected barcode's payload
        guard let observations = request.results,
              let firstBarcode = observations.first,
              let barcodeValue = firstBarcode.payloadStringValue,
              !barcodeValue.isEmpty else {
            offService.errorMessage = "No barcode detected in the photo. Try again with the barcode clearly visible."
            return
        }

        do {
            let product = try await offService.lookupBarcode(barcodeValue)
            barcodeReview = BarcodeReview(id: barcodeValue, product: product,
                allowsContribution: firstBarcode.symbology != .upce && OFFLabelUpload.isGTIN(barcodeValue))
        } catch OFFLookupError.invalidBarcode {
            offService.errorMessage = "Scan the numeric barcode on the package."
        } catch {
            offService.errorMessage = "Couldn’t reach Open Food Facts. Try scanning again."
        }
    }
}

/// The scan camera deliberately exposes three predictable system-style steps.
/// 0.5× swaps to the physical ultra-wide input; 1× and 2× share the physical
/// wide input, with 2× applying a 2.0 device zoom factor. The session never
/// holds a virtual multi-camera input or more than one physical lens at once.
enum CameraZoomLevel: Double, CaseIterable, Identifiable, Sendable {
    case half = 0.5
    case one = 1.0
    case two = 2.0

    var id: Double { rawValue }

    var displayLabel: String {
        switch self {
        case .half: "0.5×"
        case .one: "1×"
        case .two: "2×"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .half: "Set camera zoom to 0.5 times"
        case .one: "Set camera zoom to 1 time"
        case .two: "Set camera zoom to 2 times"
        }
    }

    var deviceZoomFactor: CGFloat {
        self == .two ? 2 : 1
    }
}

// MARK: - Camera Permission View

private struct CameraPermissionView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "camera.slash.fill")
                .font(.system(size: 48))
                .foregroundStyle(.white.opacity(0.6))
            Text("Camera Access Required")
                .font(.title3)
                .fontWeight(.semibold)
                .foregroundStyle(.white)
            Text("Enable camera access in Settings to scan nutrition labels and food.")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)

            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            }
            .buttonStyle(.glassProminent)
            .padding(.top, 8)
        }
    }
}

// MARK: - CameraController

/// UI-facing camera state. Session graph work runs on `sessionQueue` because
/// `AVCaptureSession.startRunning()` / `stopRunning()` block for hundreds of
/// milliseconds and must not freeze the scan sheet on the main actor.
@MainActor
final class CameraController: NSObject, ObservableObject {
    @Published var isReady = false
    @Published var torchOn = false
    @Published var permissionDenied = false
    @Published private(set) var zoomLevel = CameraZoomLevel.one
    @Published private(set) var availableZoomLevels: [CameraZoomLevel] = [.one]
    @Published private(set) var isTorchAvailable = false

    var session: AVCaptureSession { graph.session }

    private let graph = CameraSessionGraph()
    private let sessionQueue = DispatchQueue(label: "k3vnc.openfoodjournal.camera.session")
    private var visibleCaptureCrop = CameraPreviewCrop.fullFrame
    private var pendingPhotoCapture: PendingPhotoCapture?

    private struct PendingPhotoCapture {
        let crop: CameraPreviewCrop
        let continuation: CheckedContinuation<UIImage?, Never>
    }

    func setup() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            break
        case .notDetermined:
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            if !granted { permissionDenied = true; return }
        default:
            permissionDenied = true
            return
        }

        let graph = self.graph
        let initialZoom = zoomLevel
        let snapshot = await withCheckedContinuation { continuation in
            sessionQueue.async {
                continuation.resume(returning: graph.start(initialZoom: initialZoom))
            }
        }
        availableZoomLevels = snapshot.availableZoomLevels
        zoomLevel = snapshot.zoomLevel
        isTorchAvailable = snapshot.isTorchAvailable
        isReady = snapshot.started
    }

    func stop() {
        if let pendingPhotoCapture {
            pendingPhotoCapture.continuation.resume(returning: nil)
            self.pendingPhotoCapture = nil
        }
        let graph = self.graph
        sessionQueue.async {
            graph.stop()
        }
    }

    func setVisibleCaptureRect(_ rect: CGRect) {
        visibleCaptureCrop = CameraPreviewCrop(normalizedRect: rect)
    }

    func toggleTorch() {
        let graph = self.graph
        let shouldEnable = !torchOn
        sessionQueue.async {
            let enabled = graph.setTorch(shouldEnable)
            Task { @MainActor in
                self.torchOn = enabled
            }
        }
    }

    func setZoom(_ level: CameraZoomLevel) {
        guard availableZoomLevels.contains(level) else { return }
        let graph = self.graph
        let torchOn = self.torchOn
        sessionQueue.async {
            graph.setZoom(level, torchOn: torchOn)
            let zoom = graph.zoomLevel
            let torchAvailable = graph.isTorchAvailable
            Task { @MainActor in
                self.zoomLevel = zoom
                self.isTorchAvailable = torchAvailable
                if !torchAvailable { self.torchOn = false }
            }
        }
    }

    func capturePhoto() async -> UIImage? {
        await withCheckedContinuation { continuation in
            guard pendingPhotoCapture == nil else {
                continuation.resume(returning: nil)
                return
            }

            pendingPhotoCapture = PendingPhotoCapture(
                crop: visibleCaptureCrop,
                continuation: continuation
            )
            let output = graph.photoOutput
            sessionQueue.async {
                output.capturePhoto(with: AVCapturePhotoSettings(), delegate: self)
            }
        }
    }
}

/// Capture graph owned by `CameraController`. `@unchecked Sendable` because
/// every mutation is serialized on the controller's session queue.
private final class CameraSessionGraph: @unchecked Sendable {
    let session = AVCaptureSession()
    let photoOutput = AVCapturePhotoOutput()
    private(set) var zoomLevel = CameraZoomLevel.one
    private(set) var availableZoomLevels: [CameraZoomLevel] = [.one]
    private var currentVideoInput: AVCaptureDeviceInput?
    private var activeDevice: AVCaptureDevice?

    var isTorchAvailable: Bool { activeDevice?.hasTorch ?? false }

    struct StartSnapshot: Sendable {
        var started: Bool
        var zoomLevel: CameraZoomLevel
        var availableZoomLevels: [CameraZoomLevel]
        var isTorchAvailable: Bool
    }

    func start(initialZoom: CameraZoomLevel) -> StartSnapshot {
        session.beginConfiguration()
        session.sessionPreset = .photo
        if session.canAddOutput(photoOutput) { session.addOutput(photoOutput) }
        session.commitConfiguration()

        refreshAvailableZoomLevels()
        if !availableZoomLevels.contains(initialZoom) {
            zoomLevel = availableZoomLevels.contains(.one) ? .one : availableZoomLevels[0]
        } else {
            zoomLevel = initialZoom
        }

        let started = configureVideoInput(for: zoomLevel, torchOn: false)
        if started {
            session.startRunning()
        }
        return StartSnapshot(
            started: started && session.isRunning,
            zoomLevel: zoomLevel,
            availableZoomLevels: availableZoomLevels,
            isTorchAvailable: isTorchAvailable
        )
    }

    func stop() {
        if session.isRunning { session.stopRunning() }
    }

    @discardableResult
    func setTorch(_ enabled: Bool) -> Bool {
        guard let device = activeDevice, device.hasTorch else { return false }
        do {
            try device.lockForConfiguration()
            device.torchMode = enabled ? .on : .off
            device.unlockForConfiguration()
            return enabled
        } catch {
            return false
        }
    }

    func setZoom(_ level: CameraZoomLevel, torchOn: Bool) {
        guard availableZoomLevels.contains(level) else { return }
        guard let targetDevice = device(for: level) else { return }

        if activeDevice?.uniqueID == targetDevice.uniqueID {
            applyZoom(level, to: targetDevice, torchOn: torchOn)
            return
        }

        _ = configureVideoInput(for: level, torchOn: torchOn)
    }

    private func refreshAvailableZoomLevels() {
        var levels: [CameraZoomLevel] = []
        if device(for: .half) != nil { levels.append(.half) }
        if let wide = device(for: .one) {
            levels.append(.one)
            if wide.maxAvailableVideoZoomFactor >= CameraZoomLevel.two.deviceZoomFactor {
                levels.append(.two)
            }
        }
        availableZoomLevels = levels.isEmpty ? [.one] : levels
    }

    private func configureVideoInput(for level: CameraZoomLevel, torchOn: Bool) -> Bool {
        guard let device = device(for: level),
              let input = try? AVCaptureDeviceInput(device: device)
        else { return false }

        session.beginConfiguration()
        if let currentVideoInput {
            session.removeInput(currentVideoInput)
        }

        guard session.canAddInput(input) else {
            if let currentVideoInput, session.canAddInput(currentVideoInput) {
                session.addInput(currentVideoInput)
            }
            session.commitConfiguration()
            return false
        }

        session.addInput(input)
        currentVideoInput = input
        activeDevice = device
        session.commitConfiguration()

        applyZoom(level, to: device, torchOn: torchOn)
        return true
    }

    private func device(for level: CameraZoomLevel) -> AVCaptureDevice? {
        switch level {
        case .half:
            AVCaptureDevice.default(.builtInUltraWideCamera, for: .video, position: .back)
        case .one, .two:
            AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        }
    }

    private func applyZoom(_ level: CameraZoomLevel, to device: AVCaptureDevice, torchOn: Bool) {
        let factor = min(
            max(level.deviceZoomFactor, device.minAvailableVideoZoomFactor),
            device.maxAvailableVideoZoomFactor
        )
        do {
            try device.lockForConfiguration()
            device.videoZoomFactor = factor
            if torchOn, device.hasTorch {
                device.torchMode = .on
            }
            device.unlockForConfiguration()
            zoomLevel = level
        } catch {
            return
        }
    }
}

// MARK: - AVCapturePhotoCaptureDelegate

extension CameraController: AVCapturePhotoCaptureDelegate {
    nonisolated func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: Error?
    ) {
        let capturedImage = error == nil ? photo.cgImageRepresentation() : nil
        let orientationValue = (
            photo.metadata[String(kCGImagePropertyOrientation)] as? NSNumber
        )?.uint32Value ?? 1

        Task { @MainActor [weak self] in
            guard let self, let pendingPhotoCapture = self.pendingPhotoCapture else {
                return
            }
            self.pendingPhotoCapture = nil

            guard let capturedImage,
                  let pixelRect = pendingPhotoCapture.crop.pixelRect(
                    forWidth: capturedImage.width,
                    height: capturedImage.height
                  ),
                  let croppedImage = capturedImage.cropping(to: pixelRect)
            else {
                pendingPhotoCapture.continuation.resume(returning: nil)
                return
            }

            let image = UIImage(
                cgImage: croppedImage,
                scale: 1,
                orientation: UIImage.Orientation(exifOrientation: orientationValue)
            )
            pendingPhotoCapture.continuation.resume(returning: image)
        }
    }
}

private extension UIImage.Orientation {
    /// EXIF orientation values do not share UIKit's raw-value ordering.
    init(exifOrientation: UInt32) {
        switch exifOrientation {
        case 2: self = .upMirrored
        case 3: self = .down
        case 4: self = .downMirrored
        case 5: self = .leftMirrored
        case 6: self = .right
        case 7: self = .rightMirrored
        case 8: self = .left
        default: self = .up
        }
    }
}

#Preview {
    ScanCaptureView()
        .environment(NutritionStore(modelContext: ModelContainer.preview.mainContext))
        .environment(ScanService())
        .environment(OpenFoodFactsService())
        .environment(AppNavigationRouter())
}
