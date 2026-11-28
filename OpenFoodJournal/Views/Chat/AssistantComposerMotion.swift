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

    mutating func toggleOverlay(_ target: AssistantComposerOverlay) {
        guard target != .none else {
            overlay = .none
            return
        }
        guard !isStreaming else {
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

// MARK: - Bounded Progressive Softness Backdrop

/// Spatially graded backdrop bounded to the lower transcript region behind an
/// open anchored composer overlay. Strongest at the overlay boundary and
/// smoothly feathered to completely sharp above it so upper conversation
/// context stays legible and GPU work stays tightly scoped.
struct OFJProgressiveSoftnessBackdrop: View {
    let progress: Double
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private static let regionHeight: CGFloat = 220

    var body: some View {
        ZStack(alignment: .bottom) {
            // Full-area transparent dismissal catcher so tapping anywhere
            // outside the anchored panel dismisses it without losing focus.
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: onDismiss)

            softnessBand
                .frame(height: Self.regionHeight)
                .allowsHitTesting(false)
        }
        .ignoresSafeArea(edges: .horizontal)
        .ofjPreservesKeyboardFocus()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Dismiss composer menu")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onDismiss() }
        .accessibilityIdentifier("assistant.composer.backdrop")
    }

    @ViewBuilder
    private var softnessBand: some View {
        let tintColor = colorScheme == .dark ? Color.black : Color(.systemBackground)
        let scrimMaxOpacity = reduceTransparency
            ? (colorScheme == .dark ? 0.62 : 0.72)
            : (colorScheme == .dark ? 0.34 : 0.42)

        ZStack {
            if !reduceTransparency {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask {
                        LinearGradient(
                            stops: OFJProgressiveSoftnessCurve.maskStops(
                                progress: progress,
                                maxOpacity: 0.92
                            ),
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
            }

            LinearGradient(
                stops: OFJProgressiveSoftnessCurve.maskStops(
                    progress: progress,
                    color: tintColor,
                    maxOpacity: scrimMaxOpacity
                ),
                startPoint: .top,
                endPoint: .bottom
            )
        }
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
                    tint: OFJColor.scanAction,
                    disabled: !canAttachCamera,
                    identifier: "assistant.attach.camera",
                    action: onTakePhoto
                )

                actionRow(
                    title: "Photo Library",
                    subtitle: canAttachPhoto ? "Up to \(remainingImageSlots) more" : "Image limit reached",
                    systemImage: "photo.on.rectangle",
                    tint: OFJColor.foodBankAction,
                    disabled: !canAttachPhoto,
                    identifier: "assistant.attach.library",
                    action: onPhotoLibrary
                )

                actionRow(
                    title: "Attach PDF",
                    subtitle: "Menu or nutrition sheet",
                    systemImage: "doc.badge.plus",
                    tint: OFJColor.containerAction,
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
        tint: Color,
        disabled: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: OFJSpace.s12) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(disabled ? Color.secondary : tint)
                    .frame(width: 32, height: 32)
                    .background(
                        (disabled ? Color.secondary : tint).opacity(0.14),
                        in: .rect(cornerRadius: OFJRadius.badge, style: .continuous)
                    )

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
    let onDismiss: () -> Void

    var body: some View {
        OFJAnchoredComposerPanel(
            alignment: .trailing,
            maxWidth: 264,
            onDismiss: onDismiss
        ) {
            VStack(alignment: .leading, spacing: OFJSpace.s4) {
                ForEach(ChatModelPreference.allCases) { mode in
                    let isSelected = mode == selection
                    Button {
                        onSelect(mode)
                    } label: {
                        HStack(spacing: OFJSpace.s12) {
                            Image(systemName: mode.composerSymbol)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                                .frame(width: 32, height: 32)
                                .background(
                                    (isSelected ? Color.accentColor : Color.secondary).opacity(0.14),
                                    in: .rect(cornerRadius: OFJRadius.badge, style: .continuous)
                                )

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
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(.horizontal, OFJSpace.s8)
                        .padding(.vertical, OFJSpace.s6)
                        .frame(minHeight: OFJLayout.minimumHitTarget)
                        .background(
                            isSelected ? Color.accentColor.opacity(0.10) : Color.clear,
                            in: .rect(cornerRadius: OFJRadius.control, style: .continuous)
                        )
                        .contentShape(.rect(cornerRadius: OFJRadius.control, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                    .accessibilityIdentifier("assistant.model-mode.\(mode.rawValue)")
                }
            }
        }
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
