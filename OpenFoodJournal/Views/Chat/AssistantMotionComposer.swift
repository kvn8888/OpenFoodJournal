// OpenFoodJournal — Assistant motion composer (Preview/Debug)
// AGPL-3.0 License
//
// A compact resting composer that expands into separate editing and action
// rows, with a portrait photo strip, a `+` control whose own surface grows
// into the attachment panel, and draft elements that keep their identity
// when sent. The text field keeps one stable identity in every state (the
// controls are arranged by one custom Layout), so focus and the cursor
// never drop while the surface changes shape.

import SwiftUI
import UIKit

// MARK: - Non-observed frame store

/// Live frames of composer elements in the stage coordinate space. Written on
/// every geometry change; deliberately not observable so measuring never
/// re-renders the conversation.
@MainActor
final class AssistantComposerFrameStore {
    var addButton: CGRect = .zero
    var textField: CGRect = .zero
    var stageGlobalOrigin: CGPoint = .zero
    var tiles: [UUID: CGRect] = [:]
}

// MARK: - Controls layout

/// Arranges `[+, field, mode, primary]`.
/// Compact: one row — `+ | field | primary?`.
/// Expanded: the field spans row one; `+`, mode, and primary sit on row two.
nonisolated struct AssistantComposerControlsLayout: Layout {
    var isExpanded: Bool
    var showsPrimary: Bool

    typealias M = AssistantMotionComposerMetrics

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: frames(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = frames(width: bounds.width, subviews: subviews)
        for (index, frame) in plan.rects.enumerated() where index < subviews.count {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height)
            )
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> (rects: [CGRect], height: CGFloat) {
        guard subviews.count == 4 else { return ([], M.controlSize) }
        let control = M.controlSize
        let model = subviews[2].sizeThatFits(.unspecified)
        if isExpanded {
            let fieldHeight = max(36, subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
            let rowY = fieldHeight + M.rowSpacing
            let add = M.expandedAddSize
            return ([
                CGRect(x: 0, y: rowY + (control - add) / 2, width: add, height: add),
                CGRect(x: 0, y: 0, width: width, height: fieldHeight),
                CGRect(x: add + 7, y: rowY + (control - model.height) / 2, width: model.width, height: model.height),
                CGRect(x: width - control, y: rowY, width: control, height: control),
            ], rowY + control)
        }
        let trailing = showsPrimary ? control + 6 : 0
        let fieldWidth = max(40, width - control - 6 - trailing)
        let fieldHeight = subviews[1].sizeThatFits(ProposedViewSize(width: fieldWidth, height: nil)).height
        let rowHeight = max(42, fieldHeight)
        return ([
            CGRect(x: 0, y: (rowHeight - control) / 2, width: control, height: control),
            CGRect(x: control + 6, y: (rowHeight - fieldHeight) / 2, width: fieldWidth, height: fieldHeight),
            CGRect(x: control + 6, y: (rowHeight - model.height) / 2, width: model.width, height: model.height),
            CGRect(x: width - control, y: (rowHeight - control) / 2, width: control, height: control),
        ], rowHeight)
    }
}

// MARK: - Composer

struct AssistantMotionComposer: View {
    @Binding var draft: String
    var inputFocused: Binding<Bool>
    let attachments: [ChatDraftAttachment]
    let scanContext: AssistantComposerScanContext?
    let isExpanded: Bool
    let isEditing: Bool
    let isStreaming: Bool
    let conversationIdentity: UUID?
    let capabilities: AssistantComposerCapabilities
    let canSend: Bool
    let hidesAddControl: Bool
    let isMenuOpen: Bool
    let softensAttachments: Bool
    let modelPreference: ChatModelPreference
    let isModelPanelOpen: Bool
    let transition: AssistantAttachmentTransitionCoordinator
    let images: AssistantComposerImageCache
    let frames: AssistantComposerFrameStore
    let textController: AssistantComposerTextController
    /// Nil hides Save as Prompt from the field's edit menu.
    let onSavePrompt: ((String) -> Void)?
    let onAddButtonFrame: (CGRect) -> Void
    let onToggleMenu: () -> Void
    let onToggleModelMode: () -> Void
    let menuExperiment: AssistantComposerMenuExperiment
    let attachmentOptions: [AssistantAttachmentMenuOption]
    let onNativeAttachment: (AssistantAttachmentMenuOption.Action) -> Void
    let onNativeMode: (ChatModelPreference) -> Void
    let onRemove: (ChatDraftAttachment) -> Void
    let onSend: () -> Void
    let onStop: () -> Void
    let onCancelEdit: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.ofjAccentTheme) private var accentTheme
    @Namespace private var experimentNamespace
    @State private var attachmentPopover = false
    @State private var modelPopover = false

    private typealias M = AssistantMotionComposerMetrics

    private var showsPrimary: Bool { isStreaming || canSend }

    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s8) {
            if isEditing {
                editingHeader
                    .transition(contentTransition)
            }

            if !attachments.isEmpty {
                AssistantMotionAttachmentStrip(
                    attachments: attachments,
                    scanContext: scanContext,
                    transition: transition,
                    images: images,
                    isSoftened: softensAttachments,
                    onRemove: onRemove,
                    onTileFrame: { id, frame in frames.tiles[id] = frame }
                )
                // Sending replaces the entire strip with its travelling
                // copies immediately. A removal fade would leave a second
                // set of thumbnails sliding down with the collapsing dock.
                // The surrounding layout still springs to its compact size.
                .transition(.asymmetric(insertion: contentTransition, removal: .identity))
            }

            AssistantComposerControlsLayout(isExpanded: isExpanded, showsPrimary: showsPrimary) {
                addButton
                textField
                modelChip
                primaryButton
            }
        }
        .padding(isExpanded
            ? EdgeInsets(top: 10, leading: 10, bottom: 8, trailing: 10)
            : EdgeInsets(top: 5, leading: 6, bottom: 5, trailing: 6))
        .frame(minHeight: M.compactHeight)
        .background {
            let radius = isExpanded ? M.expandedRadius : M.compactRadius
            Color.clear
                .glassEffect(.regular, in: .rect(cornerRadius: radius, style: .continuous))
        }
        .contentShape(.rect(cornerRadius: isExpanded ? M.expandedRadius : M.compactRadius, style: .continuous))
        .onTapGesture {
            // Tapping the surface around the controls edits the message.
            if !isStreaming && !inputFocused.wrappedValue { inputFocused.wrappedValue = true }
        }
        // The attachment strip and its empty space belong to the editor too.
        // Keep the window's outside-tap recognizer from ending this edit.
        .ofjPreservesKeyboardFocus()
        .animation(surfaceAnimation, value: isExpanded)
        .animation(surfaceAnimation, value: showsPrimary)
        .animation(surfaceAnimation, value: attachments.map(\.id))
        .animation(surfaceAnimation, value: isEditing)
        .onChange(of: conversationIdentity) {
            attachmentPopover = false
            modelPopover = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.composer")
    }

    // MARK: Pieces

    private var editingHeader: some View {
        HStack(spacing: OFJSpace.s8) {
            Label("Editing message", systemImage: "pencil")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button("Cancel", action: onCancelEdit)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, OFJSpace.s8)
                .frame(minHeight: OFJLayout.minimumHitTarget)
                .contentShape(Capsule())
                .ofjPreservesKeyboardFocus()
        }
        .padding(.leading, OFJSpace.s4)
        .accessibilityIdentifier("assistant.editing-message")
    }

    private var addButton: some View {
        Group {
            switch menuExperiment {
            case .custom:
                Button(action: onToggleMenu) { addLabel }
            case .nativeMenu:
                Menu {
                    ForEach(attachmentOptions) { option in
                        Button {
                            onNativeAttachment(option.action)
                        } label: {
                            Label(option.title, systemImage: option.systemImage)
                        }
                        .disabled(!option.isEnabled)
                        .accessibilityIdentifier(option.identifier)
                    }
                } label: {
                    addLabel
                }
                .menuIndicator(.hidden)
            case .sourceBeforeGlass, .sourceAfterGlass:
                experimentSource(
                    Button {
                        modelPopover = false
                        attachmentPopover = true
                    } label: { addLabel },
                    id: "composer.add",
                    shape: Circle()
                )
                .popover(isPresented: $attachmentPopover) {
                    attachmentPopoverContent
                        .presentationCompactAdaptation(.popover)
                }
            }
        }
        .buttonStyle(.plain)
        // The custom surface takes over the control's pixels while open.
        .opacity(hidesAddControl && menuExperiment == .custom ? 0 : 1)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .named(AssistantComposerStage.coordinateSpace))
        } action: { frame in
            frames.addButton = frame
            onAddButtonFrame(frame)
        }
        .ofjPreservesKeyboardFocus()
        .disabled(isStreaming || !capabilities.attachments)
        .opacity(capabilities.attachments ? 1 : 0.35)
        .accessibilityLabel(capabilities.attachments ? (isMenuOpen ? "Close attachment menu" : "Add attachment") : "Attachments unavailable in Temporary Chat")
        .accessibilityAddTraits(isMenuOpen ? .isSelected : [])
        .accessibilityIdentifier("assistant.attach")
    }

    private var addLabel: some View {
        Image(systemName: "plus")
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.circle)
    }

    @ViewBuilder
    private func experimentSource<V: View, S: Shape>(_ control: V, id: String, shape: S) -> some View {
        // Compare the two modifier orders on the same real popover. This is
        // not a documented guarantee that arbitrary overlays get menu morphs.
        if menuExperiment == .sourceBeforeGlass {
            control
                .matchedTransitionSource(id: id, in: experimentNamespace)
                .glassEffect(.regular.interactive(), in: shape)
        } else {
            control
                .glassEffect(.regular.interactive(), in: shape)
                .matchedTransitionSource(id: id, in: experimentNamespace)
        }
    }

    private var attachmentPopoverContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(attachmentOptions) { option in
                Button {
                    attachmentPopover = false
                    onNativeAttachment(option.action)
                } label: {
                    HStack(spacing: 16) {
                        AssistantAttachmentBadge(symbol: option.systemImage, enabled: option.isEnabled)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(option.title).font(.body.weight(.medium))
                            Text(option.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 66)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(!option.isEnabled)
                .accessibilityIdentifier(option.identifier)
            }
        }
        .padding(14)
        .frame(idealWidth: M.panelWidth)
    }

    private var textField: some View {
        AssistantComposerTextView(
            text: $draft,
            isFocused: inputFocused,
            placeholder: "Ask about your nutrition…",
            tint: UIColor(accentTheme.accentColor),
            conversationIdentity: conversationIdentity,
            controller: textController,
            onSavePrompt: onSavePrompt
        )
            .overlay(alignment: .topLeading) {
                if draft.isEmpty {
                    Text("Ask about your nutrition…")
                        .foregroundStyle(Color(uiColor: .placeholderText))
                        .lineLimit(1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(AssistantComposerStage.coordinateSpace))
            } action: { frame in
                frames.textField = frame
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 9)
            .accessibilityIdentifier("assistant.input")
    }

    private var modelChip: some View {
        Group {
            switch menuExperiment {
            case .custom:
                Button(action: onToggleModelMode) { modelChipLabel }
                    .anchorPreference(key: AssistantModelChipAnchor.self, value: .bounds) { $0 }
            case .nativeMenu:
                Menu {
                    ForEach(ChatModelPreference.allCases) { mode in
                        Button {
                            onNativeMode(mode)
                        } label: {
                            Label(mode.displayName, systemImage: mode == modelPreference ? "checkmark" : mode.composerSymbol)
                        }
                        .accessibilityIdentifier("assistant.model-mode.\(mode.rawValue)")
                    }
                } label: { modelChipLabel }
                .menuIndicator(.hidden)
            case .sourceBeforeGlass, .sourceAfterGlass:
                experimentSource(
                    Button {
                        attachmentPopover = false
                        modelPopover = true
                    } label: { modelChipLabel },
                    id: "composer.mode",
                    shape: Capsule()
                )
                .popover(isPresented: $modelPopover) {
                    AssistantModelModePanel(selection: modelPreference) { mode in
                        modelPopover = false
                        onNativeMode(mode)
                    }
                    .padding(8)
                    .frame(idealWidth: 280)
                    .presentationCompactAdaptation(.popover)
                }
            }
        }
        .buttonStyle(.plain)
        .opacity(isExpanded && !isStreaming && !isModelPanelOpen ? 1 : 0)
        .allowsHitTesting(isExpanded && !isStreaming && capabilities.modelSelection)
        .disabled(!capabilities.modelSelection)
        .opacity(capabilities.modelSelection ? 1 : 0.5)
        .accessibilityHidden(!isExpanded || isStreaming)
        .ofjPreservesKeyboardFocus()
        .accessibilityLabel("Assistant mode, \(modelPreference.displayName)")
        .accessibilityHint(capabilities.modelSelection ? "Choose between Fast and Smart reasoning modes" : "Temporary Chat uses the model selected at entry.")
        .accessibilityIdentifier("assistant.model-mode")
    }

    private var modelChipLabel: some View {
        AssistantModeTriggerLabel(selection: modelPreference)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(Capsule())
    }

    @ViewBuilder
    private var primaryButton: some View {
        if isStreaming {
            Button(action: onStop) {
                Image(systemName: "stop.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.accentColor.mix(with: .black, by: 0.28), in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
            .accessibilityLabel("Stop Assistant")
            .accessibilityIdentifier("assistant.stop")
        } else {
            Button(action: onSend) {
                Image(systemName: "arrow.up")
                    .font(.body.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.accentColor, in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .disabled(!canSend)
            // Expanded keeps the slot so the action row does not reflow;
            // compact gives the space back to the field.
            .opacity(canSend ? 1 : 0)
            .allowsHitTesting(canSend)
            .accessibilityHidden(!canSend)
            .transition(.opacity.combined(with: .scale(scale: 0.8)))
            .accessibilityLabel("Send message")
            .accessibilityIdentifier("assistant.send")
        }
    }

    private var surfaceAnimation: Animation? {
        OFJMotion.resolved(OFJMotion.composerSurfaceSpring, reduceMotion: reduceMotion)
    }

    private var contentTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom))
    }
}

// MARK: - Attachment strip

struct AssistantMotionAttachmentStrip: View {
    let attachments: [ChatDraftAttachment]
    let scanContext: AssistantComposerScanContext?
    let transition: AssistantAttachmentTransitionCoordinator
    let images: AssistantComposerImageCache
    var isSoftened: Bool = false
    let onRemove: (ChatDraftAttachment) -> Void
    let onTileFrame: (UUID, CGRect) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let imageIDs = attachments.filter(\.isImage).map(\.id)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: OFJSpace.s8) {
                ForEach(attachments) { attachment in
                    AssistantMotionAttachmentTile(
                        attachment: attachment,
                        imagePosition: imageIDs.firstIndex(of: attachment.id).map { $0 + 1 },
                        imageCount: imageIDs.count,
                        scanSource: scanContext?.attachmentIDs.contains(attachment.id) == true
                            ? scanContext?.source : nil,
                        isConcealed: transition.conceals(attachment.id),
                        transition: transition,
                        images: images,
                        onRemove: { onRemove(attachment) },
                        onFrame: { onTileFrame(attachment.id, $0) }
                    )
                    .transition(tileTransition)
                }
            }
            .padding(.vertical, 1)
        }
        // Keep a long (up to ten-image) strip inside the composer viewport.
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .blur(radius: isSoftened && !reduceTransparency && !reduceMotion ? 1.8 : 0)
        .opacity(isSoftened ? 0.85 : 1)
        .animation(OFJMotion.resolved(OFJMotion.softnessTransition, reduceMotion: reduceMotion), value: isSoftened)
        .accessibilityIdentifier("assistant.attachments")
    }

    private var tileTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.95)).combined(with: .offset(y: 8)),
            removal: .opacity.combined(with: .scale(scale: 0.92)).combined(with: .offset(y: 2))
        )
    }
}

private struct AssistantMotionAttachmentTile: View {
    let attachment: ChatDraftAttachment
    let imagePosition: Int?
    let imageCount: Int
    let scanSource: AssistantScanHandoffSource?
    let isConcealed: Bool
    let transition: AssistantAttachmentTransitionCoordinator
    let images: AssistantComposerImageCache
    let onRemove: () -> Void
    let onFrame: (CGRect) -> Void

    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: UIImage?
    @State private var pixelSize: CGSize?

    private typealias M = AssistantMotionComposerMetrics

    init(
        attachment: ChatDraftAttachment,
        imagePosition: Int?,
        imageCount: Int,
        scanSource: AssistantScanHandoffSource?,
        isConcealed: Bool,
        transition: AssistantAttachmentTransitionCoordinator,
        images: AssistantComposerImageCache,
        onRemove: @escaping () -> Void,
        onFrame: @escaping (CGRect) -> Void
    ) {
        self.attachment = attachment
        self.imagePosition = imagePosition
        self.imageCount = imageCount
        self.scanSource = scanSource
        self.isConcealed = isConcealed
        self.transition = transition
        self.images = images
        self.onRemove = onRemove
        self.onFrame = onFrame
        let cached = images.entry(for: attachment.id)
        _thumbnail = State(initialValue: cached?.thumbnail)
        _pixelSize = State(initialValue: cached?.pixelSize
            ?? (attachment.isImage ? AssistantImageGeometry.pixelSize(of: attachment.data) : nil))
    }

    private var size: CGSize {
        attachment.isImage
            ? AssistantImageGeometry.tileSize(for: pixelSize)
            : CGSize(width: 102, height: M.tileHeight)
    }

    var body: some View {
        content
            .frame(width: size.width, height: size.height)
            .clipShape(.rect(cornerRadius: M.tileRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: M.tileRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
            .overlay(alignment: .bottomLeading) {
                if let scanSource {
                    Image(systemName: scanSource.symbol)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(OFJSpace.s4)
                        .background(.black.opacity(0.45), in: .circle)
                        .padding(OFJSpace.s6)
                        .accessibilityHidden(true)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(attachment.isImage ? .isImage : [])
            .accessibilityAction(named: "Remove", onRemove)
            .overlay(alignment: .topTrailing) {
                removeButton
            }
            // Conceal before attaching the anchor so the UIKit probe keeps a
            // valid frame while a landing copy covers the tile.
            .opacity(isConcealed ? 0 : 1)
            .background {
                if attachment.isImage {
                    AssistantTransitionAnchor(key: .composerAttachment(attachment.id), coordinator: transition)
                }
            }
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(AssistantComposerStage.coordinateSpace))
            } action: { frame in
                onFrame(frame)
            }
            .task(id: attachment.id) {
                guard attachment.isImage, thumbnail == nil else { return }
                if let entry = await images.load(id: attachment.id, data: attachment.data, displayScale: displayScale) {
                    thumbnail = entry.thumbnail
                    pixelSize = entry.pixelSize
                }
            }
    }

    @ViewBuilder
    private var content: some View {
        if attachment.isImage {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle()
                    .fill(.quaternary)
                    .overlay { ProgressView().controlSize(.small) }
            }
        } else {
            VStack(spacing: OFJSpace.s6) {
                Image(systemName: "doc.richtext.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                Text(attachment.filename)
                    .font(.caption2)
                    .lineLimit(3)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }
            .padding(OFJSpace.s8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.secondary.opacity(0.10))
        }
    }

    private var removeButton: some View {
        Button(action: onRemove) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(.black.opacity(0.55), in: .circle)
                .padding(6)
                // Visual badge stays small; the tap target meets 44 pt.
                .frame(width: OFJLayout.minimumHitTarget, height: OFJLayout.minimumHitTarget, alignment: .topTrailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .ofjPreservesKeyboardFocus()
        .accessibilityLabel(removeLabel)
        .accessibilityIdentifier("assistant.attachment.remove")
    }

    private var accessibilityLabel: String {
        guard attachment.isImage else { return "PDF, \(attachment.filename)" }
        var label = imagePosition.map { "Photo \($0) of \(imageCount)" } ?? "Photo"
        if let scanSource { label += ", from \(scanSource.title)" }
        return label
    }

    private var removeLabel: String {
        guard attachment.isImage else { return "Remove \(attachment.filename)" }
        return imagePosition.map { "Remove photo \($0)" } ?? "Remove photo"
    }
}

// MARK: - `+` → attachment panel surface

struct AssistantAttachmentMenuOption: Identifiable, Equatable {
    enum Action: Equatable { case camera, library, pdf }

    let action: Action
    let title: String
    let subtitle: String
    let systemImage: String
    let isEnabled: Bool

    var id: Action { action }

    var identifier: String {
        switch action {
        case .camera: "assistant.attach.camera"
        case .library: "assistant.attach.library"
        case .pdf: "assistant.attach.pdf"
        }
    }

    static func options(remainingImageSlots: Int, cameraAvailable: Bool, isSample: Bool) -> [Self] {
        let imagesLeft = remainingImageSlots > 0
        return [
            Self(
                action: .camera,
                title: "Take Photo",
                subtitle: !imagesLeft ? "Image limit reached"
                    : (cameraAvailable ? (isSample ? "Sample camera" : "Capture food or label") : "Camera unavailable"),
                systemImage: "camera.fill",
                isEnabled: imagesLeft && cameraAvailable
            ),
            Self(
                action: .library,
                title: "Photo Library",
                subtitle: !imagesLeft ? "Image limit reached"
                    : (isSample ? "Add a sample photo" : "Up to \(remainingImageSlots) more"),
                systemImage: "photo.on.rectangle",
                isEnabled: imagesLeft
            ),
            Self(
                action: .pdf,
                title: "Attach PDF",
                subtitle: "Menu or nutrition sheet",
                systemImage: "doc.badge.plus",
                isEnabled: true
            ),
        ]
    }
}

/// One surface: the `+` control's circle grows into the panel. Everything is
/// a pure function of the spring-driven `progress`, which SwiftUI
/// interpolates per frame; retargeting mid-flight keeps velocity.
struct AssistantAttachmentMorphSurface: View, Animatable {
    var progress: Double
    let target: Double
    let geometry: AssistantAttachmentMorphGeometry
    let options: [AssistantAttachmentMenuOption]
    let onSelect: (AssistantAttachmentMenuOption.Action) -> Void
    let onSurfaceTap: (Double) -> Void
    let onDismiss: () -> Void
    let onContentSize: (CGSize) -> Void

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let rect = geometry.rect(at: progress)
        let radius = geometry.cornerRadius(at: progress)
        let interactive = AssistantAttachmentMorphGeometry.isInteractive(target: target, progress: progress)
        let glyphCenter = geometry.glyphCenter(at: progress)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)

        ZStack(alignment: .bottomLeading) {
            // Laid out at final size, scaled from the anchor corner, and
            // kept from growing the surface's own layout box.
            panelContent
                .scaleEffect(geometry.contentScale(at: progress), anchor: .bottomLeading)
                .frame(width: rect.width, height: rect.height, alignment: .bottomLeading)
                .allowsHitTesting(interactive)

            Image(systemName: "plus")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .rotationEffect(.degrees(geometry.glyphRotationDegrees(at: progress)))
                .scaleEffect(geometry.glyphScale(at: progress))
                .opacity(geometry.glyphOpacity(at: progress))
                .position(glyphCenter)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: rect.width, height: rect.height, alignment: .bottomLeading)
        .clipShape(shape)
        .background {
            Group {
                if reduceTransparency {
                    shape.fill(Color(.secondarySystemBackground))
                } else {
                    Color.clear.glassEffect(.regular, in: shape)
                }
            }
            .opacity(AssistantMorphCurve.menuGlassOpacity(at: progress))
        }
        .contentShape(shape)
        .onTapGesture { onSurfaceTap(progress) }
        .ofjPreservesKeyboardFocus()
        .background { AssistantMenuDismissRegion(cornerRadius: radius, active: target == 1, dismiss: onDismiss) }
        .position(x: rect.midX, y: rect.midY)
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, onDismiss)
        .accessibilityIdentifier("assistant.attachment-panel")
    }

    private var panelContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                row(option)
                    .opacity(geometry.rowOpacity(index: index, count: options.count, at: progress))
            }
        }
        .padding(14)
        .frame(width: geometry.contentSize.width, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGSize.self) { proxy in
            proxy.size
        } action: { size in
            onContentSize(size)
        }
    }

    private func row(_ option: AssistantAttachmentMenuOption) -> some View {
        Button {
            onSelect(option.action)
        } label: {
            HStack(spacing: 16) {
                AssistantAttachmentBadge(symbol: option.systemImage, enabled: option.isEnabled)
                VStack(alignment: .leading, spacing: 2) {
                    Text(option.title)
                        .font(.body.weight(.medium))
                        .foregroundStyle(option.isEnabled ? .primary : .secondary)
                    Text(option.subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 9)
            .frame(minHeight: 66)
            .contentShape(.rect(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!option.isEnabled)
        .opacity(option.isEnabled ? 1 : 0.5)
        .accessibilityIdentifier(option.identifier)
    }
}

// MARK: - Sent photos (transcript destinations)

/// Right-aligned wrapping layout for a user message's photos.
nonisolated struct AssistantTrailingFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.maxX - row.width
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height)),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if !current.indices.isEmpty, needed > width {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

struct AssistantSentPhoto: View {
    let attachment: ChatAttachment
    let images: AssistantComposerImageCache?

    @Environment(ChatService.self) private var service
    @Environment(\.displayScale) private var displayScale
    @State private var thumbnail: UIImage?
    @State private var pixelSize: CGSize?

    private typealias M = AssistantMotionComposerMetrics

    init(attachment: ChatAttachment, images: AssistantComposerImageCache?) {
        self.attachment = attachment
        self.images = images
        // A just-sent photo was seeded with its draft thumbnail; it renders
        // the same pixels on its very first frame.
        let cached = images?.entry(for: attachment.id)
        _thumbnail = State(initialValue: cached?.thumbnail)
        _pixelSize = State(initialValue: cached?.pixelSize)
    }

    var body: some View {
        let size = AssistantImageGeometry.sentPhotoSize(for: pixelSize)
        Group {
            if let thumbnail {
                Image(uiImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                Rectangle().fill(.quaternary)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: M.sentPhotoRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: M.sentPhotoRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        }
        .accessibilityElement()
        .accessibilityLabel("Sent photo")
        .accessibilityAddTraits(.isImage)
        .modifier(AssistantPhotoViewer(attachment: attachment))
        .task(id: attachment.photoOffloaded) {
            guard thumbnail == nil else { return }
            let data: Data
            if let store = service.photoStore {
                guard let preview = await store.thumbnail(attachment) else { return }
                data = preview
            } else { data = attachment.data }
            if pixelSize == nil { pixelSize = AssistantImageGeometry.pixelSize(of: data) }
            let cache = images ?? AssistantComposerImageCache(capacity: 1)
            if let entry = await cache.load(id: attachment.id, data: data, displayScale: displayScale) {
                thumbnail = entry.thumbnail
                pixelSize = entry.pixelSize
            }
        }
    }
}
