// OpenFoodJournal — Lightbox scan review (Preview/Debug)
// AGPL-3.0 License
//
// The post-capture review for Scan Food and Food Label before anything is
// analyzed: one large, rounded, full-bleed photo on a dark stage; a
// horizontally swipeable hero with an angle strip (up to ten photos); an
// optional context field for food photos; a plain-text "Ask Assistant"
// primary action. The only exit is the sheet's
// own swipe-down, signposted by a small centered grip — there is no close
// button. Photos are displayed aspect-filled; the captured image data itself
// is never re-cropped. Nothing here analyzes, sends, or journals.

import SwiftUI
import UIKit

/// A photo held by the scan review. The image is the full captured (or
/// library) photo; only its on-screen presentation is cropped.
struct CapturedScanPhoto: Identifiable {
    let id = UUID()
    let image: UIImage
}

struct ScanLightboxReview: View {
    let mode: ScanMode
    @Binding var photos: [CapturedScanPhoto]
    @Binding var selectedPhotoID: UUID?
    @Binding var context: String
    var isContextFocused: FocusState<Bool>.Binding
    /// Photos whose on-screen copy is currently travelling (capture flight,
    /// Assistant handoff) — hidden here so no photo is ever shown twice.
    let concealedPhotoIDs: Set<UUID>
    let isPreparingHandoff: Bool
    let isLoadingLibrary: Bool
    let transition: AssistantAttachmentTransitionCoordinator
    let onRetake: () -> Void
    let onAddAngle: () -> Void
    let onLibrary: () -> Void
    let onAskAssistant: () -> Void
    let onDismiss: () -> Void
    let onHeroFrame: (CGRect) -> Void
    let onOriginFrames: (_ retake: CGRect, _ addAngle: CGRect) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var pendingUndo: PendingUndo?
    @State private var undoTask: Task<Void, Never>?
    @State private var ghost: CardGhost?
    @State private var retakeFrame: CGRect = .zero
    @State private var addAngleFrame: CGRect = .zero

    private typealias M = ScanLightboxMetrics

    private struct PendingUndo {
        let photo: CapturedScanPhoto
        let index: Int
    }

    /// A short-lived copy over the hero for remove (fades out) and undo
    /// (fades in) while the pager itself jumps without animating.
    private struct CardGhost: Identifiable {
        let id = UUID()
        let photo: CapturedScanPhoto
        let isAppearing: Bool
    }

    var body: some View {
        Group {
            if verticalSizeClass == .compact {
                HStack(spacing: M.sideInset) {
                    VStack(spacing: 0) {
                        topChrome
                        stage
                            .padding(.top, 8)
                            .padding(.leading, M.sideInset)
                            .padding(.bottom, M.sideInset)
                    }
                    ScrollView {
                        tray
                            .padding(.vertical, M.sideInset)
                    }
                    .scrollIndicators(.hidden)
                    .frame(width: M.compactTrayWidth)
                }
                .padding(.trailing, M.sideInset)
            } else {
                VStack(spacing: 0) {
                    topChrome
                    stage
                        .padding(.top, 12)
                        .padding(.horizontal, M.sideInset)
                    tray
                        .padding(.top, 16)
                        .padding(.horizontal, M.sideInset)
                        .padding(.bottom, 4)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        // A fill-cropped photo may extend beyond the sheet. It must never
        // enlarge the foreground layout or move the grabber above its edge.
        .background { ambientBackdrop }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .onChange(of: retakeFrame) { reportOrigins() }
        .onChange(of: addAngleFrame) { reportOrigins() }
        .onDisappear {
            undoTask?.cancel()
            onHeroFrame(.zero)
        }
        // Keep the escape action on the review container, not the primary
        // button. Otherwise SwiftUI can merge the backdrop's much larger
        // accessibility frame into Ask Assistant.
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, onDismiss)
    }

    // MARK: Chrome

    private var topChrome: some View {
        VStack(spacing: 0) {
            grip
            HStack {
                retakeButton
                Spacer(minLength: 0)
            }
            .padding(.horizontal, M.sideInset)
            .frame(height: M.pillHeight)
        }
    }

    /// Visual signpost for the sheet's own interactive swipe-down: vertical
    /// drags move the sheet (a short pull springs back), while horizontal
    /// drags on the hero page between angles. Tapping does nothing;
    /// assistive technologies get an explicit dismiss action.
    private var grip: some View {
        Capsule()
            .fill(.white.opacity(0.42))
            .frame(width: M.gripSize.width, height: M.gripSize.height)
            .frame(width: M.gripHitSize.width, height: 18)
            .padding(.top, 6)
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel("Dismiss scan review")
            .accessibilityHint("Discards these photos and returns to the Journal.")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onDismiss() }
            .accessibilityIdentifier("scan.review.grip")
    }

    private var retakeButton: some View {
        Button {
            hideUndo()
            onRetake()
        } label: {
            HStack(spacing: 7) {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 16, weight: .semibold))
                Text(ScanLightboxRules.retakeTitle(count: photos.count))
                    .font(.callout.weight(.semibold))
            }
            .padding(.leading, 13)
            .padding(.trailing, 16)
            .frame(height: M.pillHeight)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named(M.coordinateSpace))
        } action: { retakeFrame = $0 }
        .disabled(isPreparingHandoff || isLoadingLibrary)
        .accessibilityLabel(ScanLightboxRules.retakeAccessibilityLabel(count: photos.count))
        .accessibilityIdentifier("scan.review.retake")
    }

    // MARK: Stage

    private var stage: some View {
        GeometryReader { proxy in
            let size = M.cardSize(in: proxy.size)
            card(size: size)
                .frame(width: size.width, height: size.height)
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func card(size: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: M.cardRadius, style: .continuous)
        return pager(size: size)
            .overlay {
                if let ghost {
                    ScanLightboxCardGhost(
                        image: ghost.photo.image,
                        isAppearing: ghost.isAppearing,
                        reduceMotion: reduceMotion
                    ) {
                        if self.ghost?.id == ghost.id { self.ghost = nil }
                    }
                    .frame(width: size.width, height: size.height)
                    .allowsHitTesting(false)
                }
            }
            .clipShape(shape)
            .background {
                shape
                    .fill(Color(white: 0.067))
                    .shadow(color: .black.opacity(0.45), radius: 25, y: 20)
            }
            .overlay(alignment: .topTrailing) { removeButton }
            .overlay(alignment: .bottom) { undoToast }
            .background {
                // The exact on-screen hero frame; the Assistant handoff
                // lifts the selected photo from here.
                AssistantTransitionAnchor(key: .scanSource, coordinator: transition)
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(M.coordinateSpace))
            } action: { onHeroFrame($0) }
            .accessibilityElement(children: .contain)
    }

    private func pager(size: CGSize) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: M.pageSpacing) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                    Image(uiImage: photo.image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .clipped()
                        .opacity(isHidden(photo.id) ? 0 : 1)
                        .accessibilityHidden(true)
                        .id(photo.id)
                        .accessibilityIdentifier("scan.review.photo.\(index + 1)")
                }
            }
            .scrollTargetLayout()
        }
        .scrollIndicators(.hidden)
        .scrollTargetBehavior(.viewAligned(limitBehavior: .always))
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .scrollPosition(id: pagerSelection)
        // The lifted hero must match what the pager shows.
        .scrollDisabled(isPreparingHandoff)
        .frame(width: size.width, height: size.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(heroAccessibilityLabel)
        .accessibilityAddTraits(.isImage)
        .accessibilityHint(photos.count > 1 ? "Swipe up or down to change photo." : "")
        .accessibilityAdjustableAction { direction in
            guard let index = selectedIndex else { return }
            switch direction {
            case .increment: select(index: index + 1, animated: false)
            case .decrement: select(index: index - 1, animated: false)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("scan.review.hero")
    }

    @ViewBuilder
    private var removeButton: some View {
        let canRemove = ScanLightboxRules.canRemove(count: photos.count)
        Button(action: removeSelected) {
            Image(systemName: "trash")
                .font(.system(size: 17, weight: .medium))
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(.black.opacity(0.3)).interactive(), in: .circle)
        .padding(12)
        .opacity(canRemove ? 1 : 0)
        .scaleEffect(canRemove || reduceMotion ? 1 : 0.9)
        .animation(.easeOut(duration: 0.18), value: canRemove)
        .allowsHitTesting(canRemove && !isPreparingHandoff && !isLoadingLibrary)
        .accessibilityHidden(!canRemove)
        .accessibilityLabel("Remove this photo")
        .accessibilityIdentifier("scan.review.remove")
    }

    @ViewBuilder
    private var undoToast: some View {
        ZStack {
            if pendingUndo != nil {
                HStack(spacing: 4) {
                    Text("Photo removed")
                        .font(.subheadline)
                    Button("Undo", action: undo)
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.plain)
                        .padding(.horizontal, 13)
                        .frame(height: 36)
                        .background(.white.opacity(0.14), in: Capsule())
                        .contentShape(Capsule())
                        .accessibilityIdentifier("scan.review.undo")
                }
                .padding(.leading, 16)
                .padding(.trailing, 4)
                .frame(height: 44)
                .background(Color(white: 0.11).opacity(0.78), in: Capsule())
                .padding(.bottom, 12)
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .offset(y: 14))
                )
                .accessibilityElement(children: .contain)
            }
        }
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.26), value: pendingUndo != nil)
    }

    // MARK: Tray

    private var tray: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(ScanLightboxRules.stripTitle(mode: mode))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.86))
                Spacer()
                Text(ScanLightboxRules.countLabel(count: photos.count))
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.64))
                    .monospacedDigit()
            }
            .padding(.bottom, 8)
            .accessibilityElement(children: .combine)

            strip

            if mode == .foodPhoto {
                contextField
                    .padding(.top, 20)
            }

            Button("Ask Assistant") {
                hideUndo()
                onAskAssistant()
            }
            .buttonStyle(ScanLightboxPrimaryButtonStyle())
            .disabled(isPreparingHandoff || isLoadingLibrary)
            .padding(.top, mode == .foodPhoto ? 10 : 20)
            .accessibilityHint("Adds these photos to a new Assistant message for review. Nothing is sent automatically.")
            .accessibilityIdentifier("scan.ask-assistant")

        }
    }

    private var strip: some View {
        GlassEffectContainer(spacing: M.stripSpacing) {
            HStack(spacing: M.stripSpacing) {
                // Keep the two action tiles reachable as the thumbnails
                // grow to ten. Only the bounded thumbnail region scrolls.
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: M.stripSpacing) {
                            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                                thumbnail(photo, index: index)
                                    .id(photo.id)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .onChange(of: selectedPhotoID, initial: true) { _, id in
                        if let id { proxy.scrollTo(id) }
                    }
                    .frame(maxWidth: CGFloat(photos.count) * M.thumbnailSize
                           + CGFloat(max(0, photos.count - 1)) * M.stripSpacing)
                    .accessibilityIdentifier("scan.review.thumbnails")
                }
                if ScanLightboxRules.canAddPhoto(count: photos.count) {
                    tile(
                        title: ScanLightboxRules.addTileTitle(mode: mode),
                        systemImage: "camera",
                        identifier: "scan.review.add-angle"
                    ) {
                        hideUndo()
                        onAddAngle()
                    }
                    .onGeometryChange(for: CGRect.self) { proxy in
                        proxy.frame(in: .named(M.coordinateSpace))
                    } action: { addAngleFrame = $0 }
                    .transition(.opacity)

                    tile(title: "Library", systemImage: "photo", identifier: "scan.review.library") {
                        hideUndo()
                        onLibrary()
                    }
                    .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: M.thumbnailSize)
        .disabled(isPreparingHandoff || isLoadingLibrary)
        .animation(
            reduceMotion ? .easeInOut(duration: 0.12) : .timingCurve(0.23, 1, 0.32, 1, duration: 0.24),
            value: photos.map(\.id)
        )
    }

    private func thumbnail(_ photo: CapturedScanPhoto, index: Int) -> some View {
        let isSelected = photo.id == (selectedPhotoID ?? photos.last?.id)
        let shape = RoundedRectangle(cornerRadius: M.thumbnailRadius, style: .continuous)
        return Button {
            select(index: index, animated: true)
        } label: {
            Image(uiImage: photo.image)
                .resizable()
                .scaledToFill()
                .frame(width: M.thumbnailSize, height: M.thumbnailSize)
                .clipShape(shape)
                .opacity(isSelected ? 1 : 0.62)
                .overlay {
                    if isSelected {
                        shape.strokeBorder(.white, lineWidth: 2)
                        RoundedRectangle(cornerRadius: M.thumbnailRadius - 2, style: .continuous)
                            .inset(by: 2)
                            .strokeBorder(.black.opacity(0.45), lineWidth: 2)
                    } else {
                        shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
                    }
                }
                .contentShape(shape)
        }
        .buttonStyle(.plain)
        .background {
            AssistantTransitionAnchor(key: .scanPhoto(photo.id), coordinator: transition)
        }
        .opacity(concealedPhotoIDs.contains(photo.id) ? 0 : 1)
        .animation(.easeOut(duration: 0.16), value: isSelected)
        .accessibilityLabel("Photo \(index + 1) of \(photos.count)")
        .accessibilityAddTraits(isSelected ? [.isSelected, .isImage] : .isImage)
        .accessibilityIdentifier("scan.review.thumbnail.\(index + 1)")
    }

    private func tile(
        title: String,
        systemImage: String,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 18, weight: .regular))
                Text(title)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(.white.opacity(0.92))
            .frame(width: M.tileWidth, height: M.thumbnailSize)
            .contentShape(RoundedRectangle(cornerRadius: M.thumbnailRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: M.thumbnailRadius))
        .accessibilityIdentifier(identifier)
    }

    private var contextField: some View {
        HStack(spacing: 0) {
            TextField(
                "Optional details for the Assistant",
                text: $context,
                prompt: Text("Add details, e.g. \u{201C}walnut shrimp\u{201D}")
                    .foregroundStyle(.white.opacity(0.4))
            )
            .font(.callout)
            .padding(.leading, 18)
            .padding(.trailing, context.isEmpty ? 18 : 6)
            .focused(isContextFocused)
            .submitLabel(.done)
            .onSubmit { isContextFocused.wrappedValue = false }
            .accessibilityIdentifier("scan.review.context")

            if !context.isEmpty {
                Button {
                    context = ""
                    isContextFocused.wrappedValue = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 17))
                        .foregroundStyle(.white.opacity(0.64))
                        .frame(width: 44, height: 44)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(.trailing, 3)
                .accessibilityLabel("Clear details")
            }
        }
        .frame(height: M.fieldHeight)
        .glassEffect(.regular.interactive(), in: .capsule)
        .overlay {
            Capsule()
                .strokeBorder(.white.opacity(isContextFocused.wrappedValue ? 0.34 : 0), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .disabled(isPreparingHandoff || isLoadingLibrary)
    }

    // MARK: Backdrop

    /// A faint, heavily blurred glow of the selected photo *behind* the card
    /// (never inside it), so the dark stage takes on the meal's color.
    private var ambientBackdrop: some View {
        ZStack {
            Color.black
            if let photo = selectedPhoto {
                Image(uiImage: photo.image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 56)
                    .saturation(1.2)
                    .opacity(0.30)
                    .id(photo.id)
                    .transition(.opacity)
            }
            LinearGradient(
                stops: [
                    .init(color: .black.opacity(0.35), location: 0),
                    .init(color: .black.opacity(0.15), location: 0.4),
                    .init(color: .black.opacity(0.55), location: 1),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .animation(.easeOut(duration: 0.32), value: selectedPhoto?.id)
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Selection

    private var selectedIndex: Int? {
        let id = selectedPhotoID ?? photos.last?.id
        return photos.firstIndex { $0.id == id }
    }

    private var selectedPhoto: CapturedScanPhoto? {
        selectedIndex.map { photos[$0] }
    }

    private var heroAccessibilityLabel: String {
        guard let index = selectedIndex else { return "Captured photo" }
        return "Photo \(index + 1) of \(photos.count)"
    }

    /// Drives the pager. User swipes write through; programmatic selection
    /// scrolls with whatever animation the change was made in.
    private var pagerSelection: Binding<UUID?> {
        Binding(
            get: { selectedPhotoID ?? photos.last?.id },
            set: { newValue in
                guard let newValue, newValue != selectedPhotoID else { return }
                selectedPhotoID = newValue
            }
        )
    }

    private func isHidden(_ id: UUID) -> Bool {
        concealedPhotoIDs.contains(id) || (ghost?.isAppearing == true && ghost?.photo.id == id)
    }

    private func select(index: Int, animated: Bool) {
        guard photos.indices.contains(index) else { return }
        let id = photos[index].id
        guard id != selectedPhotoID else { return }
        if animated && !reduceMotion {
            // Apple's critically damped paging spring.
            withAnimation(.spring(response: 0.38, dampingFraction: 1)) { selectedPhotoID = id }
        } else {
            var transaction = Transaction(animation: nil)
            transaction.disablesAnimations = true
            withTransaction(transaction) { selectedPhotoID = id }
        }
        AccessibilityNotification.Announcement("Photo \(index + 1) of \(photos.count)").post()
    }

    // MARK: Remove / Undo

    private func removeSelected() {
        guard !isLoadingLibrary, ScanLightboxRules.canRemove(count: photos.count),
              let index = selectedIndex
        else { return }
        let removed = photos[index]
        // The pager jumps; the strip's own implicit animation closes the gap.
        withTransaction(Transaction(animation: nil)) {
            photos.remove(at: index)
            if let next = ScanLightboxRules.selectionAfterRemoving(index: index, remainingCount: photos.count) {
                selectedPhotoID = photos[next].id
            }
            ghost = CardGhost(photo: removed, isAppearing: false)
        }
        showUndo(PendingUndo(photo: removed, index: index))
        AccessibilityNotification.Announcement("Photo removed. \(photos.count) left. Undo available.").post()
    }

    private func undo() {
        guard let pending = pendingUndo else { return }
        hideUndo()
        guard let index = ScanLightboxRules.restoreIndex(originalIndex: pending.index, currentCount: photos.count),
              !photos.contains(where: { $0.id == pending.photo.id })
        else { return }
        withTransaction(Transaction(animation: nil)) {
            photos.insert(pending.photo, at: index)
            selectedPhotoID = pending.photo.id
            ghost = CardGhost(photo: pending.photo, isAppearing: true)
        }
        AccessibilityNotification.Announcement("Photo restored. Photo \(index + 1) of \(photos.count).").post()
    }

    private func showUndo(_ undo: PendingUndo) {
        pendingUndo = undo
        undoTask?.cancel()
        undoTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            pendingUndo = nil
        }
    }

    private func hideUndo() {
        undoTask?.cancel()
        undoTask = nil
        pendingUndo = nil
    }

    private func reportOrigins() {
        onOriginFrames(retakeFrame, addAngleFrame)
    }
}

// MARK: - Pieces

/// Solid accent capsule with a plain text label — no icon, emoji, or glyph.
private struct ScanLightboxPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: ScanLightboxMetrics.primaryHeight)
            .background {
                Capsule()
                    .fill(Color.accentColor)
                    .overlay { Capsule().fill(.black.opacity(configuration.isPressed ? 0.12 : 0)) }
                    .shadow(color: Color.accentColor.opacity(0.22), radius: 9, y: 6)
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.6)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.14), value: configuration.isPressed)
    }
}

/// Fades a copy of the hero out (remove) or in (undo) over the card.
private struct ScanLightboxCardGhost: View {
    let image: UIImage
    let isAppearing: Bool
    let reduceMotion: Bool
    let onFinish: () -> Void

    @State private var isComplete = false

    var body: some View {
        let visible = isAppearing ? isComplete : !isComplete
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .clipped()
            .opacity(visible ? 1 : 0)
            .scaleEffect(visible || reduceMotion ? 1 : 0.94)
            .accessibilityHidden(true)
            .onAppear {
                let duration = reduceMotion ? 0.15 : (isAppearing ? 0.24 : 0.22)
                withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: duration)) {
                    isComplete = true
                } completion: {
                    onFinish()
                }
            }
    }
}

// MARK: - Capture flight

/// A frozen capture on its way from the viewfinder to the hero card.
struct ScanCaptureFlight: Equatable {
    let photoID: UUID
    let image: UIImage
    /// The viewfinder frame at the moment of capture (Lightbox space).
    let source: CGRect
    var hasStarted = false

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.photoID == rhs.photoID && lhs.hasStarted == rhs.hasStarted
    }
}

/// The travelling clip: an aspect-filled copy of the full photo whose box,
/// crop and corner radius are pure functions of `progress`. At 0 it is
/// pixel-identical to the frozen viewfinder; at 1 it is the hero.
struct ScanCaptureFlightLayer: View, Animatable {
    let image: UIImage
    let source: CGRect
    /// Read live, so a hero that settles a frame late is still met exactly.
    let target: CGRect
    let targetRadius: CGFloat
    var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let frame = ScanLightboxCaptureMotion.frame(from: source, to: target, progress: progress)
        let radius = ScanLightboxCaptureMotion.cornerRadius(from: 0, to: targetRadius, progress: progress)
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: frame.width, height: frame.height)
            .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
            .position(x: frame.midX, y: frame.midY)
    }
}
