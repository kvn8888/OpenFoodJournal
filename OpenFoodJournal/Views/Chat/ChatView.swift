// OpenFoodJournal — Assistant Chat View
// The Assistant tab: an agentic AI conversation over the user's nutrition
// data. Renders streaming replies, tool activity chips, write-permission
// cards, attachments (images/PDFs), and message regeneration. Threads
// persist in SwiftData and sync via CloudKit.
// AGPL-3.0 License

import Combine
import SwiftUI
import SwiftData
import PhotosUI
import UIKit
import UniformTypeIdentifiers

struct ChatView: View {
    private static let maximumImageAttachments = AssistantPhotoHandoff.maximumImages

    let isSelected: Bool
    let usesColumnHistory: Bool
    @Environment(\.layoutDirection) private var layoutDirection

    @Environment(ChatService.self) private var chatService
    @Environment(AppNavigationRouter.self) private var navigation
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Most recently active thread first — the tab always resumes the latest.
    @Query(sort: \ChatThread.updatedAt, order: .reverse)
    private var threads: [ChatThread]
    @State private var activeThread: ChatThread?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled
    @State private var showHealthSources = false
    @State private var dismissedKeyProvider: String?
    @State private var regularComposer = AssistantComposerDraft()

    // Both modes edit the same kind of in-memory input. Only an explicit
    // toggle transfers its value; service-driven expiry simply drops it.
    private var composer: AssistantComposerDraft {
        get { chatService.temporarySession?.composer ?? regularComposer }
        nonmutating set {
            if let session = chatService.temporarySession { session.composer = newValue }
            else { regularComposer = newValue }
        }
    }
    private var draft: String {
        get { composer.text }
        nonmutating set { composer.text = newValue }
    }
    private var pendingAttachments: [ChatDraftAttachment] {
        get { composer.attachments }
        nonmutating set { composer.attachments = newValue }
    }
    @State private var showThreadList = false
    @State private var temporaryStartFailed = false
    @AppStorage(AssistantComposerMenuExperiment.storageKey) private var menuExperimentRawValue = AssistantComposerMenuExperiment.custom.rawValue

    private var menuExperiment: AssistantComposerMenuExperiment {
        AssistantComposerMenuExperiment.resolved(stored: menuExperimentRawValue)
    }

    private var temporaryChatAvailable: Bool {
        OFJBuildEnvironment.current != .release && usesMotionComposer
    }

    private var temporarySessionID: UUID? { chatService.temporarySession?.id }
    private var composerCapabilities: AssistantComposerCapabilities {
        temporarySessionID == nil ? .regular : .temporary
    }
    private var isComposerStreaming: Bool { chatService.temporarySession?.isStreaming ?? chatService.isStreaming }
    private var displayedMessageCount: Int { chatService.temporarySession?.messages.count ?? messages.count }

    @State private var editingMessageID: UUID?
    /// Composer focus. The motion composer's UITextView binds to it directly;
    /// the Release composer's TextField mirrors it through `legacyInputFocused`.
    @State private var inputFocused = false
    @FocusState private var legacyInputFocused: Bool
    @AppStorage(ChatModelPreference.storageKey) private var chatModelPreferenceRawValue: String = ChatModelPreference.fast.rawValue
    @State private var composerState = AssistantComposerState()
    @State private var measuredComposerHeight: CGFloat = OFJLayout.assistantComposerRestingHeight + 36
    @Namespace private var composerGlassNamespace

    // Attachment staging
    private struct AttachmentRequest: Equatable {
        let id = UUID()
        let sessionID: UUID?
    }
    @State private var pickerRequest: AttachmentRequest?
    @State private var showPhotoPicker = false
    @State private var showCameraPicker = false
    // Reserve capacity while one ordered photo batch is loading.
    @State private var photoImportID: UUID?
    @State private var showFileImporter = false
    /// Where staged photos came from when they arrived from a Journal scan;
    /// drives the contextual suggestion tray. Cleared on send.
    @State private var scanHandoffContext: AssistantComposerScanContext?
    @State private var editLoadID = UUID()
    @State private var scanHandoffNotice: String?

    // Motion composer (Preview/Debug): morphing `+` panel, in-app camera,
    // and shared-element sends. See AssistantMotionComposer.swift.
    private let usesMotionComposer = AssistantComposerMotionFeature.isEnabled()
    @State private var sendFlight = AssistantSendFlightCoordinator()
    @State private var composerFrames = AssistantComposerFrameStore()
    @State private var modeSurfaceVisible = false
    @State private var modeProgress = 0.0
    @State private var menuProgress: Double = 0
    @State private var menuSurfaceVisible = false
    @State private var menuGeometry: AssistantAttachmentMorphGeometry?
    @State private var menuContentSize = CGSize(width: AssistantMotionComposerMetrics.panelWidth, height: 226)
    @State private var closesMenuInstantly = false
    @State private var cameraRequest: AssistantComposerCameraRequest?
    @State private var cameraShutterSignal = 0
    @State private var refocusAfterPicker = false
    @State private var stageSize: CGSize = .zero
    @State private var hasStartedComposerDemo = false
    #if DEBUG
    @State private var isPlayingComposerDemo = false
    #endif

    // Saved prompts (Preview/Debug): saved from the field's edit menu and
    // shown directly above the motion composer.
    private let usesSavedPrompts = AssistantSavedPromptsFeature.isEnabled()
    @Environment(AssistantSavedPromptStore.self) private var savedPrompts
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var composerText = AssistantComposerTextController()
    #if DEBUG || PREVIEW
    @State private var showingMemory = false
    @State private var showingLive = false
    /// Bumped when the Live card changes shape, so the latest reply can move clear of it.
    @State private var liveLayoutChanges = 0
    #endif
    @State private var savedPromptSheet: SavedPromptSheet?
    @State private var keyboardVisible = false

    private enum SavedPromptSheet: Identifiable {
        case edit(AssistantSavedPrompt)
        case manage

        var id: String {
            switch self {
            case .edit(let prompt): "edit-\(prompt.id)"
            case .manage: "manage"
            }
        }
    }

    // Previous-chats sidebar, day headers and send-time peek (Preview/Debug).
    private let usesHistorySidebar = AssistantHistoryFeature.isEnabled()
    @State private var sidebarProgress: CGFloat = 0
    @State private var sidebarTarget: CGFloat = 0
    @State private var sidebarMounted = false
    @State private var sidebarAnimator = AssistantSidebarAnimator()
    @State private var awayFromLatest = false
    @State private var sidebarDragOrigin: CGFloat?
    @State private var transcriptGesture: AssistantTranscriptGesture?
    @State private var timestampReveal: CGFloat = 0
    @State private var transcriptNow = Date()
    /// A camera photo whose landing should put the caret in the composer.
    @State private var focusAfterCapture: UUID?

    // Calculator review flow (create/update_calculator permission cards)
    @State private var calculatorReview: CalculatorReviewSession?
    @State private var calculatorResolved = false

    /// Identifiable wrapper so the review sheet can use .sheet(item:).
    private struct CalculatorReviewSession: Identifiable {
        let id = UUID()
        let draft: CalculatorReviewDraft
    }

    @State private var threadColumnWidth: CGFloat = 0
    private var showsThreadColumn: Bool { usesColumnHistory && threadColumnWidth > 0 }
    private var drawerIsOpen: Bool { usesColumnHistory && sidebarTarget == 1 }

    /// The thread on screen: explicitly selected, else the most recent.
    private var currentThread: ChatThread? {
        activeThread ?? threads.first
    }

    private var messages: [ChatMessage] {
        currentThread?.safeMessages ?? []
    }

    private var selectedModelPreference: ChatModelPreference {
        ChatModelPreference(rawValue: chatModelPreferenceRawValue) ?? .fast
    }

    var body: some View {
        HStack(spacing: 0) {
            if showsThreadColumn {
                threadColumn
                    .frame(width: threadColumnWidth)
                Divider().ignoresSafeArea()
            }
            chatBody
                .blur(radius: AssistantSidebarMotion.chatBlur(sidebarProgress))
                .opacity(AssistantSidebarMotion.chatOpacity(sidebarProgress))
                .accessibilityHidden(sidebarMounted && sidebarTarget > 0)
                .overlay { if usesHistorySidebar && !showsThreadColumn { historySidebar } }
        }
        .background {
            Color.clear
                .onGeometryChange(for: CGFloat.self) { proxy in
                    OFJTabletMetrics.assistantColumnWidth(availableWidth: proxy.size.width)
                } action: { width in
                    threadColumnWidth = width
                }
                .ignoresSafeArea(.keyboard)
        }
        .onChange(of: showsThreadColumn) { _, pinned in
            if pinned { closeSidebarInstantly() }
        }
        .onDisappear { closeSidebarInstantly() }
        .onChange(of: isSelected) { _, selected in
            if !selected { closeSidebarInstantly() }
        }
        .onChange(of: temporarySessionID) { _, sessionID in
            // Also handles service-driven background cancellation.
            resetComposerForMode()
            if sessionID == nil, isSelected, scenePhase == .active {
                acceptAssistantHandoff()
                acceptAssistantPhotoHandoff()
            }
        }
        .alert("Unable to start Temporary Chat", isPresented: $temporaryStartFailed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Check your Assistant model and API key in Settings, then try again.")
        }
        .onChange(of: navigation.attachmentTransition.phase) {
            focusComposerAfterCaptureIfReady()
        }
        .onChange(of: cameraRequest == nil) {
            focusComposerAfterCaptureIfReady()
        }
        .onChange(of: inputFocused) { _, focused in
            if !usesMotionComposer, legacyInputFocused != focused { legacyInputFocused = focused }
        }
        .onChange(of: legacyInputFocused) { _, focused in
            if !usesMotionComposer, inputFocused != focused { inputFocused = focused }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            setKeyboardVisible(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            setKeyboardVisible(false)
        }
        #if DEBUG || PREVIEW
        .sheet(isPresented: $showingMemory) {
            if let memory = chatService.memory, composerCapabilities.persistentContext {
                AssistantMemoryView(memory: memory, latest: messages.last { $0.role == .user }?.text ?? "")
            }
        }
        #endif
        .sheet(item: $savedPromptSheet) { sheet in
            switch sheet {
            case .edit(let prompt):
                AssistantSavedPromptEditor(prompt: prompt)
            case .manage:
                NavigationStack {
                    AssistantSavedPromptsManager()
                        .toolbar {
                            ToolbarItem(placement: .confirmationAction) {
                                Button("Done") { savedPromptSheet = nil }
                                    .fontWeight(.semibold)
                            }
                        }
                }
            }
        }
    }

    /// The resting composer sits a little higher above the tab bar; with the
    /// keyboard up it keeps its tight gap so the field stays near the keys.
    private func setKeyboardVisible(_ visible: Bool) {
        guard keyboardVisible != visible else { return }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
            keyboardVisible = visible
        }
    }

    private var chatBody: some View {
        let request = pickerRequest
        return NavigationStack {
            conversation
            .navigationTitle(composerCapabilities.persistentContext ? (currentThread?.displayTitle ?? "Assistant") : "Assistant")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if showsThreadColumn {
                        EmptyView()
                    } else if usesHistorySidebar {
                        Button {
                            if drawerIsOpen { closeSidebar() } else { openSidebar() }
                        } label: {
                            Label(drawerIsOpen ? "Hide Chats" : "Show Chats",
                                  systemImage: usesColumnHistory ? "sidebar.leading" : "line.3.horizontal")
                        }
                        .accessibilityIdentifier(drawerIsOpen ? "assistant.sidebar.close" : "assistant.sidebar.open")
                    } else {
                        Button {
                            showThreadList = true
                        } label: {
                            Label("Conversations", systemImage: "clock.arrow.circlepath")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if temporaryChatAvailable {
                        temporaryModeButton
                    } else {
                        Button {
                            startNewThread()
                        } label: {
                            Label("New Conversation", systemImage: "square.and.pencil")
                        }
                        .disabled(chatService.isStreaming || messages.isEmpty)
                    }
                }
                #if DEBUG
                if composerCapabilities.persistentContext && AssistantComposerDemo.mode == .interactive && !isPlayingComposerDemo && messages.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            isPlayingComposerDemo = true
                            Task { @MainActor in
                                await runComposerDemoAutoplay()
                                isPlayingComposerDemo = false
                            }
                        } label: {
                            Label("Play Composer Demo", systemImage: "play.fill")
                        }
                    }
                }
                #endif
            }
            .navigationDestination(isPresented: $showHealthSources) { HealthDisclaimerView() }
            .sheet(isPresented: $showThreadList) {
                ChatThreadListView(activeThread: $activeThread)
            }
            .sheet(item: $calculatorReview, onDismiss: {
                // Cancelled review = denial; the editor's onSaved already
                // resolved the permission when the user actually saved.
                if !calculatorResolved {
                    chatService.resolvePermission(.calculatorCancelled)
                }
                calculatorResolved = false
            }) { session in
                NutritionCalculatorEditorView(
                    calculator: existingCalculator(for: session.draft),
                    prefillName: session.draft.name,
                    prefillBrand: session.draft.brand,
                    prefillIngredients: session.draft.ingredients,
                    onSaved: { saved in
                        calculatorResolved = true
                        chatService.resolvePermission(.calculatorSaved(
                            id: saved.id,
                            name: saved.name,
                            ingredientCount: saved.calculatorIngredients.count
                        ))
                    }
                )
            }
            .photosPicker(
                isPresented: $showPhotoPicker,
                selection: Binding(get: { [] }, set: { items in loadPickedPhotos(items, request: request) }),
                maxSelectionCount: max(1, remainingImageAttachmentSlots),
                selectionBehavior: .ordered,
                matching: .images
            )
            .fullScreenCover(isPresented: $showCameraPicker) {
                AssistantCameraPicker(
                    onCapture: { image in
                        guard acceptsAttachment(request) else { return }
                        attachCapturedPhoto(image)
                    },
                    onCancel: { showCameraPicker = false }
                )
                .ignoresSafeArea()
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.pdf]
            ) { result in
                if acceptsAttachment(request) { importPDF(result) }
            }
            .fullScreenCover(item: $cameraRequest) { camera in
                AssistantComposerCameraSurface(
                    request: camera,
                    transition: navigation.attachmentTransition,
                    shutterSignal: cameraShutterSignal,
                    onCapture: { capture in
                        guard acceptsAttachment(request), camera.id == cameraRequest?.id else { return }
                        attachComposerCameraCapture(capture)
                    },
                    onDismiss: { dismissComposerCamera() }
                )
                .presentationBackground(.clear)
            }
            .onChange(of: showPhotoPicker) { _, presented in
                if !presented, refocusAfterPicker {
                    refocusAfterPicker = false
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(250))
                        guard acceptsAttachment(request) else { return }
                        inputFocused = true
                    }
                }
            }
        }
        .onAppear {
            if usesMotionComposer {
                navigation.attachmentTransition.landingCornerRadius = AssistantMotionComposerMetrics.tileRadius
            }
        }
        #if DEBUG
        .task(id: isSelected) {
            await startComposerDemoIfNeeded()
        }
        #endif
        .onChange(of: isSelected, initial: true) {
            acceptAssistantHandoff()
            acceptAssistantPhotoHandoff()
            if !isSelected {
                leaveConversationContext()
            }
        }
        .onChange(of: navigation.pendingAssistantHandoff) {
            acceptAssistantHandoff()
        }
        .onChange(of: navigation.pendingAssistantPhotoHandoff?.id) {
            acceptAssistantPhotoHandoff()
        }
        .onChange(of: remainingImageAttachmentSlots, initial: true) { _, slots in
            navigation.updateAssistantImageSlots(slots)
            acceptAssistantPhotoHandoff(showCapacityNotice: false)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                leaveConversationContext()
            }
        }
        .onChange(of: inputFocused) { _, focused in
            withAnimation(composerSurfaceAnimation) {
                composerState.updateFocus(focused)
            }
        }
        .onChange(of: draft, initial: true) { _, newDraft in
            let hadText = composerState.hasDraftText
            let hasText = !newDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard hadText != hasText else { return }
            withAnimation(composerSurfaceAnimation) {
                composerState.updateDraftText(newDraft)
            }
        }
        .onChange(of: chatService.hasAPIKey) {
            dismissedKeyProvider = nil
        }
        .onChange(of: pendingAttachments.count, initial: true) {
            syncComposerAttachmentsState()
        }
        .onChange(of: scanHandoffContext?.handoffID) {
            syncComposerAttachmentsState()
        }
        .onChange(of: isComposerStreaming, initial: true) { _, streaming in
            withAnimation(composerSurfaceAnimation) {
                composerState.updateStreaming(streaming)
            }
        }
        .onChange(of: composerState.overlay == .attachments) { _, isOpen in
            guard usesMotionComposer else { return }
            syncAttachmentMenu(open: isOpen)
        }
        .onChange(of: composerState.isModelModeOverlayOpen) { _, open in
            var instant = Transaction()
            instant.disablesAnimations = true
            if open {
                withTransaction(instant) { modeSurfaceVisible = true }
            }
            let animation = reduceMotion ? Animation.easeOut(duration: 0.12) :
                (open ? AssistantAttachmentMorphGeometry.openSpring : AssistantAttachmentMorphGeometry.closeSpring)
            withAnimation(animation, completionCriteria: .removed) {
                modeProgress = open ? 1 : 0
            } completion: {
                if !composerState.isModelModeOverlayOpen && modeProgress == 0 {
                    withTransaction(instant) { modeSurfaceVisible = false }
                }
            }
        }
        .alert("Assistant attachments", isPresented: Binding(
            get: { scanHandoffNotice != nil },
            set: { if !$0 { scanHandoffNotice = nil } }
        )) {
            if let pending = navigation.pendingAssistantPhotoHandoff {
                Button("Discard waiting scan photos", role: .destructive) {
                    navigation.discardAssistantPhotoHandoff(id: pending.id)
                    scanHandoffNotice = nil
                }
            }
            Button("OK", role: .cancel) { scanHandoffNotice = nil }
        } message: {
            Text(scanHandoffNotice ?? "")
        }
    }

    // MARK: - Temporary conversation (same transcript and composer)

    private var temporaryModeButton: some View {
        let active = temporarySessionID != nil
        return Button(action: toggleTemporaryMode) {
            Image(systemName: active ? "eye.slash.fill" : "eye.slash")
                .foregroundStyle(active ? Color.accentColor : Color.primary)
        }
        .disabled(photoImportID != nil || (!active && (chatService.hasActiveRun || chatService.isStreaming
                  || !chatService.titleGenerationThreadIDs.isEmpty)))
        .ofjPreservesKeyboardFocus()
        .accessibilityLabel(active ? "End Temporary Chat" : "Temporary Chat")
        .accessibilityHint(active ? "Discard this session and return to your previous chat." : "Start a private in-app session without saving history.")
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("assistant.temporary.toggle")
    }

    private func toggleTemporaryMode() {
        guard photoImportID == nil else { return }
        if let session = chatService.temporarySession {
            regularComposer = session.composer
            setTemporaryMode(false)
        } else {
            setTemporaryMode(true)
        }
    }

    /// Single entry/exit transition; the session identity observer is the
    /// one place that resets the shared composer's presentation state.
    private func setTemporaryMode(_ enabled: Bool) {
        guard enabled != (temporarySessionID != nil) else { return }
        if enabled {
            guard photoImportID == nil else { return }
            // Pin the displayed normal thread independently of CloudKit reorder.
            if activeThread == nil { activeThread = currentThread }
            guard chatService.beginTemporaryChat(), let session = chatService.temporarySession else {
                temporaryStartFailed = true
                return
            }
            session.composer = regularComposer
            regularComposer = AssistantComposerDraft()
            editingMessageID = nil
        } else {
            chatService.endTemporaryChat()
        }
    }

    private func leaveConversationContext() {
        photoImportID = nil
        pickerRequest = nil
        inputFocused = false
        if chatService.temporarySession != nil {
            setTemporaryMode(false) // observed identity change performs the mode reset
        } else {
            // Ordinary transient presentation reset; keep the draft/attachments.
            focusAfterCapture = nil
            navigation.attachmentTransition.cancel()
            sendFlight.cancel()
            composerState.handleContextReset()
        }
    }

    private func resetComposerForMode() {
        photoImportID = nil
        editLoadID = UUID()
        focusAfterCapture = nil
        sendFlight.cancel()
        navigation.attachmentTransition.cancel()
        awayFromLatest = false
        timestampReveal = 0
        sendFlight = AssistantSendFlightCoordinator()
        pickerRequest = nil
        showPhotoPicker = false
        showCameraPicker = false
        showFileImporter = false
        dismissComposerCamera()
        if pendingAttachments.isEmpty { scanHandoffContext = nil }
        var state = AssistantComposerState()
        state.updateFocus(inputFocused)
        state.updateDraftText(draft)
        state.updateAttachments(
            count: pendingAttachments.count,
            hasScanSuggestions: scanHandoffContext?.isVisible(with: pendingAttachments) ?? false
        )
        state.isEditing = composerCapabilities.persistentContext && editingMessageID != nil
        state.updateStreaming(isComposerStreaming)
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            composerState = state
            menuProgress = 0
            menuSurfaceVisible = false
            modeProgress = 0
            modeSurfaceVisible = false
        }
    }

    private func stopComposerRun() {
        if let session = chatService.temporarySession { session.stop() }
        else { chatService.cancelCurrentRun() }
    }

    // MARK: - Conversation

    private var conversation: some View {
        ScrollViewReader { proxy in
            ZStack(alignment: .bottom) {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if let session = chatService.temporarySession {
                            AssistantTemporaryTranscript(session: session)
                                .id(session.id)
                        } else {
                            if showsMissingKeyNotice {
                                missingKeyBanner
                            }

                            if messages.isEmpty && !chatService.isStreaming {
                                emptyState
                            }

                            if let thread = currentThread {
                                ScopedChatTranscript(
                                    thread: thread,
                                    now: transcriptNow,
                                    onEdit: beginEditing
                                )
                            }

                            if chatService.activeThreadID == currentThread?.id,
                               chatService.activeRunID != nil {
                                liveRunCard
                                    // Reserve the run's layout, but don't put its
                                    // status surface behind the travelling message.
                                    .opacity(usesMotionComposer && sendFlight.flight != nil ? 0 : 1)
                                    .id("active-run")
                            }

                            if let permission = chatService.pendingPermission {
                                permissionCard(permission)
                                    .id("permission")
                            }

                            if let thread = currentThread,
                               chatService.interruptedThreadIDs.contains(thread.id),
                               !chatService.isStreaming {
                                interruptedRunCard(thread)
                                    .id("interrupted-run")
                            }

                            if let error = chatService.lastError {
                                errorBanner(error)
                            }

                        }

                        Color.clear.frame(height: 1)
                            .accessibilityHidden(true)
                            .id("assistant.transcript.end")
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    // Bound line length even when a large window has a single chat pane.
                    .frame(maxWidth: OFJTabletMetrics.readableWidth)
                    .frame(maxWidth: .infinity)
                    .environment(\.assistantTimestampReveal, timestampReveal)
                }
                .modifier(AssistantOptionalGesture(enabled: usesHistorySidebar, gesture: transcriptPan))
                .assistantTracksCurrentDay($transcriptNow)
                .scrollIndicators(.hidden)
                .onScrollGeometryChange(for: Bool.self) { geometry in
                    geometry.contentSize.height - geometry.visibleRect.maxY > 64
                } action: { _, away in
                    awayFromLatest = away
                }
                .scrollDismissesKeyboard(.interactively)
                .scrollEdgeEffectStyle(.soft, for: .vertical)
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    // Reserve only the composer bar's own live height so floating
                    // anchored panels never push or jump the transcript.
                    Color.clear
                        .frame(height: measuredComposerHeight)
                        .allowsHitTesting(false)
                }
                .onAppear {
                    Task { @MainActor in
                        await Task.yield()
                        scrollToBottom(proxy)
                    }
                }
                .onChange(of: displayedMessageCount) {
                    scrollToBottom(proxy)
                }
                .onChange(of: temporarySessionID) {
                    scrollToBottom(proxy)
                }
                .onChange(of: chatService.temporarySession?.streamingText) {
                    if !awayFromLatest { scrollToBottom(proxy) }
                }
                .onChange(of: chatService.streamingText) {
                    if !awayFromLatest { scrollToBottom(proxy) }
                }
                .onChange(of: chatService.pendingPermission?.id) {
                    scrollToBottom(proxy)
                }
                #if DEBUG || PREVIEW
                .onChange(of: showingLive) { liveLayoutChanges += 1 }
                .task(id: liveLayoutChanges) {
                    guard liveLayoutChanges > 0 else { return }
                    // Scroll once the card has settled at its new height.
                    try? await Task.sleep(for: .milliseconds(380))
                    if !Task.isCancelled { scrollToBottom(proxy) }
                }
                #endif
                .onChange(of: inputFocused) { _, focused in
                    if focused {
                        scrollToBottom(proxy)
                    }
                }
                .onChange(of: currentThread?.id) { previous, _ in
                    #if DEBUG || PREVIEW
                    if previous != nil { showingLive = false }
                    #endif
                    guard composerCapabilities.persistentContext else { return }
                    focusAfterCapture = nil
                    sendFlight.cancel()
                    cancelEditing()
                    dismissComposerOverlay()
                }

                if awayFromLatest && displayedMessageCount > 0 && composerState.overlay == .none {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                            proxy.scrollTo("assistant.transcript.end", anchor: .bottom)
                        }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .glassEffect(.regular.interactive(), in: .circle)
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, measuredComposerHeight + 8)
                    .accessibilityLabel("Scroll to latest message")
                    .accessibilityIdentifier("assistant.scroll-latest")
                    .zIndex(2.5)
                }

                if composerState.showsProgressiveSoftness {
                    AssistantComposerDismissBackdrop(onDismiss: dismissComposerOverlay)
                    .transition(.opacity)
                    .zIndex(1)
                }

                // Anchored panels live directly above the composer in the same
                // keyboard-aware bottom stack so their origin always tracks the
                // live trigger position (resting, focused, or rotated).
                VStack(spacing: OFJSpace.s8) {
                    anchoredComposerOverlay
                        .padding(.horizontal, 16)

                    Group {
                        if usesMotionComposer {
                            motionInputBar
                        } else {
                            inputBar
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.size.height
                    } action: { newHeight in
                        let clamped = max(OFJLayout.assistantComposerRestingHeight + 24, newHeight)
                        if abs(measuredComposerHeight - clamped) > 0.5 {
                            measuredComposerHeight = clamped
                        }
                    }
                }
                .frame(maxWidth: OFJTabletMetrics.readableWidth)
                .frame(maxWidth: .infinity)
                .zIndex(2)

                if usesMotionComposer, let menuGeometry {
                    AssistantAttachmentMorphSurface(
                        progress: menuProgress,
                        target: composerState.overlay == .attachments ? 1 : 0,
                        geometry: menuGeometry,
                        options: attachmentMenuOptions,
                        onSelect: handleAttachmentMenuAction,
                        onSurfaceTap: handleMenuSurfaceTap,
                        onDismiss: dismissComposerOverlay,
                        onContentSize: { size in
                            guard abs(size.height - menuContentSize.height) > 0.5 else { return }
                            menuContentSize = size
                            refreshMenuGeometry()
                        }
                    )
                    .opacity(menuSurfaceVisible ? 1 : 0)
                    .allowsHitTesting(menuSurfaceVisible)
                    .accessibilityHidden(composerState.overlay != .attachments)
                    .zIndex(3)
                }
            }
            .overlayPreferenceValue(AssistantModelChipAnchor.self) { anchor in
                if let anchor {
                    GeometryReader { proxy in
                        let chip = proxy[anchor]
                        let width = min(280, max(1, proxy.size.width - 16))
                        let right = min(proxy.size.width - 8, max(width + 8, chip.maxX))
                        let offset = chip.minX - (right - width)
                        ZStack(alignment: .bottomTrailing) {
                            modelModePanel
                                .padding(OFJSpace.s8)
                                .frame(width: width)
                                .fixedSize(horizontal: false, vertical: true)
                                .background { AssistantMenuDismissRegion(active: composerState.isModelModeOverlayOpen, dismiss: dismissComposerOverlay) }
                                .ofjPreservesKeyboardFocus()
                                .accessibilityAction(.escape, dismissComposerOverlay)
                                .modifier(AssistantModeMorph(progress: modeProgress, chip: chip.size, offset: offset, selection: selectedModelPreference, reduceMotion: reduceMotion))
                                .allowsHitTesting(composerState.isModelModeOverlayOpen)
                                .opacity(modeSurfaceVisible ? 1 : 0)
                                .accessibilityHidden(!composerState.isModelModeOverlayOpen)
                        }
                        .frame(width: right, height: max(0, chip.maxY), alignment: .bottomTrailing)
                    }
                }
            }
            .coordinateSpace(.named(AssistantComposerStage.coordinateSpace))
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .global)
            } action: { frame in
                composerFrames.stageGlobalOrigin = frame.origin
                if stageSize != frame.size { stageSize = frame.size }
            }
            .overlay {
                if usesMotionComposer {
                    AssistantSendFlightLayer(coordinator: sendFlight)
                }
            }
            .environment(sendFlight)
            .animation(composerSoftnessAnimation, value: composerState.showsProgressiveSoftness)
            // The motion composer's attachment panel runs on its own springs;
            // only the model-mode panel uses the shared anchored animation.
            .animation(composerAnchoredAnimation, value: usesMotionComposer
                ? composerState.overlay == .modelMode
                : composerState.overlay != .none)
            .animation(composerAnchoredAnimation, value: usesMotionComposer ? false : composerState.overlay == .modelMode)
        }
    }

    private var modelModePanel: some View {
        AssistantModelModePanel(
            selection: selectedModelPreference,
            onSelect: selectModelPreference
        )
    }

    private func selectModelPreference(_ preference: ChatModelPreference) {
        chatModelPreferenceRawValue = preference.rawValue
        dismissComposerOverlay()
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if let session = chatService.temporarySession {
                if !session.messages.isEmpty {
                    proxy.scrollTo("assistant.transcript.end", anchor: .bottom)
                } else {
                    proxy.scrollTo("assistant.temporary.empty", anchor: .top)
                }
            } else if chatService.pendingPermission != nil {
                proxy.scrollTo("permission", anchor: .bottom)
            } else if chatService.isStreaming {
                proxy.scrollTo("active-run", anchor: .bottom)
            } else if let thread = currentThread,
                      chatService.interruptedThreadIDs.contains(thread.id) {
                proxy.scrollTo("interrupted-run", anchor: .bottom)
            } else if let last = messages.last {
                proxy.scrollTo(last.id, anchor: .bottom)
            }
        }
    }

    // MARK: - Live Run

    private var liveRunCard: some View {
        TimelineView(.periodic(from: .now, by: 1)) { timeline in
            let elapsed = max(0, timeline.date.timeIntervalSince(chatService.activeStartedAt ?? timeline.date))
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(runStatus(at: timeline.date))
                            .font(.subheadline.weight(.semibold))
                        Text(elapsedLabel(elapsed))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .ofjNumericTextTransition(value: elapsed)
                    }
                    Spacer()
                    Button {
                        chatService.cancelCurrentRun()
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.plain)
                }

                if !chatService.streamingText.isEmpty {
                    Text(ChatBubble.markdown(chatService.streamingText))
                        .font(.body)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("assistant.run-card")
        }
    }

    private func runStatus(at date: Date) -> String {
        switch chatService.activePhase ?? .queued {
        case .queued, .preparing:
            return "Preparing…"
        case .waitingForProvider:
            let provider = chatService.activeProviderName ?? "provider"
            let phaseElapsed = date.timeIntervalSince(chatService.activePhaseStartedAt ?? date)
            return phaseElapsed >= 3
                ? "Still waiting for \(provider)…"
                : "Waiting for \(provider)…"
        case .executingTools:
            return "Running tools…"
        case .awaitingApproval:
            return "Waiting for approval"
        case .finalizing:
            return "Finalizing…"
        case .suspended:
            return "Suspended"
        case .completed:
            return "Completed"
        case .failed:
            return "Failed"
        case .cancelled:
            return "Cancelled"
        }
    }

    private func elapsedLabel(_ seconds: TimeInterval) -> String {
        let whole = max(0, Int(seconds))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    // MARK: - Permission Card

    private func permissionCard(_ request: ChatPermissionRequest) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(request.title, systemImage: ChatToolRegistry.icon(for: request.toolName))
                .font(.headline)

            ForEach(Array(request.detailLines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button("Deny") {
                    chatService.resolvePermission(.denied)
                }
                .buttonStyle(.glass)

                Spacer()

                if request.calculatorDraft != nil {
                    Button("Review & Save") {
                        openCalculatorReview(request)
                    }
                    .buttonStyle(.glassProminent)
                } else {
                    Button("Allow") {
                        chatService.resolvePermission(.approved)
                    }
                    .buttonStyle(.glassProminent)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(.orange.opacity(0.12)), in: .rect(cornerRadius: 20))
    }

    private func openCalculatorReview(_ request: ChatPermissionRequest) {
        guard let draft = request.calculatorDraft else { return }
        calculatorReview = CalculatorReviewSession(draft: draft)
    }

    private func existingCalculator(for draft: CalculatorReviewDraft) -> SavedFood? {
        guard let id = draft.existingID else { return nil }
        var descriptor = FetchDescriptor<SavedFood>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }

    // MARK: - Error Banner

    private func interruptedRunCard(_ thread: ChatThread) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "pause.circle.fill")
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Assistant run suspended")
                        .font(.subheadline.weight(.semibold))
                    Text("Continue from the last complete provider boundary. No request is sent automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Continue") {
                    Task { await chatService.resumeInterruptedRun(in: thread) }
                }
                .buttonStyle(.glassProminent)
                .accessibilityIdentifier("assistant.continue")
            }
            if let partial = latestInterruptedRun(in: thread)?.partialVisibleAnswer,
               !partial.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Saved partial answer")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(ChatBubble.markdown(partial))
                        .font(.caption)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(12)
        .glassEffect(.regular.tint(.orange.opacity(0.12)), in: .rect(cornerRadius: 14))
    }

    private func latestInterruptedRun(in thread: ChatThread) -> ChatAgentRun? {
        (thread.agentRuns ?? [])
            .filter { $0.state == .interrupted }
            .max { $0.updatedAt < $1.updatedAt }
    }

    private func dismissNoticeButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.caption.weight(.semibold))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Dismiss notice")
    }

    private func errorBanner(_ error: ChatError) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text(error.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                dismissNoticeButton {
                    if case .noAPIKey(let provider) = error {
                        dismissedKeyProvider = provider
                    }
                    chatService.lastError = nil
                }
            }

            if let thread = currentThread, thread.safeMessages.last?.role != .model {
                HStack {
                    Button("Retry Step") {
                        Task { await chatService.retryFailedStep(in: thread) }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.glassProminent)

                    Button("Retry Run") {
                        Task { await chatService.retry(in: thread) }
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.glass)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .glassEffect(.regular.tint(.red.opacity(0.12)), in: .rect(cornerRadius: 12))
        .task(id: error.localizedDescription) {
            guard case .noAPIKey(let provider) = error,
                  await credentialNoticeCanExpire(),
                  case .noAPIKey(let current) = chatService.lastError,
                  current == provider else { return }
            dismissedKeyProvider = provider
            chatService.lastError = nil
        }
    }

    private func credentialNoticeCanExpire() async -> Bool {
        do {
            try await Task.sleep(for: .seconds(12))
            return !voiceOverEnabled && !Task.isCancelled
        } catch {
            return false
        }
    }

    // MARK: - Empty / Onboarding States

    private var emptyState: some View {
        VStack(spacing: 20) {
            ContentUnavailableView {
                Label("Ask the Assistant", systemImage: "sparkles")
            } description: {
                Text("It can read your journal, log foods with your approval, search the web, and build nutrition calculators from menus or PDFs. [AI-generated responses are not medical advice.](ofj://assistant-sources)")
                    .tint(.secondary)
                    .environment(\.openURL, OpenURLAction { _ in
                        showHealthSources = true
                        return .handled
                    })
            }

            // Keep the contextual scan suggestions when photos are staged.
            let showStarters = (!AssistantScanHandoffFeature.isEnabled() || pendingAttachments.isEmpty)
                && composerState.showsEmptyStateStarters && draft.isEmpty && editingMessageID == nil
                && !(usesSavedPrompts && savedPrompts.startersHidden)
            if showStarters {
                VStack(spacing: 8) {
                    ForEach(AssistantStarterPrompt.defaults) { starter in
                        suggestionChip(starter)
                    }
                }
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .offset(y: 6))
                )
            }
        }
        .padding(.top, 40)
        .animation(composerOpacityAnimation, value: composerState.showsEmptyStateStarters)
        .animation(composerOpacityAnimation, value: pendingAttachments.isEmpty)
        .animation(composerOpacityAnimation, value: savedPrompts.startersHidden)
    }

    @ViewBuilder
    private func suggestionChip(_ starter: AssistantStarterPrompt) -> some View {
        let label = Text(starter.title)
            .font(.subheadline)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        if usesSavedPrompts {
            // Tap fills the draft; touch and hold offers saving or hiding.
            Menu {
                Button { applyStarter(starter) } label: { Label("Use Prompt", systemImage: "text.insert") }
                Button {
                    withAnimation(composerSurfaceAnimation) { _ = savedPrompts.add(text: starter.text) }
                } label: {
                    Label("Save as Prompt", systemImage: "text.badge.plus")
                }
                Button { savedPrompts.startersHidden = true } label: {
                    Label("Hide Suggestions", systemImage: "eye.slash")
                }
            } label: {
                label
            } primaryAction: {
                applyStarter(starter)
            }
            .menuIndicator(.hidden)
            .buttonStyle(.glass)
            .accessibilityHint("Fills your message without sending. Touch and hold for more options.")
        } else {
            Button { applyStarter(starter) } label: { label }
                .buttonStyle(.glass)
        }
    }

    private func applyStarter(_ starter: AssistantStarterPrompt) {
        guard composerCapabilities.persistentContext else { return }
        draft = starter.text
        inputFocused = true
    }

    private var showsMissingKeyNotice: Bool {
        guard !chatService.hasAPIKey, dismissedKeyProvider != chatService.providerDisplayName else { return false }
        if case .noAPIKey(let provider) = chatService.lastError, provider == chatService.providerDisplayName {
            return false
        }
        return true
    }

    private var missingKeyBanner: some View {
        HStack {
            Label("Add your AI provider’s API key in Settings to use the Assistant.", systemImage: "key.fill")
                .font(.caption)
            Spacer()
            dismissNoticeButton { dismissedKeyProvider = chatService.providerDisplayName }
        }
        .foregroundStyle(.secondary)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassEffect(.regular.tint(.orange.opacity(0.12)), in: .rect(cornerRadius: 14))
        .task(id: chatService.providerDisplayName) {
            let provider = chatService.providerDisplayName
            if await credentialNoticeCanExpire(), provider == chatService.providerDisplayName {
                dismissedKeyProvider = provider
            }
        }
    }

    // MARK: - Input Bar

    @ViewBuilder
    private var anchoredComposerOverlay: some View {
        switch composerState.overlay {
        case .none:
            EmptyView()
        case .attachments where usesMotionComposer:
            // The motion composer's `+` grows into its own panel surface.
            EmptyView()
        case .attachments:
            AssistantAttachmentActionPanel(
                canAttachCamera: remainingImageAttachmentSlots > 0
                    && UIImagePickerController.isSourceTypeAvailable(.camera),
                canAttachPhoto: remainingImageAttachmentSlots > 0,
                remainingImageSlots: remainingImageAttachmentSlots,
                onTakePhoto: { handleAttachmentMenuAction(.camera) },
                onPhotoLibrary: { handleAttachmentMenuAction(.library) },
                onAttachPDF: { handleAttachmentMenuAction(.pdf) },
                onDismiss: dismissComposerOverlay
            )
        case .modelMode:
            EmptyView()
        }
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            if composerState.showsScanSuggestionTray,
               let scanHandoffContext,
               scanHandoffContext.isVisible(with: pendingAttachments) {
                AssistantScanSuggestionTray(
                    context: scanHandoffContext,
                    imageLimit: Self.maximumImageAttachments,
                    onSelect: applySuggestion,
                    onDismiss: {
                        withAnimation(composerSurfaceAnimation) {
                            self.scanHandoffContext = nil
                        }
                    }
                )
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .move(edge: .bottom))
                )
            }

            if photoImportID != nil {
                Label("Preparing photos…", systemImage: "photo.stack")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            GlassEffectContainer(spacing: 8) {
                HStack(alignment: .bottom, spacing: 8) {
                    Button {
                        toggleComposerOverlay(.attachments)
                    } label: {
                        Image(systemName: "plus")
                            .font(.body.weight(.semibold))
                            .rotationEffect(.degrees(
                                reduceMotion ? 0 : composerState.attachmentTriggerRotationDegrees
                            ))
                            .animation(composerAnchoredAnimation, value: composerState.overlay)
                    }
                    .buttonStyle(.plain)
                    .frame(
                        width: OFJLayout.assistantComposerRestingHeight,
                        height: OFJLayout.assistantComposerRestingHeight
                    )
                    .contentShape(Circle())
                    .glassEffect(
                        composerState.overlay == .attachments
                            ? .regular.tint(Color.accentColor.opacity(0.22)).interactive()
                            : .regular.interactive(),
                        in: .circle
                    )
                    .glassEffectID("composer.add", in: composerGlassNamespace)
                    .ofjPreservesKeyboardFocus()
                    .disabled(chatService.isStreaming)
                    .accessibilityLabel(
                        composerState.overlay == .attachments
                            ? "Close attachment menu"
                            : "Add attachment"
                    )
                    .accessibilityIdentifier("assistant.attach")

                    // Continuous morphing composer surface: keeps one stable
                    // TextField identity across compact, focused, editing, and
                    // attachment states so first responder and cursor never drop.
                    VStack(alignment: .leading, spacing: 0) {
                        if editingMessageID != nil {
                            editingHeaderRow
                                .transition(composerContentTransition)
                        }

                        if !pendingAttachments.isEmpty {
                            Group {
                                if AssistantScanHandoffFeature.isEnabled() {
                                    AssistantComposerAttachmentStrip(
                                        attachments: pendingAttachments,
                                        scanContext: scanHandoffContext,
                                        transition: navigation.attachmentTransition,
                                        isSoftened: composerState.softensUnderlyingAttachments,
                                        onRemove: removePendingAttachment
                                    )
                                } else {
                                    legacyPendingAttachmentsRow
                                }
                            }
                            .padding(.horizontal, OFJSpace.s12)
                            .padding(.top, editingMessageID == nil ? OFJSpace.s8 : OFJSpace.s4)
                            .padding(.bottom, OFJSpace.s4)
                            .transition(composerContentTransition)
                        }

                        HStack(alignment: .bottom, spacing: OFJSpace.s6) {
                            TextField("Ask about your nutrition…", text: composerDraft, axis: .vertical)
                                .lineLimit(1...5)
                                .focused($legacyInputFocused)
                                .padding(.vertical, 12)
                                .accessibilityIdentifier("assistant.input")

                            if !chatService.isStreaming {
                                modelModeTrigger
                            }
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, chatService.isStreaming ? 14 : 8)
                        .frame(minHeight: OFJLayout.assistantComposerRestingHeight)
                    }
                    .clipShape(
                        .rect(cornerRadius: composerState.composerCornerRadius, style: .continuous)
                    )
                    .glassEffect(
                        .regular.interactive(),
                        in: .rect(cornerRadius: composerState.composerCornerRadius)
                    )
                    .glassEffectID("composer.surface", in: composerGlassNamespace)

                    if chatService.isStreaming {
                        Button {
                            chatService.cancelCurrentRun()
                        } label: {
                            Image(systemName: "stop.fill")
                                .font(.body.weight(.semibold))
                                .foregroundStyle(.red)
                        }
                        .buttonStyle(.plain)
                        .frame(
                            width: OFJLayout.assistantComposerRestingHeight,
                            height: OFJLayout.assistantComposerRestingHeight
                        )
                        .contentShape(Circle())
                        .glassEffect(.regular.interactive(), in: .circle)
                        .glassEffectID("composer.primary", in: composerGlassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                        .accessibilityLabel("Stop Assistant")
                        .accessibilityIdentifier("assistant.stop")
                    } else {
                        Button {
                            sendMessage(draft)
                        } label: {
                            Image(systemName: "arrow.up")
                                .font(.body.weight(.bold))
                        }
                        .buttonStyle(.plain)
                        .frame(
                            width: OFJLayout.assistantComposerRestingHeight,
                            height: OFJLayout.assistantComposerRestingHeight
                        )
                        .contentShape(Circle())
                        .glassEffect(
                            .regular.tint(Color.accentColor.opacity(0.35)).interactive(),
                            in: .circle
                        )
                        .glassEffectID("composer.primary", in: composerGlassNamespace)
                        .glassEffectTransition(.matchedGeometry)
                        .disabled(sendDisabled)
                        .opacity(sendDisabled ? 0.5 : 1)
                        .accessibilityIdentifier("assistant.send")
                    }
                }
            }
            .animation(composerSurfaceAnimation, value: composerState.surfaceMode)
            .animation(composerSurfaceAnimation, value: editingMessageID != nil)
            .animation(composerSurfaceAnimation, value: pendingAttachments.count)
            .animation(composerSurfaceAnimation, value: chatService.isStreaming)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: composerState.overlay)

        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 4)
        .animation(composerOpacityAnimation, value: composerState.showsScanSuggestionTray)
    }

    // MARK: - Motion composer (Preview/Debug)

    private var motionInputBar: some View {
        let scope = temporarySessionID
        return VStack(spacing: 6) {
            #if DEBUG || PREVIEW
            if showingLive && composerCapabilities.persistentContext && isSelected {
                AssistantLivePanel(service: chatService, viewfinderHeight: liveViewfinderHeight, thread: {
                    if let currentThread { return currentThread }
                    let thread = ChatThread()
                    modelContext.insert(thread)
                    activeThread = thread
                    return thread
                }, onLayoutChange: { liveLayoutChanges += 1 },
                   dismiss: { withAnimation(composerSurfaceAnimation) { showingLive = false } })
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .bottom)))
                .onDisappear { showingLive = false }
            }
            #endif
            if composerState.showsScanSuggestionTray,
               let scanHandoffContext,
               scanHandoffContext.isVisible(with: pendingAttachments) {
                AssistantScanSuggestionTray(
                    context: scanHandoffContext,
                    imageLimit: Self.maximumImageAttachments,
                    onSelect: applySuggestion,
                    onDismiss: {
                        withAnimation(composerSurfaceAnimation) {
                            self.scanHandoffContext = nil
                        }
                    }
                )
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .move(edge: .bottom))
                )
            }

            if showsSavedPromptsBar {
                AssistantSavedPromptsBar(
                    allowsManagement: composerCapabilities.savedPrompts,
                    onUse: useSavedPrompt,
                    onEdit: { savedPromptSheet = .edit($0) },
                    onManage: { savedPromptSheet = .manage }
                )
                .transition(
                    reduceMotion
                        ? .opacity
                        : .opacity.combined(with: .move(edge: .bottom))
                )
            }

            if photoImportID != nil {
                Label("Preparing photos…", systemImage: "photo.stack")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            AssistantMotionComposer(
                draft: composerDraft,
                inputFocused: $inputFocused,
                attachments: pendingAttachments,
                scanContext: scanHandoffContext,
                isExpanded: composerState.surfaceMode == .expanded,
                isEditing: composerCapabilities.persistentContext && editingMessageID != nil,
                isStreaming: isComposerStreaming,
                conversationIdentity: temporarySessionID,
                canSend: !sendDisabled,
                hidesAddControl: menuSurfaceVisible,
                isMenuOpen: composerState.overlay == .attachments,
                softensAttachments: composerState.softensUnderlyingAttachments,
                modelPreference: selectedModelPreference,
                isModelPanelOpen: modeSurfaceVisible,
                transition: navigation.attachmentTransition,
                images: sendFlight.images,
                frames: composerFrames,
                textController: composerText,
                onSavePrompt: savePromptAction,
                onAddButtonFrame: { _ in
                    refreshMenuGeometry()
                },
                onToggleMenu: { toggleComposerOverlay(.attachments) },
                onToggleModelMode: { toggleComposerOverlay(.modelMode) },
                menuExperiment: menuExperiment,
                attachmentOptions: attachmentMenuOptions,
                onNativeAttachment: handleAttachmentMenuAction,
                onNativeMode: selectModelPreference,
                onRemove: removePendingAttachment,
                onSend: {
                    guard temporarySessionID == scope else { return }
                    sendMotionDraft()
                },
                onStop: {
                    guard temporarySessionID == scope else { return }
                    stopComposerRun()
                },
                onCancelEdit: {
                    guard composerCapabilities.persistentContext, scope == nil else { return }
                    cancelEditing()
                }
            )
            .sensoryFeedback(.impact(flexibility: .soft), trigger: composerState.overlay)

        }
        .padding(.horizontal, 13)
        .padding(.top, 8)
        .padding(.bottom, composerBottomGap)
        .animation(composerOpacityAnimation, value: composerState.showsScanSuggestionTray)
        .animation(composerSurfaceAnimation, value: showsSavedPromptsBar)
    }

    #if DEBUG || PREVIEW
    /// Leaves room for the latest reply on short screens and above the keyboard.
    private var liveViewfinderHeight: CGFloat {
        guard stageSize.height > 0 else { return 240 }
        return keyboardVisible ? 140 : min(312, max(150, stageSize.height * 0.38))
    }
    #endif

    private var composerBottomGap: CGFloat {
        keyboardVisible ? AssistantMotionComposerMetrics.keyboardBottomGap : AssistantMotionComposerMetrics.restingBottomGap
    }

    private var savePromptAction: ((String) -> Void)? {
        guard usesSavedPrompts, composerCapabilities.savedPrompts else { return nil }
        return { text in saveSelectionAsPrompt(text) }
    }

    /// Hidden on a short landscape screen while typing, where the keyboard
    /// leaves no room for an extra row above the composer.
    private var showsSavedPromptsBar: Bool {
        usesSavedPrompts && !savedPrompts.prompts.isEmpty
            && !(keyboardVisible && verticalSizeClass == .compact)
    }

    /// Saves the exact selected text without touching the draft.
    private func saveSelectionAsPrompt(_ text: String) {
        guard composerCapabilities.savedPrompts else { return }
        guard let result = withAnimation(composerSurfaceAnimation, { savedPrompts.add(text: text) }) else { return }
        UIAccessibility.post(
            notification: .announcement,
            argument: result.isNew ? "Saved as a prompt above the message field." : "This prompt is already saved."
        )
    }

    /// Fills the editable draft at the caret. Never sends, never replaces
    /// text the user already typed.
    private func useSavedPrompt(_ prompt: AssistantSavedPrompt) {
        dismissComposerOverlay()
        if draft.isEmpty {
            draft = prompt.text
        } else if !composerText.insert(prompt.text) {
            draft = AssistantPromptInsertion.inserting(prompt.text, into: draft, selection: nil).text
        }
        inputFocused = true
    }

    private var composerCameraAvailable: Bool {
        AssistantComposerDemo.isActive || UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private var attachmentMenuOptions: [AssistantAttachmentMenuOption] {
        var items = AssistantAttachmentMenuOption.options(
            remainingImageSlots: remainingImageAttachmentSlots,
            cameraAvailable: composerCameraAvailable,
            isSample: AssistantComposerDemo.isActive && AssistantComposerDemo.mode != .menuReview
        )
        #if DEBUG || PREVIEW
        if composerCapabilities.persistentContext && !AssistantComposerDemo.isActive {
            items.append(.init(action: .live, title: "Live", subtitle: "Talk and show food",
                               systemImage: "waveform", isEnabled: !showingLive && !chatService.hasActiveRun))
        }
        #endif
        return items
    }

    /// Opens or folds the `+` surface. One spring value drives the morph;
    /// retargeting mid-flight reverses from wherever it is.
    private func syncAttachmentMenu(open: Bool) {
        var immediate = Transaction()
        immediate.disablesAnimations = true
        if open {
            refreshMenuGeometry()
            guard menuGeometry != nil else { return }
            if reduceMotion {
                // No geometry motion: the finished panel crossfades in.
                withTransaction(immediate) { menuProgress = 1 }
                withAnimation(.easeInOut(duration: 0.15)) { menuSurfaceVisible = true }
                return
            }
            if !menuSurfaceVisible {
                withTransaction(immediate) {
                    menuProgress = 0
                    menuSurfaceVisible = true
                }
            }
            withAnimation(AssistantAttachmentMorphGeometry.openSpring) { menuProgress = 1 }
            return
        }

        guard menuSurfaceVisible else { return }
        if closesMenuInstantly {
            closesMenuInstantly = false
            withTransaction(immediate) {
                menuProgress = 0
                menuSurfaceVisible = false
            }
            return
        }
        if reduceMotion {
            withAnimation(.easeInOut(duration: 0.12)) {
                menuSurfaceVisible = false
            } completion: {
                if composerState.overlay != .attachments {
                    var reset = Transaction()
                    reset.disablesAnimations = true
                    withTransaction(reset) { menuProgress = 0 }
                }
            }
            return
        }
        withAnimation(AssistantAttachmentMorphGeometry.closeSpring, completionCriteria: .removed) {
            menuProgress = 0
        } completion: {
            // A re-open during the fold keeps the surface.
            if composerState.overlay != .attachments && menuProgress == 0 {
                withTransaction(immediate) { menuSurfaceVisible = false }
            }
        }
    }

    /// Folds back into the `+` wherever it is now (attaching a photo or the
    /// keyboard moving re-lays out the composer while the panel is up).
    private func refreshMenuGeometry() {
        let add = composerFrames.addButton
        guard AssistantAttachmentFlightPlan.isUsable(add) else { return }
        let geometry = AssistantAttachmentMorphGeometry(
            addButton: add,
            contentSize: CGSize(width: AssistantMotionComposerMetrics.panelWidth, height: menuContentSize.height),
            horizontalLimit: stageSize.width > 0 ? stageSize.width - 8 : nil
        )
        if geometry != menuGeometry {
            menuGeometry = geometry
        }
    }

    /// Tapping the growing surface before it settles reverses it; tapping a
    /// folding surface (still covering the `+`) re-opens it.
    private func handleMenuSurfaceTap(progress: Double) {
        let isOpen = composerState.overlay == .attachments
        if isOpen, progress < AssistantAttachmentMorphGeometry.interactiveThreshold {
            dismissComposerOverlay()
        } else if !isOpen {
            toggleComposerOverlay(.attachments)
        }
    }

    private func acceptsAttachment(_ request: AttachmentRequest?) -> Bool {
        guard let request else { return false }
        return request == pickerRequest && request.sessionID == temporarySessionID
            && isSelected && scenePhase != .background
    }

    private func handleAttachmentMenuAction(_ action: AssistantAttachmentMenuOption.Action) {
        let request = AttachmentRequest(sessionID: temporarySessionID)
        pickerRequest = request
        switch action {
        #if DEBUG || PREVIEW
        case .live:
            pickerRequest = nil
            dismissComposerOverlay()
            inputFocused = false
            withAnimation(composerSurfaceAnimation) { showingLive = true }
        #endif
        case .camera:
            if usesMotionComposer { openComposerCamera() }
            else {
                dismissComposerOverlay()
                showCameraPicker = true
            }
        case .library:
            guard remainingImageAttachmentSlots > 0 else { return }
            #if DEBUG
            if AssistantComposerDemo.isActive {
                dismissComposerOverlay()
                attachDemoSamplePhoto(request: request)
                return
            }
            #endif
            refocusAfterPicker = inputFocused
            dismissComposerOverlay()
            showPhotoPicker = true
        case .pdf:
            refocusAfterPicker = false
            dismissComposerOverlay()
            showFileImporter = true
        }
    }

    private func openComposerCamera() {
        guard remainingImageAttachmentSlots > 0, composerCameraAvailable else { return }
        let panel = menuExperiment == .custom
            ? menuGeometry.map { $0.rect(at: menuProgress) }
            : (AssistantAttachmentFlightPlan.isUsable(composerFrames.addButton) ? composerFrames.addButton : nil)
        let origin = panel.map {
            $0.offsetBy(dx: composerFrames.stageGlobalOrigin.x, dy: composerFrames.stageGlobalOrigin.y)
        }
        inputFocused = false
        closeAttachmentMenuInstantly()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            cameraRequest = AssistantComposerCameraRequest(
                origin: origin,
                originRadius: menuExperiment == .custom
                    ? (menuGeometry?.cornerRadius(at: menuProgress) ?? AssistantMotionComposerMetrics.panelRadius)
                    : (panel?.height ?? 0) / 2,
                usesSample: AssistantComposerDemo.isActive
            )
        }
    }

    private func closeAttachmentMenuInstantly() {
        if composerState.overlay == .attachments {
            closesMenuInstantly = true
        }
        composerState.dismissOverlay()
    }

    private func dismissComposerCamera() {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            cameraRequest = nil
        }
    }

    /// The frozen camera frame is lifted into the transition layer at its
    /// exact on-screen frame before the camera goes away, then contracts into
    /// its tile once the composer lays the tile out. The photo is staged in
    /// the draft first; the decoration can never lose it.
    private func attachComposerCameraCapture(_ capture: AssistantCapturedPhoto) {
        guard remainingImageAttachmentSlots > 0 else {
            dismissComposerCamera()
            return
        }
        let attachment = ChatDraftAttachment(data: capture.jpeg, mimeType: "image/jpeg", filename: "camera-photo.jpg")
        sendFlight.images.store(
            AssistantComposerImageCache.Entry(thumbnail: capture.snapshot, pixelSize: capture.snapshot.size),
            for: attachment.id
        )
        let handoffID = UUID()
        let transition = navigation.attachmentTransition
        transition.stage(
            handoffID: handoffID,
            snapshot: capture.snapshot,
            cornerRadius: AssistantMotionComposerMetrics.cameraRadius,
            source: .cameraCapture,
            motion: .contract
        )
        // The contraction itself is the insertion animation. Lay out the
        // concealed destination at its final position behind the camera
        // before letting the snapshot fly. Animating the strip insertion
        // independently makes its UIKit anchor report a transient position
        // below the final tile, producing a visible jump on the handoff.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            transition.land(handoffID: handoffID, on: attachment.id)
            pendingAttachments.append(attachment)
            composerState.updateAttachments(
                count: pendingAttachments.count,
                hasScanSuggestions: scanHandoffContext?.isVisible(with: pendingAttachments) ?? false
            )
        }
        // Once the photo has landed, put the caret back in the message so the
        // next thing typed describes it. Cancel and failure never get here.
        focusAfterCapture = attachment.id
        UIAccessibility.post(notification: .announcement, argument: "Photo added to your message. Nothing is sent until you tap Send.")
    }

    /// Raises the keyboard only after the camera copy has landed and
    /// dissolved and the camera is gone. Moving the composer earlier would
    /// pull the tile out from under a flight aimed at its settled frame.
    /// UIKit's text view keeps its own caret/selection across the camera,
    /// so existing text and selection are preserved.
    private func focusComposerAfterCaptureIfReady() {
        guard let attachmentID = focusAfterCapture,
              cameraRequest == nil,
              navigation.attachmentTransition.phase == .idle
        else { return }
        focusAfterCapture = nil
        Task { @MainActor in
            // Let the landed copy finish its 0.1 s dissolve first.
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 250 : 120))
            guard isSelected,
                  scenePhase == .active,
                  cameraRequest == nil,
                  !sidebarMounted,
                  composerState.overlay == .none,
                  pendingAttachments.contains(where: { $0.id == attachmentID })
            else { return }
            inputFocused = true
        }
    }

    /// Sends the draft and flies its photos and text from their composer
    /// frames to their transcript destinations while the composer and the
    /// keyboard contract. A streaming run turns the control into Stop.
    private func sendMotionDraft() {
        if let session = chatService.temporarySession {
            if session.isStreaming {
                session.stop()
            } else if photoImportID == nil, session.send(draft, attachments: pendingAttachments, modelPreference: selectedModelPreference) {
                pickerRequest = nil
                session.composer = AssistantComposerDraft()
                scanHandoffContext = nil
                composerState.handleMessageSubmitted()
                inputFocused = false
            }
            return
        }
        if chatService.isStreaming {
            chatService.cancelCurrentRun()
            return
        }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard photoImportID == nil, !text.isEmpty || !pendingAttachments.isEmpty else { return }

        // Capture every source before anything changes.
        let draftImages = pendingAttachments.filter(\.isImage)
        let imageSources: [(ChatDraftAttachment, CGRect, UIImage)] = draftImages.compactMap { attachment in
            guard let frame = composerFrames.tiles[attachment.id],
                  let image = sendFlight.images.entry(for: attachment.id)?.thumbnail
            else { return nil }
            return (attachment, frame, image)
        }
        let textSource = composerFrames.textField
        closeAttachmentMenuInstantly()

        guard let messageID = submitDraft(text),
              let message = currentThread?.safeMessages.first(where: { $0.id == messageID })
        else { return }

        var items: [AssistantSendFlightCoordinator.Item] = []
        let sentImages = message.safeAttachments.filter(\.isImage)
        var claimed = Set<UUID>()
        for (draftAttachment, frame, image) in imageSources {
            guard let sent = sentImages.first(where: { !claimed.contains($0.id) && $0.data == draftAttachment.data }) else {
                continue
            }
            claimed.insert(sent.id)
            sendFlight.images.alias(draftAttachment.id, to: sent.id)
            items.append(.init(
                id: .attachment(sent.id),
                source: frame,
                content: .image(
                    image,
                    sourceRadius: AssistantMotionComposerMetrics.tileRadius,
                    targetRadius: AssistantMotionComposerMetrics.sentPhotoRadius
                )
            ))
        }
        if !text.isEmpty {
            items.append(.init(id: .text(messageID: messageID), source: textSource, content: .text(text)))
        }
        // Ghosts appear at their sources in the same update that clears the
        // draft, so nothing blinks.
        sendFlight.begin(messageID: messageID, items: items)
        inputFocused = false
    }

    private var editingHeaderRow: some View {
        VStack(spacing: 0) {
            HStack(spacing: OFJSpace.s8) {
                Label("Editing message", systemImage: "pencil")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", action: cancelEditing)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, OFJSpace.s8)
                    .padding(.vertical, OFJSpace.s4)
                    .contentShape(Capsule())
                    .ofjPreservesKeyboardFocus()
            }
            .padding(.horizontal, 14)
            .padding(.top, OFJSpace.s8)
            .padding(.bottom, OFJSpace.s6)
            .accessibilityIdentifier("assistant.editing-message")

            Divider()
                .overlay(Color.secondary.opacity(0.2))
                .padding(.horizontal, 12)
        }
    }

    private var modelModeTrigger: some View {
        let isHighlighted = selectedModelPreference == .smart || composerState.isModelModeOverlayOpen
        return Button {
            toggleComposerOverlay(.modelMode)
        } label: {
            HStack(spacing: OFJSpace.s4) {
                Image(systemName: selectedModelPreference.composerSymbol)
                    .font(.caption2.weight(.semibold))
                Text(selectedModelPreference.displayName)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isHighlighted ? Color.accentColor : .secondary)
            .padding(.horizontal, OFJSpace.s8)
            .padding(.vertical, OFJSpace.s6)
            .background(
                (isHighlighted ? Color.accentColor : Color.secondary).opacity(
                    composerState.isModelModeOverlayOpen ? 0.20 : 0.12
                ),
                in: Capsule()
            )
            .frame(minHeight: OFJLayout.minimumHitTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .ofjPreservesKeyboardFocus()
        .accessibilityLabel("Assistant mode, \(selectedModelPreference.displayName)")
        .accessibilityHint("Choose between Fast and Smart reasoning modes")
        .accessibilityIdentifier("assistant.model-mode")
        .anchorPreference(key: AssistantModelChipAnchor.self, value: .bounds) { $0 }
    }

    private var legacyPendingAttachmentsRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(pendingAttachments) { attachment in
                    HStack(spacing: 6) {
                        if attachment.isImage, let image = UIImage(data: attachment.data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 28, height: 28)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                        } else {
                            Image(systemName: "doc.fill")
                                .foregroundStyle(.secondary)
                        }
                        Text(attachment.isImage ? "Photo" : attachment.filename)
                            .font(.caption)
                            .lineLimit(1)
                        Button {
                            pendingAttachments.removeAll { $0.id == attachment.id }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .glassEffect(in: .capsule)
                }
            }
        }
    }

    private var composerSurfaceAnimation: Animation? {
        OFJMotion.resolved(OFJMotion.composerSurfaceSpring, reduceMotion: reduceMotion)
    }

    private var composerAnchoredAnimation: Animation? {
        OFJMotion.resolved(OFJMotion.anchoredPanelSpring, reduceMotion: reduceMotion)
    }

    private var composerSoftnessAnimation: Animation? {
        OFJMotion.resolved(OFJMotion.softnessTransition, reduceMotion: reduceMotion)
    }

    private var composerOpacityAnimation: Animation {
        OFJMotion.resolvedOpacity(reduceMotion: reduceMotion)
    }

    private var composerContentTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top))
    }

    private func toggleComposerOverlay(_ target: AssistantComposerOverlay) {
        withAnimation(composerAnchoredAnimation) {
            composerState.toggleOverlay(target)
        }
    }

    /// Keyboard input comes from a separate system surface. Treat its first
    /// draft edit like an outside tap while the composer menu owns input.
    private var composerDraft: Binding<String> {
        let session = chatService.temporarySession
        return Binding(get: { session?.composer.text ?? regularComposer.text }, set: { value in
            // Reject callbacks scoped to an earlier conversation identity.
            // Temporary text is owned by its session, never the normal draft.
            guard temporarySessionID == session?.id else { return }
            guard composerState.overlay == .none else {
                dismissComposerOverlay()
                return
            }
            draft = value
        })
    }

    private func dismissComposerOverlay() {
        guard composerState.overlay != .none else { return }
        withAnimation(composerAnchoredAnimation) {
            composerState.dismissOverlay()
        }
    }

    private func syncComposerAttachmentsState() {
        let hasSuggestions = scanHandoffContext?.isVisible(with: pendingAttachments) ?? false
        withAnimation(composerSurfaceAnimation) {
            composerState.updateAttachments(
                count: pendingAttachments.count,
                hasScanSuggestions: hasSuggestions
            )
        }
    }

    private func removePendingAttachment(_ attachment: ChatDraftAttachment) {
        if navigation.attachmentTransition.conceals(attachment.id) {
            navigation.attachmentTransition.cancel()
        }
        withAnimation(composerSurfaceAnimation) {
            pendingAttachments.removeAll { $0.id == attachment.id }
            syncComposerAttachmentsState()
        }
    }

    private var sendDisabled: Bool {
        photoImportID != nil || isComposerStreaming
            || (draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && pendingAttachments.isEmpty)
    }

    private var remainingImageAttachmentSlots: Int {
        guard photoImportID == nil else { return 0 }
        return AssistantImageLimits.remainingSlots(in: pendingAttachments)
    }

    // MARK: - Attachment Loading

    private func loadPickedPhotos(_ items: [PhotosPickerItem], request: AttachmentRequest?) {
        guard !items.isEmpty, acceptsAttachment(request), photoImportID == nil else { return }
        guard items.count <= remainingImageAttachmentSlots else {
            scanHandoffNotice = "Choose only the remaining image slots."
            return
        }
        let importID = UUID()
        photoImportID = importID
        navigation.updateAssistantImageSlots(0)
        let threadID = currentThread?.id
        let editID = editingMessageID
        Task {
            defer {
                if photoImportID == importID {
                    photoImportID = nil
                    navigation.updateAssistantImageSlots(remainingImageAttachmentSlots)
                    acceptAssistantPhotoHandoff()
                }
            }
            var prepared: [ChatDraftAttachment] = []
            for item in items {
                guard photoImportID == importID, acceptsAttachment(request) else { return }
                guard let data = try? await item.loadTransferable(type: Data.self),
                      let jpeg = await Task.detached(priority: .userInitiated, operation: {
                          AssistantPhotoCache.jpeg(data, pixels: Int(AssistantPhotoHandoffEncoder.maxUploadDimension),
                                                   quality: Double(AssistantPhotoHandoffEncoder.uploadQuality))
                      }).value
                else {
                    if photoImportID == importID, acceptsAttachment(request) {
                        scanHandoffNotice = "Could not load every selected photo. Your existing draft is unchanged."
                    }
                    return
                }
                prepared.append(ChatDraftAttachment(data: jpeg, mimeType: "image/jpeg", filename: "photo.jpg"))
            }
            guard photoImportID == importID, acceptsAttachment(request),
                  currentThread?.id == threadID, editingMessageID == editID,
                  prepared.count <= AssistantImageLimits.remainingSlots(in: pendingAttachments)
            else { return }
            withAnimation(composerSurfaceAnimation) {
                pendingAttachments.append(contentsOf: prepared)
            }
        }
    }

    private func attachCapturedPhoto(_ image: UIImage) {
        defer { showCameraPicker = false }
        guard remainingImageAttachmentSlots > 0,
              let sourceData = image.jpegData(compressionQuality: 0.9),
              let jpeg = ChatService.downscaledJPEG(from: sourceData)
        else { return }

        withAnimation(composerSurfaceAnimation) {
            pendingAttachments.append(ChatDraftAttachment(
                data: jpeg,
                mimeType: "image/jpeg",
                filename: "camera-photo.jpg"
            ))
        }
    }

    private func importPDF(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer {
            if accessing { url.stopAccessingSecurityScopedResource() }
        }
        guard let data = try? Data(contentsOf: url) else { return }
        guard data.count <= 15 * 1024 * 1024 else { return }
        withAnimation(composerSurfaceAnimation) {
            pendingAttachments.append(ChatDraftAttachment(
                data: data,
                mimeType: "application/pdf",
                filename: url.lastPathComponent
            ))
        }
    }

    // MARK: - Actions

    /// Stages scan photos in the composer. Never submits, never cancels or
    /// replaces an active run, and never discards an unsent draft.
    private func acceptAssistantPhotoHandoff(showCapacityNotice: Bool = true) {
        guard isSelected, composerCapabilities.persistentContext, photoImportID == nil,
              let waiting = navigation.pendingAssistantPhotoHandoff else { return }
        // Recheck against the actual draft rather than a published slot count
        // that may have changed while the scan sheet was dismissing.
        guard let accepted = navigation.takeAssistantPhotoHandoff(into: pendingAttachments) else {
            navigation.attachmentTransition.cancel()
            if showCapacityNotice {
                scanHandoffNotice = "All \(waiting.attachments.count) scan photos are waiting. Free up image slots or send your current draft to add the complete scan. Nothing from the scan was added or discarded."
            }
            return
        }
        let handoff = accepted.handoff
        let merge = accepted.merge

        // An in-progress edit would turn the scan photos into a rewrite of an
        // old message. Leave edit mode without discarding the draft or photos.
        if editingMessageID != nil {
            editingMessageID = nil
        }

        let placement = AssistantComposerHandoffReducer.placement(
            isStreaming: chatService.isStreaming,
            threadHasMessages: !messages.isEmpty,
            composerHasContent: !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                || !pendingAttachments.isEmpty
        )
        if placement == .startNewThread {
            startNewThread()
        }

        // Conceal every landing tile in the same update that inserts it, so
        // no real tile flashes in before its layered photo arrives. Duplicate
        // IDs are not flown; the whole remaining batch has already been accepted.
        let transition = navigation.attachmentTransition
        transition.land(handoffID: handoff.id, attachmentIDs: merge.addedIDs)
        // With photos in flight, the flight itself is the insertion
        // animation: lay the concealed tiles out at their final positions
        // (behind the dismissing scan sheet) so the measured targets settle
        // at once instead of drifting with a separate composer spring.
        let landsWithFlight = transition.phase == .landing(handoffID: handoff.id)
        var transaction = Transaction(animation: landsWithFlight ? nil : composerSurfaceAnimation)
        transaction.disablesAnimations = landsWithFlight

        withTransaction(transaction) {
            pendingAttachments = merge.attachments
            if !merge.addedIDs.isEmpty {
                scanHandoffContext = AssistantComposerScanContext(
                    handoffID: handoff.id,
                    source: handoff.source,
                    attachmentIDs: Set(merge.addedIDs),
                    suggestions: handoff.suggestions,
                    userContext: handoff.userContext,
                    droppedCount: merge.droppedCount
                )
            }
            composerState.dismissOverlay()
            composerState.updateAttachments(
                count: pendingAttachments.count,
                hasScanSuggestions: scanHandoffContext?.isVisible(with: pendingAttachments) ?? false
            )
            draft = AssistantComposerHandoffReducer.draft(existing: draft, userContext: handoff.userContext)
            // Resolve the text-driven composer state in the same transaction
            // so `onChange(of: draft)` does not animate the layout afterward.
            composerState.updateDraftText(draft)
        }
        UIAccessibility.post(
            notification: .announcement,
            argument: AssistantComposerHandoffReducer.announcement(
                addedCount: merge.addedIDs.count,
                droppedCount: merge.droppedCount
            )
        )
    }

    /// Fills the draft only; the user still reviews and taps Send.
    private func applySuggestion(_ suggestion: AssistantComposerSuggestion) {
        draft = AssistantComposerHandoffReducer.applyingSuggestion(suggestion, to: draft, context: scanHandoffContext)
        inputFocused = true
    }

    private func acceptAssistantHandoff() {
        guard isSelected, composerCapabilities.persistentContext, let prompt = navigation.takeAssistantPrompt() else { return }
        if chatService.isStreaming {
            cancelEditing()
            draft = prompt
            return
        }

        if currentThread == nil || !messages.isEmpty {
            startNewThread()
        }
        guard let thread = currentThread else { return }
        if case .accepted = chatService.submit(prompt, in: thread) { return }
        draft = prompt
    }

    private func sendMessage(_ text: String) {
        _ = submitDraft(text)
    }

    /// Persists and starts the run through ChatService; on acceptance clears
    /// the composer and returns the new user message's ID.
    @discardableResult
    private func submitDraft(_ text: String) -> UUID? {
        guard composerCapabilities.persistentContext, photoImportID == nil else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !pendingAttachments.isEmpty, !chatService.isStreaming else { return nil }

        let thread: ChatThread
        if let current = currentThread {
            thread = current
        } else {
            thread = ChatThread()
            modelContext.insert(thread)
            activeThread = thread
        }

        let attachments = pendingAttachments
        let result: ChatSubmissionResult
        if let editingMessageID,
           let message = thread.safeMessages.first(where: { $0.id == editingMessageID }) {
            result = chatService.submitEdit(
                trimmed,
                attachments: attachments,
                replacing: message,
                in: thread
            )
        } else {
            result = chatService.submit(trimmed, attachments: attachments, in: thread)
        }

        if case .rejectedImageLimit(let maximum) = result {
            scanHandoffNotice = "Choose up to \(maximum) images per message. Your draft is unchanged."
            return nil
        }
        guard case .accepted(_, let messageID) = result else { return nil }
        pickerRequest = nil
        withAnimation(composerSurfaceAnimation) {
            pendingAttachments = []
            draft = ""
            self.editingMessageID = nil
            scanHandoffContext = nil
            composerState.handleMessageSubmitted()
        }
        return messageID
    }

    private func beginEditing(_ message: ChatMessage) {
        guard composerCapabilities.persistentContext, message.role == .user, !chatService.isStreaming else { return }
        let snapshot = draft
        let attachmentIDs = pendingAttachments.map(\.id)
        let request = UUID()
        editLoadID = request
        Task {
            do {
                var staged: [ChatDraftAttachment] = []
                for attachment in message.safeAttachments {
                    let data = try await chatService.photoBytes(attachment)
                    let item = ChatDraftAttachment(data: data, mimeType: attachment.mimeType, filename: attachment.filename)
                    sendFlight.images.alias(attachment.id, to: item.id)
                    staged.append(item)
                }
                guard composerCapabilities.persistentContext, editLoadID == request, !chatService.isStreaming, !message.isDeleted,
                      currentThread?.id == message.thread?.id, draft == snapshot,
                      pendingAttachments.map(\.id) == attachmentIDs else { return }
                stageEdit(message, attachments: staged)
            } catch {
                if request == editLoadID { scanHandoffNotice = error.localizedDescription }
            }
        }
    }

    private func stageEdit(_ message: ChatMessage, attachments staged: [ChatDraftAttachment]) {
        withAnimation(composerSurfaceAnimation) {
            editingMessageID = message.id
            draft = message.text
            pendingAttachments = staged
            composerState.beginEditing(
                hasDraftText: !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                attachmentCount: staged.count
            )
        }
        inputFocused = true
    }

    private func cancelEditing() {
        editLoadID = UUID()
        guard editingMessageID != nil else { return }
        withAnimation(composerSurfaceAnimation) {
            editingMessageID = nil
            draft = ""
            pendingAttachments = []
            composerState.cancelEditing()
        }
        inputFocused = false
    }

    // MARK: - Previous-chats sidebar (Preview/Debug)

    private var sidebarTravel: CGFloat {
        AssistantSidebarMotion.travel(forWidth: stageSize.width)
    }

    /// Memory lives with the chats. It stays out of temporary chats and waits
    /// for a running reply or Live call to finish.
    private var memoryAction: (() -> Void)? {
        #if DEBUG || PREVIEW
        guard composerCapabilities.persistentContext, chatService.memory != nil,
              !chatService.hasActiveRun, !showingLive else { return nil }
        return { showingMemory = true }
        #else
        return nil
        #endif
    }

    private var threadColumn: some View {
        AssistantThreadColumn(
            activeThread: Binding(get: { activeThread }, set: { thread in
                selectThread(thread)
                closeSidebar()
            }),
            currentThreadID: composerCapabilities.persistentContext ? currentThread?.id : nil,
            onMemory: memoryAction,
            onNewThread: {
                startNewThread()
                closeSidebar()
            }
        )
    }

    @ViewBuilder
    private var historySidebar: some View {
        if sidebarMounted && usesColumnHistory {
            ZStack(alignment: .leading) {
                Button(action: closeSidebar) {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close chat history")
                threadColumn
                    .frame(width: sidebarTravel)
                    .background(.background)
                    .offset(x: (layoutDirection == .rightToLeft ? 1 : -1) * (1 - sidebarProgress) * sidebarTravel)
                    .gesture(sidebarClosePan)
            }
            .accessibilityAction(.escape, closeSidebar)
            .allowsHitTesting(sidebarTarget == 1 || sidebarDragOrigin != nil)
            .accessibilityHidden(sidebarTarget == 0)
        } else if sidebarMounted {
            AssistantHistorySidebar(
                progress: sidebarProgress,
                currentThreadID: composerCapabilities.persistentContext ? currentThread?.id : nil,
                canStartNewChat: !chatService.isStreaming,
                onMemory: memoryAction,
                closeGesture: sidebarClosePan,
                onSelect: { thread in
                    selectThread(thread)
                    closeSidebar()
                },
                onNewChat: {
                    if temporarySessionID != nil || !messages.isEmpty { startNewThread() }
                    closeSidebar()
                },
                onClose: closeSidebar,
                onDelete: deleteThread
            )
            .allowsHitTesting(sidebarTarget == 1 || sidebarDragOrigin != nil)
            .accessibilityHidden(sidebarTarget == 0)
        }
    }

    /// Transcript pans: toward trailing opens the sidebar (from the edge or
    /// anywhere on the transcript); toward leading peeks at send times.
    private var transcriptPan: AssistantHorizontalPan {
        AssistantHorizontalPan(
            shouldBegin: { towardTrailing, inset in
                guard !(showsThreadColumn && towardTrailing),
                      isSelected, sidebarTarget == 0, sidebarDragOrigin == nil,
                      cameraRequest == nil, composerState.overlay == .none
                else { return false }
                return AssistantTranscriptGesture.resolve(
                    towardTrailing: towardTrailing,
                    leadingInset: inset,
                    timestampsAvailable: composerCapabilities.persistentContext && !messages.isEmpty
                ) != nil
            },
            onBegan: { towardTrailing, inset in
                transcriptGesture = AssistantTranscriptGesture.resolve(
                    towardTrailing: towardTrailing,
                    leadingInset: inset,
                    timestampsAvailable: composerCapabilities.persistentContext && !messages.isEmpty
                )
                if transcriptGesture == .sidebar { beginSidebarDrag() }
            },
            onChanged: { value in
                switch transcriptGesture {
                case .sidebar:
                    updateSidebarDrag(value)
                case .timestamps:
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) {
                        timestampReveal = AssistantTimestampPeek.reveal(forDrag: -value.translation)
                    }
                case nil:
                    break
                }
            },
            onEnded: { value in
                switch transcriptGesture {
                case .sidebar:
                    endSidebarDrag(value)
                case .timestamps:
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : AssistantTimestampPeek.releaseAnimation) {
                        timestampReveal = 0
                    }
                case nil:
                    break
                }
                transcriptGesture = nil
            }
        )
    }

    /// Toward leading anywhere on the open sidebar closes it.
    private var sidebarClosePan: AssistantHorizontalPan {
        AssistantHorizontalPan(
            shouldBegin: { towardTrailing, _ in
                !towardTrailing && sidebarTarget == 1 && sidebarDragOrigin == nil
            },
            onBegan: { _, _ in beginSidebarDrag() },
            onChanged: updateSidebarDrag,
            onEnded: endSidebarDrag
        )
    }

    private func prepareSidebarForOpening() {
        inputFocused = false
        dismissComposerOverlay()
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { sidebarMounted = true }
    }

    private func openSidebar() {
        guard !sidebarMounted || sidebarTarget == 0 else { return }
        if !sidebarMounted { prepareSidebarForOpening() }
        settleSidebar(open: true)
    }

    private func closeSidebar() {
        guard sidebarMounted else { return }
        settleSidebar(open: false)
    }

    private func closeSidebarInstantly() {
        guard sidebarMounted else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            sidebarProgress = 0
            sidebarTarget = 0
            sidebarDragOrigin = nil
            sidebarAnimator.stop()
            sidebarMounted = false
        }
    }

    private func beginSidebarDrag() {
        if !sidebarMounted { prepareSidebarForOpening() }
        sidebarAnimator.stop()
        sidebarDragOrigin = sidebarProgress
    }

    private func updateSidebarDrag(_ value: AssistantHorizontalPan.Value) {
        guard let origin = sidebarDragOrigin else { return }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            sidebarProgress = AssistantSidebarMotion.progress(
                from: origin,
                translation: value.translation,
                travel: sidebarTravel
            )
        }
    }

    private func endSidebarDrag(_ value: AssistantHorizontalPan.Value) {
        guard sidebarDragOrigin != nil else { return }
        sidebarDragOrigin = nil
        let open = AssistantSidebarMotion.settlesOpen(
            progress: sidebarProgress,
            velocity: value.velocity,
            travel: sidebarTravel
        )
        settleSidebar(open: open, velocity: value.velocity / max(1, sidebarTravel))
    }

    private func settleSidebar(open: Bool, velocity: CGFloat = 0) {
        let target: CGFloat = open ? 1 : 0
        sidebarTarget = target
        let origin = sidebarProgress
        let spring = Spring(duration: reduceMotion ? 0.16 : 0.32, bounce: 0)
        sidebarAnimator.animate { elapsed in
            let position = spring.value(fromValue: origin, toValue: target, initialVelocity: velocity, time: elapsed)
            let speed = spring.velocity(fromValue: origin, toValue: target, initialVelocity: velocity, time: elapsed)
            if abs(position - target) < 0.002 && abs(speed) < 0.04 {
                sidebarAnimator.stop()
                sidebarProgress = target
                if !open { sidebarMounted = false }
                UIAccessibility.post(notification: .screenChanged, argument: nil)
            } else {
                sidebarProgress = AssistantSidebarMotion.clamp(position)
            }
        }
    }

    private func selectThread(_ thread: ChatThread?) {
        setTemporaryMode(false)
        activeThread = thread
    }

    private func deleteThread(_ thread: ChatThread) {
        if activeThread == thread { selectThread(nil) }
        chatService.deleteConversation(thread)
    }

    private func startNewThread() {
        setTemporaryMode(false)
        cancelEditing()
        let thread = ChatThread()
        modelContext.insert(thread)
        activeThread = thread
    }
}

#if DEBUG
// MARK: - Composer motion demo (Debug only)

/// Drives the production composer for screen recordings. See
/// `AssistantComposerDemo` for launch requirements; every step below calls
/// the same handlers the on-screen controls call.
extension ChatView {
    fileprivate func startComposerDemoIfNeeded() async {
        guard AssistantComposerDemo.isActive, isSelected, !hasStartedComposerDemo else { return }
        hasStartedComposerDemo = true
        if AssistantComposerDemo.mode == .menuReview {
            activeThread = AssistantComposerDemo.menuReviewThread(in: modelContext)
            return
        }
        if AssistantComposerDemo.mode == .history {
            activeThread = AssistantComposerDemo.historyThreads(in: modelContext)
            return
        }
        if AssistantComposerDemo.mode == .activity {
            dismissedKeyProvider = chatService.providerDisplayName
            activeThread = AssistantComposerDemo.activityThread(in: modelContext)
            return
        }
        // A fresh conversation in the UI-test in-memory store.
        if !messages.isEmpty || currentThread == nil {
            startNewThread()
        }
        if AssistantComposerDemo.mode == .autoplay {
            await runComposerDemoAutoplay()
        }
    }

    private func attachDemoSamplePhoto(request: AttachmentRequest) {
        guard remainingImageAttachmentSlots > 0 else { return }
        let index = pendingAttachments.count + 1
        let image = AssistantComposerDemo.sampleImage(index: index)
        Task { @MainActor in
            guard let capture = await AssistantComposerCaptureEncoder.prepare(image),
                  acceptsAttachment(request), remainingImageAttachmentSlots > 0 else { return }
            let attachment = ChatDraftAttachment(data: capture.jpeg, mimeType: "image/jpeg", filename: "sample-photo-\(index).jpg")
            sendFlight.images.store(
                AssistantComposerImageCache.Entry(thumbnail: capture.snapshot, pixelSize: capture.snapshot.size),
                for: attachment.id
            )
            withAnimation(composerSurfaceAnimation) {
                pendingAttachments.append(attachment)
                syncComposerAttachmentsState()
            }
        }
    }

    private func runComposerDemoAutoplay() async {
        func pause(_ milliseconds: Int) async -> Bool {
            try? await Task.sleep(for: .milliseconds(milliseconds))
            return !Task.isCancelled && isSelected
        }
        func type(_ text: String) async -> Bool {
            for character in text {
                draft.append(character)
                guard await pause(45) else { return false }
            }
            return true
        }
        func waitUntilIdle() async -> Bool {
            for _ in 0..<80 where chatService.isStreaming {
                guard await pause(100) else { return false }
            }
            return await pause(1_200)
        }

        // 1. `+` grows into the panel → Take Photo → capture contracts into a tile.
        guard await pause(1_400) else { return }
        toggleComposerOverlay(.attachments)
        guard await pause(1_000) else { return }
        handleAttachmentMenuAction(.camera)
        guard await pause(1_400) else { return }
        cameraShutterSignal += 1
        guard await pause(1_400) else { return }

        // 2. Focus persists while the panel adds a second photo.
        inputFocused = true
        guard await pause(800) else { return }
        toggleComposerOverlay(.attachments)
        guard await pause(900) else { return }
        handleAttachmentMenuAction(.library)
        guard await pause(1_000) else { return }

        // 3. Photos + text send; Stop is visible while the scripted reply runs.
        guard await type("What's in this meal?") else { return }
        guard await pause(700) else { return }
        sendMotionDraft()
        guard await waitUntilIdle() else { return }

        // 4. Text-only send.
        inputFocused = true
        guard await pause(700) else { return }
        guard await type("How am I doing today?") else { return }
        guard await pause(600) else { return }
        sendMotionDraft()
        guard await waitUntilIdle() else { return }

        // 5. Image-only send.
        toggleComposerOverlay(.attachments)
        guard await pause(900) else { return }
        handleAttachmentMenuAction(.library)
        guard await pause(1_100) else { return }
        sendMotionDraft()
        _ = await waitUntilIdle()
    }
}
#endif

// MARK: - Direct transcript observation

/// SwiftData observes the active thread at the message-model level. This is
/// intentionally not derived from `ChatThread.messages`: CloudKit relationship
/// merges may arrive after the inserted message itself, which previously made
/// a sent bubble appear only after navigating away and back.
private struct ScopedChatTranscript: View {
    @Environment(ChatService.self) private var chatService
    let thread: ChatThread
    let onEdit: (ChatMessage) -> Void

    @Query private var messages: [ChatMessage]
    @Query private var runs: [ChatAgentRun]
    @State private var infoMessage: ChatMessage?
    // Day headers and send-time peek (Preview/Debug).
    private let showsHistoryChrome = AssistantHistoryFeature.isEnabled()
    let now: Date
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    init(thread: ChatThread, now: Date = Date(), onEdit: @escaping (ChatMessage) -> Void) {
        self.thread = thread
        self.now = now
        self.onEdit = onEdit
        let threadID = thread.id
        _messages = Query(
            filter: #Predicate<ChatMessage> { message in
                message.thread?.id == threadID
            },
            sort: [
                SortDescriptor(\ChatMessage.transcriptOrdinal),
                SortDescriptor(\ChatMessage.timestamp),
                SortDescriptor(\ChatMessage.id)
            ]
        )
        _runs = Query(
            filter: #Predicate<ChatAgentRun> { run in
                run.thread?.id == threadID
            },
            sort: [SortDescriptor(\ChatAgentRun.createdAt, order: .reverse)]
        )
    }

    /// Rows that render (tool calls collapse into their group's first row),
    /// with the day header each one starts, if any.
    var body: some View {
        let rows = AssistantActivityRow.project(messages)
        let headers = showsHistoryChrome ? AssistantTranscriptDates.headers(
            for: rows.map { (id: $0.id, date: $0.message.timestamp) },
            now: now,
            calendar: AssistantTranscriptDates.calendar(calendar, timeZone: timeZone)
        ) : [:]
        ForEach(rows) { row in
            if let day = headers[row.id] {
                AssistantDayHeader(day: day, now: now)
            }
            if row.calls.isEmpty {
                if showsHistoryChrome {
                    chatMessageRow(row.message)
                        .modifier(AssistantTimestampPeekRow(date: row.message.timestamp, isUser: row.message.role == .user))
                } else {
                    chatMessageRow(row.message)
                }
            } else {
                let runID = row.calls.first?.record.runID ?? row.message.runID
                AssistantToolActivity(calls: row.calls, run: runs.first { $0.id == runID })
            }
        }
        .onAppear { chatService.repairTranscriptOrdering(in: thread) }
        .onChange(of: messages.map(\.transcriptOrdinal)) {
            chatService.repairTranscriptOrdering(in: thread)
        }
        .sheet(item: $infoMessage) { message in
            NavigationStack {
                ChatResponseInfoView(
                    message: message,
                    run: message.runID.flatMap { runID in
                        runs.first { $0.id == runID }
                    },
                    contextUsage: chatService.contextUsage,
                    contextWarning: chatService.contextWarning
                )
            }
        }
    }

    private func chatMessageRow(_ message: ChatMessage) -> some View {
        HStack {
            if message.role == .user { Spacer(minLength: 40) }

            ChatBubble(message: message) {
                AnyView(bubbleMenu(for: message))
            }
            .modifier(AssistantTimestampAccessibility(date: message.timestamp))

            if message.role == .model { Spacer(minLength: 40) }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func bubbleMenu(for message: ChatMessage) -> some View {
        Button {
            UIPasteboard.general.string = message.text
        } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }

        if message.role == .user, !chatService.isStreaming {
            Button {
                onEdit(message)
            } label: {
                Label("Edit Message", systemImage: "pencil")
            }
        }

        if message.role == .model {
            Button {
                infoMessage = message
            } label: {
                Label("Info", systemImage: "info.circle")
            }
        }

        if message.role == .model,
           message.id == messages.last?.id,
           !chatService.isStreaming {
            Divider()
            Button {
                Task { await chatService.regenerate(in: thread) }
            } label: {
                Label("Regenerate", systemImage: "arrow.clockwise")
            }
            Button {
                Task { await chatService.regenerate(in: thread, using: .fast) }
            } label: {
                Label("Regenerate with Fast", systemImage: "hare")
            }
            Button {
                Task { await chatService.regenerate(in: thread, using: .smart) }
            } label: {
                Label("Regenerate with Smart", systemImage: "brain")
            }
        }
    }
}

private struct ChatResponseInfoView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ChatService.self) private var chatService
    let message: ChatMessage
    let run: ChatAgentRun?
    let contextUsage: ChatContextUsage?
    let contextWarning: String?

    var body: some View {
        Form {
            Section("Generation") {
                infoRow("Status", run?.phase.rawValue.capitalized ?? "Completed")
                infoRow("Provider", message.providerID ?? run?.providerID ?? "Unknown")
                infoRow("Model", message.modelID ?? run?.modelID ?? "Unknown")
                if let baseModel = run?.baseModelID, baseModel != run?.modelID {
                    infoRow("Configured model", baseModel)
                }
                if let reported = run?.roundRecords.last?.baseModelID {
                    infoRow("Reported model", reported)
                    if run?.providerID == AssistantProvider.azureOpenAI.rawValue,
                       let configured = run?.baseModelID,
                       configured.lowercased() != reported.lowercased() {
                        Text("Azure reported a different model from the configured slug. Limits and pricing use the reported model when known; otherwise the app uses a conservative limit and shows usage only.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                if let requestID = message.providerRequestID ?? run?.providerRequestID {
                    infoRow("Request ID", requestID)
                }
            }

            if let run {
                Section("Performance") {
                    infoRow("Rounds", run.roundRecords.count.formatted())
                    if let firstEvent = run.roundRecords.compactMap(\.firstProviderEventMs).first {
                        infoRow("First provider event", duration(firstEvent))
                    }
                    if let ttft = run.roundRecords.compactMap(\.firstVisibleTextMs).first {
                        infoRow("First visible text", duration(ttft))
                    }
                    let roundDuration = run.roundRecords.reduce(0) { $0 + $1.durationMs }
                    infoRow("Model time", duration(roundDuration))
                    infoRow("Tool time", duration(run.cumulativeToolLatencyMs))
                    if let started = run.requestStartedAt, let completed = run.requestCompletedAt {
                        infoRow("Total", elapsed(started, completed))
                    }
                    infoRow("Retries", run.roundRecords.reduce(0) { $0 + $1.retryCount }.formatted())
                }

                Section("Usage") {
                    infoRow("Input", run.reportedInputTokens.formatted())
                    infoRow("Cached input", run.reportedCachedInputTokens.formatted())
                    infoRow("Output", run.reportedOutputTokens.formatted())
                    infoRow("Reasoning", run.reportedThinkingTokens.formatted())
                    if let cost = knownCost(run) {
                        infoRow("Estimated cost", cost.formatted(.currency(code: "USD")))
                    } else {
                        infoRow("Cost", "Usage only")
                    }
                }
            }

            Section("Context Window") {
                if let thread = message.thread {
                    Button(chatService.queuedCompactionThreadIDs.contains(thread.id)
                           ? "Compaction queued for next message" : "Compact on next message") {
                        chatService.requestCompaction(in: thread)
                    }
                    .disabled(chatService.hasActiveRun || chatService.queuedCompactionThreadIDs.contains(thread.id))
                }
                if let usage = contextUsage {
                    infoRow("Next request estimate", "~\(compactTokens(usage.displayedTokens))")
                    infoRow("Selected limit", compactTokens(usage.selectedLimit))
                    infoRow("Reserved output", compactTokens(usage.reservedOutputTokens))
                    infoRow("Reserved tools", compactTokens(usage.reservedToolTokens))
                    if let reported = usage.reportedInputTokens {
                        infoRow("Last reported input", compactTokens(reported))
                    }
                    if let cached = usage.reportedCachedInputTokens {
                        infoRow("Last reported cached", compactTokens(cached))
                    }
                    if usage.isCompacted { infoRow("Compacted", "Yes") }
                    if usage.isEstimateFrozen { infoRow("Estimate", "Frozen during generation") }
                    if let explanation = usage.explanation ?? contextWarning {
                        Text(explanation)
                            .font(.caption)
                            .foregroundStyle(usage.isContextLimited ? .orange : .secondary)
                    }
                } else if let run {
                    infoRow("Selected limit", compactTokens(run.selectedContextLimit))
                    infoRow("Input used", compactTokens(run.reportedInputTokens))
                    infoRow("Compactions", run.compactionCount.formatted())
                } else {
                    Text("Context details are unavailable for this older response.")
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Response Info")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done") { dismiss() }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func knownCost(_ run: ChatAgentRun) -> Double? {
        let costs = run.roundRecords.compactMap(\.estimatedCostUSD)
        guard !costs.isEmpty, costs.count == run.roundRecords.count else { return nil }
        return costs.reduce(0, +)
    }

    private func duration(_ milliseconds: Int) -> String {
        milliseconds >= 1_000
            ? (Double(milliseconds) / 1_000).formatted(.number.precision(.fractionLength(1))) + " s"
            : "\(milliseconds) ms"
    }

    private func elapsed(_ start: Date, _ end: Date) -> String {
        duration(Int(max(0, end.timeIntervalSince(start)) * 1_000))
    }

    private func compactTokens(_ count: Int) -> String {
        if count >= 1_000_000 { return String(format: "%.1fM", Double(count) / 1_000_000) }
        if count >= 1_000 { return String(format: "%.1fk", Double(count) / 1_000) }
        return count.formatted()
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        LabeledContent(label, value: value)
            .textSelection(.enabled)
    }
}

// MARK: - ChatBubble

struct ChatBubble: View {
    let message: ChatMessage
    var menu: (() -> AnyView)? = nil

    /// Present while the motion composer is active; destinations report
    /// their frames to it and stay hidden until their copy lands.
    @Environment(AssistantSendFlightCoordinator.self) private var sendFlight: AssistantSendFlightCoordinator?

    var body: some View {
        if message.role == .user, AssistantComposerMotionFeature.isEnabled() {
            motionUserBody
        } else {
            bubbleContent
                .assistantGlassBubble(isUser: message.role == .user)
                .modifier(ChatBubbleMenu(cornerRadius: AssistantBubbleStyle.radius, menu: menu))
        }
    }

    // MARK: Motion composer destinations (Preview/Debug)

    /// Photos sit outside the text bubble, right-aligned, at their own
    /// aspect; the text bubble follows. Each is the landing target of the
    /// matching draft element.
    private var motionUserBody: some View {
        let attachments = message.safeAttachments
        let photos = attachments.filter(\.isImage)
        let documents = attachments.filter { !$0.isImage }
        let showsFill = sendFlight?.showsBubbleFill(messageID: message.id) ?? true
        return VStack(alignment: .trailing, spacing: 7) {
            if !photos.isEmpty {
                AssistantTrailingFlowLayout(spacing: 8) {
                    ForEach(photos, id: \.id) { photo in
                        AssistantSentPhoto(source: .stored(photo), images: sendFlight?.images)
                            .assistantSendDestination(.attachment(photo.id), coordinator: sendFlight)
                            .modifier(ChatBubbleMenu(cornerRadius: AssistantMotionComposerMetrics.sentPhotoRadius,
                                                     style: .continuous, menu: menu))
                    }
                }
            }
            if !message.text.isEmpty || !documents.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(documents, id: \.id) { attachment in
                        attachmentView(attachment)
                    }
                    if !message.text.isEmpty {
                        AssistantBubbleText(text: message.text, isUser: true)
                            .assistantSendDestination(.text(messageID: message.id), coordinator: sendFlight)
                    }
                }
                .assistantBubbleInsets()
                .background {
                    if showsFill {
                        Color.clear
                            .glassEffect(.regular.tint(.blue.opacity(0.35)), in: .rect(cornerRadius: AssistantBubbleStyle.radius))
                            .transition(.opacity)
                    }
                }
                .modifier(ChatBubbleMenu(cornerRadius: AssistantBubbleStyle.radius, menu: menu))
                .animation(.easeOut(duration: AssistantSendPath.duration * 0.3), value: showsFill)
            }
        }
    }

    private var bubbleContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(message.safeAttachments, id: \.id) { attachment in
                attachmentView(attachment)
            }
            if !message.text.isEmpty {
                AssistantBubbleText(text: message.text, isUser: message.role == .user)
            }
            if message.role == .model, !message.sourceCitations.isEmpty {
                citationLinks
            }
        }
    }

    private var citationLinks: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(message.sourceCitations.enumerated()), id: \.offset) { index, citation in
                    if let url = URL(string: citation.url) {
                        Link(destination: url) {
                            Label(citationLabel(citation, index: index), systemImage: "link")
                                .font(.caption2)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .glassEffect(in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("assistant.source.\(index)")
                    }
                }
            }
        }
    }

    private func citationLabel(_ citation: ChatSourceCitation, index: Int) -> String {
        if let title = citation.title, !title.isEmpty { return title }
        if let host = URL(string: citation.url)?.host, !host.isEmpty { return host }
        return "Source \(index + 1)"
    }

    @ViewBuilder
    private func attachmentView(_ attachment: ChatAttachment) -> some View {
        if attachment.isImage {
            AssistantStoredPhoto(attachment: attachment)
                .frame(maxHeight: 160)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        } else {
            Label(attachment.filename.isEmpty ? "Document" : attachment.filename, systemImage: "doc.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Renders the model's Markdown (bold, lists, links). Falls back to the
    /// raw string if parsing fails so text is never silently dropped.
    static func markdown(_ text: String) -> AttributedString {
        (try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(text)
    }
}

// MARK: - Tool Activity Chip

// MARK: - Thread List

struct ChatThreadListView: View {
    @Binding var activeThread: ChatThread?
    @Environment(ChatService.self) private var chatService
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss

    @Query(sort: \ChatThread.updatedAt, order: .reverse)
    private var threads: [ChatThread]
    @Query(sort: \ChatAttachment.createdAt, order: .reverse)
    private var attachments: [ChatAttachment]

    /// Threads that have at least one message — lazily created empties from
    /// "New Conversation" taps are hidden until used.
    private var visibleThreads: [ChatThread] {
        threads.filter { !($0.messages ?? []).isEmpty }
    }

    private var libraryAttachments: [ChatAttachment] {
        attachments.filter { $0.message?.thread != nil }
    }

    var body: some View {
        NavigationStack {
            Group {
                if visibleThreads.isEmpty {
                    ContentUnavailableView {
                        Label("No Conversations", systemImage: "bubble.left.and.bubble.right")
                    } description: {
                        Text("Past conversations with the Assistant appear here.")
                    }
                } else {
                    List {
                        if !libraryAttachments.isEmpty {
                            Section("Images & Files") {
                                attachmentLibrary
                                    .listRowInsets(EdgeInsets(
                                        top: OFJSpace.s6,
                                        leading: OFJSpace.s16,
                                        bottom: OFJSpace.s8,
                                        trailing: OFJSpace.s16
                                    ))
                            }
                        }

                        ForEach(visibleThreads) { thread in
                            HStack(spacing: OFJSpace.s8) {
                                Button {
                                    open(thread)
                                } label: {
                                    threadRow(thread)
                                }
                                .buttonStyle(.plain)

                                Menu {
                                    Button {
                                        Task { await chatService.regenerateTitle(in: thread) }
                                    } label: {
                                        Label("Regenerate Title", systemImage: "sparkles")
                                    }
                                    .disabled(chatService.titleGenerationThreadIDs.contains(thread.id))

                                    Divider()

                                    Button(role: .destructive) {
                                        delete(thread)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                } label: {
                                    Group {
                                        if chatService.titleGenerationThreadIDs.contains(thread.id) {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            Image(systemName: "ellipsis")
                                        }
                                    }
                                    .frame(
                                        minWidth: OFJLayout.minimumHitTarget,
                                        minHeight: OFJLayout.minimumHitTarget
                                    )
                                }
                                .accessibilityLabel("Conversation actions")
                            }
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                            .swipeActions(edge: .trailing) {
                                Button(role: .destructive) {
                                    delete(thread)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Conversations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var attachmentLibrary: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: OFJSpace.s8) {
                ForEach(libraryAttachments) { attachment in
                    Button {
                        if let thread = attachment.message?.thread {
                            open(thread)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: OFJSpace.s4) {
                            if attachment.isImage {
                                AssistantStoredPhoto(attachment: attachment, fill: true, opensOriginal: false)
                                    .frame(width: 76, height: 64)
                                    .clipped()
                            } else {
                                Image(systemName: attachment.isPDF ? "doc.richtext.fill" : "doc.fill")
                                    .font(.title2)
                                    .frame(width: 76, height: 64)
                                    .background(Color.secondary.opacity(0.10))
                            }

                            Text(attachment.isImage ? "Photo" : attachment.filename)
                                .font(.caption2)
                                .lineLimit(1)
                                .frame(width: 76, alignment: .leading)
                        }
                        .compositingGroup()
                        .clipShape(.rect(cornerRadius: OFJRadius.badge))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        attachment.isImage
                            ? "Open conversation containing photo"
                            : "Open conversation containing \(attachment.filename)"
                    )
                }
            }
        }
    }

    private func threadRow(_ thread: ChatThread) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(thread.displayTitle)
                    .font(.body)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Text(thread.updatedAt.formatted(.relative(presentation: .named)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if chatService.activeThreadID == thread.id {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Assistant active")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func delete(_ thread: ChatThread) {
        if activeThread == thread {
            activeThread = nil
        }
        chatService.deleteConversation(thread)
    }

    private func open(_ thread: ChatThread) {
        activeThread = thread
        dismiss()
    }
}
