// OpenFoodJournal — Assistant composer motion state & primitives
// AGPL-3.0 License
//
// Coherent presentation state and reusable motion primitives for the Assistant
// message composer:
// 1. Continuous surface geometry (compact resting pill <-> expanded container)
// 2. Anchored presentation surfaces bound to live trigger regions
// 3. Independently choreographed content transitions
// 4. Bounded spatially graded softness behind anchored overlays
// 5. Coordinated focus, keyboard, and auxiliary tray visibility

import SwiftUI

// MARK: - Presentation State Machine

/// Active contextual overlay anchored directly to the Assistant composer.
enum AssistantComposerOverlay: Equatable, Hashable, Sendable {
    case none
    case attachments
    case modelMode
}

/// Text-only sessions use the same composer with a restricted capability
/// value. Presentation and action boundaries consult the same policy.
struct AssistantComposerCapabilities: Equatable, Sendable {
    let attachments: Bool
    let modelSelection: Bool
    let savedPrompts: Bool
    let persistentContext: Bool

    static let regular = Self(attachments: true, modelSelection: true, savedPrompts: true, persistentContext: true)
    static let textOnly = Self(attachments: false, modelSelection: false, savedPrompts: false, persistentContext: false)

    func allows(_ overlay: AssistantComposerOverlay) -> Bool {
        switch overlay {
        case .none: true
        case .attachments: attachments
        case .modelMode: modelSelection
        }
    }
}

/// Logical geometry mode of the composer's central prompt surface.
enum AssistantComposerSurfaceMode: Equatable, Hashable, Sendable {
    case compact
    case expanded
}

/// Pure, unit-testable state reducer for the Assistant message composer.
///
/// Deriving geometry, overlay state, softness, and auxiliary tray visibility
/// from one coherent value keeps focus, overlays, attachments, and edit state
/// from disagreeing during rapid reversals or interruptions.
struct AssistantComposerState: Equatable, Sendable {
    var isFocused: Bool = false
    var hasDraftText: Bool = false
    var attachmentCount: Int = 0
    var isEditing: Bool = false
    var isStreaming: Bool = false
    var hasScanSuggestions: Bool = false
    var overlay: AssistantComposerOverlay = .none

    // MARK: Derived presentation

    var surfaceMode: AssistantComposerSurfaceMode {
        if isFocused || hasDraftText || attachmentCount > 0 || isEditing {
            return .expanded
        }
        return .compact
    }

    var composerCornerRadius: CGFloat {
        switch surfaceMode {
        case .compact:
            return OFJLayout.assistantComposerRestingHeight / 2
        case .expanded:
            return OFJRadius.card
        }
    }

    var showsProgressiveSoftness: Bool {
        overlay != .none
    }

    /// Empty-state starter chips soften out of the way while the user is typing
    /// or interacting with an anchored overlay, and return on unfocus.
    var showsEmptyStateStarters: Bool {
        !isFocused && attachmentCount == 0 && overlay == .none && !isStreaming
    }

    /// Contextual scan suggestions remain available when photos are staged and
    /// the user has not yet started typing; they yield while focused or while
    /// an anchored composer overlay is open, then return if focus dismisses.
    var showsScanSuggestionTray: Bool {
        hasScanSuggestions && attachmentCount > 0 && !isFocused && !hasDraftText && overlay == .none
    }

    /// Rotates the leading `+` affordance into a close glyph while the
    /// attachment surface is anchored above it.
    var attachmentTriggerRotationDegrees: Double {
        overlay == .attachments ? 45 : 0
    }

    /// Whether the anchored model-mode control should highlight its active
    /// surface treatment.
    var isModelModeOverlayOpen: Bool {
        overlay == .modelMode
    }

    /// Softens staged attachments slightly while a contextual overlay sits
    /// directly above them, preserving readability of the overlay foreground.
    var softensUnderlyingAttachments: Bool {
        overlay != .none && attachmentCount > 0
    }

    // MARK: Transitions & Interruption Handling

    mutating func toggleOverlay(_ target: AssistantComposerOverlay, capabilities: AssistantComposerCapabilities = .regular) {
        guard target != .none else {
            overlay = .none
            return
        }
        guard !isStreaming, capabilities.allows(target) else {
            overlay = .none
            return
        }
        overlay = (overlay == target) ? .none : target
    }

    mutating func dismissOverlay() {
        overlay = .none
    }

    mutating func updateFocus(_ focused: Bool) {
        isFocused = focused
    }

    mutating func updateDraftText(_ text: String) {
        hasDraftText = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    mutating func updateAttachments(count: Int, hasScanSuggestions: Bool) {
        attachmentCount = max(0, count)
        self.hasScanSuggestions = hasScanSuggestions && attachmentCount > 0
        // Removing an attachment contracts the composer without altering focus.
    }

    mutating func updateStreaming(_ streaming: Bool) {
        isStreaming = streaming
        if streaming {
            overlay = .none
        }
    }

    mutating func beginEditing(hasDraftText: Bool, attachmentCount: Int) {
        guard !isStreaming else { return }
        overlay = .none
        isEditing = true
        self.hasDraftText = hasDraftText
        self.attachmentCount = max(0, attachmentCount)
        isFocused = true
    }

    mutating func cancelEditing() {
        overlay = .none
        isEditing = false
        hasDraftText = false
        attachmentCount = 0
        hasScanSuggestions = false
        isFocused = false
    }

    mutating func handleMessageSubmitted() {
        overlay = .none
        isEditing = false
        hasDraftText = false
        attachmentCount = 0
        hasScanSuggestions = false
    }

    mutating func handleContextReset() {
        overlay = .none
    }
}

/// Intercepts transcript taps while the composer menu is open. The scroll
/// view supplies its own progressive blur through its bottom safe-area bar.
struct AssistantComposerDismissBackdrop: View {
    let onDismiss: () -> Void

    var body: some View {
        Color.clear
            .contentShape(.rect)
            .onTapGesture(perform: onDismiss)
            .ofjPreservesKeyboardFocus()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Dismiss composer menu")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onDismiss() }
            .accessibilityIdentifier("assistant.composer.backdrop")
    }
}

// MARK: - Anchored Composer Panel

/// Reusable Liquid Glass surface anchored to a composer trigger. Scales and
/// crossfades from the trigger's live edge (following keyboard movement) and
/// collapses to an opacity-only transition under Reduce Motion.
struct OFJAnchoredComposerPanel<Content: View>: View {
    let alignment: HorizontalAlignment
    let maxWidth: CGFloat
    let onDismiss: () -> Void
    @ViewBuilder let content: () -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var scaleAnchor: UnitPoint {
        alignment == .leading ? .bottomLeading : .bottomTrailing
    }

    var body: some View {
        HStack(spacing: 0) {
            if alignment == .trailing {
                Spacer(minLength: 0)
            }

            content()
                .frame(maxWidth: maxWidth, alignment: .leading)
                .padding(OFJSpace.s8)
                .clipShape(.rect(cornerRadius: OFJRadius.card, style: .continuous))
                .glassEffect(.regular, in: .rect(cornerRadius: OFJRadius.card))
                .shadow(color: .black.opacity(0.12), radius: 14, y: 6)
                .background { AssistantMenuDismissRegion(dismiss: onDismiss) }
                .ofjPreservesKeyboardFocus()
                .accessibilityAction(.escape, onDismiss)

            if alignment == .leading {
                Spacer(minLength: 0)
            }
        }
        .transition(panelTransition)
    }

    private var panelTransition: AnyTransition {
        if reduceMotion {
            return .opacity
        }
        return .asymmetric(
            insertion: .scale(scale: 0.86, anchor: scaleAnchor)
                .combined(with: .opacity)
                .combined(with: .offset(y: 8)),
            removal: .scale(scale: 0.88, anchor: scaleAnchor)
                .combined(with: .opacity)
                .combined(with: .offset(y: 6))
        )
    }
}

// MARK: - Anchored Overlay Surfaces

/// Anchored attachment action surface originating from the composer's `+`
/// button. Preserves OpenFoodJournal's three distinct attachment actions and
/// native picker/camera/document semantics.
struct AssistantAttachmentActionPanel: View {
    let canAttachCamera: Bool
    let canAttachPhoto: Bool
    let remainingImageSlots: Int
    let onTakePhoto: () -> Void
    let onPhotoLibrary: () -> Void
    let onAttachPDF: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        OFJAnchoredComposerPanel(
            alignment: .leading,
            maxWidth: 248,
            onDismiss: onDismiss
        ) {
            VStack(alignment: .leading, spacing: OFJSpace.s4) {
                actionRow(
                    title: "Take Photo",
                    subtitle: canAttachCamera ? "Capture food or label" : cameraDisabledReason,
                    systemImage: "camera.fill",
                    disabled: !canAttachCamera,
                    identifier: "assistant.attach.camera",
                    action: onTakePhoto
                )

                actionRow(
                    title: "Photo Library",
                    subtitle: canAttachPhoto ? "Up to \(remainingImageSlots) more" : "Image limit reached",
                    systemImage: "photo.on.rectangle",
                    disabled: !canAttachPhoto,
                    identifier: "assistant.attach.library",
                    action: onPhotoLibrary
                )

                actionRow(
                    title: "Attach PDF",
                    subtitle: "Menu or nutrition sheet",
                    systemImage: "doc.badge.plus",
                    disabled: false,
                    identifier: "assistant.attach.pdf",
                    action: onAttachPDF
                )
            }
        }
        .accessibilityIdentifier("assistant.attachment-panel")
    }

    private var cameraDisabledReason: String {
        remainingImageSlots == 0 ? "Image limit reached" : "Camera unavailable"
    }

    private func actionRow(
        title: String,
        subtitle: String,
        systemImage: String,
        disabled: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: OFJSpace.s12) {
                AssistantAttachmentBadge(symbol: systemImage, enabled: !disabled)
                VStack(alignment: .leading, spacing: OFJSpace.s1) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(disabled ? .secondary : .primary)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, OFJSpace.s8)
            .padding(.vertical, OFJSpace.s6)
            .frame(minHeight: OFJLayout.minimumHitTarget)
            .contentShape(.rect(cornerRadius: OFJRadius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
        .accessibilityIdentifier(identifier)
    }
}

/// Anchored contextual selector for the Assistant's Fast vs Smart model tier,
/// reusing the existing `ChatModelPreference` persisted setting.
struct AssistantModelModePanel: View {
    let selection: ChatModelPreference
    let onSelect: (ChatModelPreference) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s4) {
            ForEach(ChatModelPreference.allCases) { mode in
                let isSelected = mode == selection
                Button {
                    onSelect(mode)
                } label: {
                    HStack(spacing: OFJSpace.s12) {
                        Image(systemName: mode.composerSymbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .frame(width: 32, height: 32)

                        VStack(alignment: .leading, spacing: OFJSpace.s1) {
                            Text(mode.displayName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(mode.composerSubtitle)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }

                        Spacer(minLength: 0)

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.primary)
                        }
                    }
                    .padding(.horizontal, OFJSpace.s8)
                    .padding(.vertical, OFJSpace.s6)
                    .frame(minHeight: OFJLayout.minimumHitTarget)
                    .contentShape(.rect(cornerRadius: OFJRadius.control, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityIdentifier("assistant.model-mode.\(mode.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("assistant.model-mode-panel")
    }
}

extension ChatModelPreference {
    var composerSymbol: String {
        switch self {
        case .fast: "hare"
        case .smart: "brain"
        }
    }

    var composerSubtitle: String {
        switch self {
        case .fast: "Quicker answers for everyday logging"
        case .smart: "Deeper reasoning for complex questions"
        }
    }
}

/// The panel's final layout reserves its natural Dynamic Type height. Only
/// the visible surface interpolates from the chip while the controls stay put.
private struct ModeRevealShape: Shape {
    let chip: CGSize
    let offset: CGFloat
    var progress: Double

    func surface(in size: CGSize) -> CGRect {
        let p = progress
        return CGRect(x: offset * (1 - p), y: (size.height - chip.height) * (1 - p),
                      width: max(1, chip.width + (size.width - chip.width) * p),
                      height: max(1, chip.height + (size.height - chip.height) * p))
    }

    var radius: CGFloat {
        AssistantMorphCurve.lerp(chip.height / 2, AssistantMotionComposerMetrics.panelRadius, AssistantMorphCurve.clamp(progress))
    }

    func path(in rect: CGRect) -> Path {
        Path(roundedRect: surface(in: rect.size), cornerRadius: radius, style: .continuous)
    }
}

struct AssistantModeTriggerLabel: View {
    let selection: ChatModelPreference

    var body: some View {
        HStack(spacing: OFJSpace.s4) {
            Image(systemName: selection.composerSymbol)
                .font(.caption2.weight(.semibold))
            Text(selection.displayName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.secondary)
    }
}

struct AssistantModeMorph: ViewModifier, Animatable {
    var progress: Double
    let chip: CGSize
    let offset: CGFloat
    let selection: ChatModelPreference
    let reduceMotion: Bool

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let reveal = ModeRevealShape(chip: chip, offset: offset, progress: reduceMotion ? 1 : progress)
        content
            .opacity(reduceMotion ? 1 : AssistantMorphCurve.clamp((progress - 0.2) / 0.8))
            .clipShape(reveal)
            .background {
                GeometryReader { proxy in
                    let rect = reveal.surface(in: proxy.size)
                    Color.clear
                        .frame(width: rect.width, height: rect.height)
                        .glassEffect(.regular, in: .rect(cornerRadius: reveal.radius, style: .continuous))
                        .opacity(reduceMotion ? 1 : AssistantMorphCurve.menuGlassOpacity(at: progress))
                        .position(x: rect.midX, y: rect.midY)
                    if !reduceMotion {
                        AssistantModeTriggerLabel(selection: selection)
                            .position(x: offset + chip.width / 2, y: proxy.size.height - chip.height / 2)
                            .opacity(AssistantMorphCurve.clamp(1 - progress * 3))
                            .accessibilityHidden(true)
                    }
                }
                .allowsHitTesting(false)
            }
            .opacity(reduceMotion ? progress : 1)
    }
}
