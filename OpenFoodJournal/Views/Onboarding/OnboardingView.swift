// OpenFoodJournal — Onboarding Flow
// Shown once on first launch to introduce the app, set macro goals,
// and request permissions (camera, HealthKit).
// AGPL-3.0 License

import SwiftUI
import AVFoundation

// MARK: - Onboarding Container

/// The root onboarding view that manages a multi-page TabView.
/// Uses @AppStorage("hasCompletedOnboarding") to track whether the user
/// has finished onboarding — once true, this view is never shown again.
struct OnboardingView: View {
    @Environment(UserGoals.self) private var userGoals
    @Environment(HealthKitService.self) private var healthKit
    @Environment(\.dismiss) private var dismiss

    // Persists across launches — once set to true, onboarding is skipped
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @AppStorage(AIProviderSettings.providerKey) private var aiProviderRawValue: String = AIProviderSettings.defaultProvider.rawValue

    // Tracks which page the user is on (0-indexed)
    @State private var currentPage = 0

    // Temporary goal values — written to UserGoals on completion
    // Initialized from current UserGoals via .onAppear so re-launching
    // onboarding from Settings pre-fills the user's existing goals.
    @State private var calorieGoal: Double = 2000
    @State private var proteinGoal: Double = 150
    @State private var carbsGoal: Double = 250
    @State private var fatGoal: Double = 65
    @State private var goalsLoaded = false

    // Permission states
    @State private var cameraGranted = false
    @State private var healthKitEnabled = false

    // API key input during onboarding
    @State private var onboardingAPIKey: String = ""
    @State private var onboardingOpenRouterAPIKey: String = ""
    @State private var apiKeySaved = false
    @State private var openRouterAPIKeySaved = false

    private var showsHealthKitPage: Bool {
        OFJBuildEnvironment.current.showsHealthKitInOnboarding
    }

    private var welcomeDisplayName: String {
        if OFJBuildEnvironment.current == .release {
            return "OpenFoodJournal"
        }
        return Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String
            ?? OFJBuildEnvironment.current.displayName
    }

    var body: some View {
        OFJTabletLayoutReader { layout, _ in
            if layout.isTablet {
                // iPad: a short progress rail beside one readable step.
                HStack(spacing: 0) {
                    onboardingRail
                        .frame(width: OFJTabletMetrics.onboardingRailWidth)
                    Divider().ignoresSafeArea()
                    pages
                        .frame(maxWidth: 600)
                        .frame(maxWidth: .infinity)
                }
            } else {
                pages
            }
        }
        .interactiveDismissDisabled()
        .onAppear {
            // Pre-fill sliders with the user's current goals when re-opening
            // from Settings, so they don't have to re-adjust everything.
            if !goalsLoaded {
                calorieGoal = userGoals.dailyCalories
                proteinGoal = userGoals.dailyProtein
                carbsGoal = userGoals.dailyCarbs
                fatGoal = userGoals.dailyFat
                goalsLoaded = true
            }
        }
    }

    private var pages: some View {
        TabView(selection: $currentPage) {
            // Page 0: Welcome
            welcomePage
                .tag(0)

            // Page 1: AI Provider API Key
            apiKeyPage
                .tag(1)

            // Page 2: Set macro goals
            goalsPage
                .tag(2)

            // Page 3: Camera permission
            cameraPage
                .tag(3)

            // Page 4: How to use the radial menu
            radialMenuTutorialPage
                .tag(4)

            if showsHealthKitPage {
                // Page 5: HealthKit + finish
                healthKitPage
                    .tag(5)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .always))
        .indexViewStyle(.page(backgroundDisplayMode: .always))
        .animation(.easeInOut(duration: 0.3), value: currentPage)
    }

    // MARK: - iPad progress rail

    private var stepTitles: [String] {
        let base = ["Welcome", "AI provider", "Daily goals", "Camera", "Add menu"]
        return showsHealthKitPage ? base + ["Apple Health"] : base
    }

    private var onboardingRail: some View {
        VStack(alignment: .leading, spacing: OFJSpace.s16) {
            HStack(spacing: OFJSpace.s12) {
                Image("AppIconImage")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: OFJSpace.s2) {
                    Text("Set up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(welcomeDisplayName)
                        .font(.headline)
                        .lineLimit(1)
                }
            }
            .padding(.bottom, OFJSpace.s8)

            VStack(alignment: .leading, spacing: OFJSpace.s4) {
                ForEach(Array(stepTitles.enumerated()), id: \.offset) { index, title in
                    Button {
                        withAnimation(.easeInOut(duration: 0.3)) { currentPage = index }
                    } label: {
                        HStack(spacing: OFJSpace.s12) {
                            ZStack {
                                Circle()
                                    .fill(index == currentPage ? Color.accentColor : Color.primary.opacity(0.08))
                                if index < currentPage {
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(Color.accentColor)
                                } else {
                                    Text("\(index + 1)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(index == currentPage ? Color.white : Color.secondary)
                                }
                            }
                            .frame(width: 28, height: 28)
                            Text(title)
                                .font(.body.weight(index == currentPage ? .semibold : .regular))
                                .foregroundStyle(index <= currentPage ? .primary : .secondary)
                            Spacer()
                        }
                        .padding(.horizontal, OFJSpace.s8)
                        .frame(minHeight: OFJLayout.minimumHitTarget)
                        .background {
                            RoundedRectangle(cornerRadius: OFJRadius.control, style: .continuous)
                                .fill(index == currentPage ? Color.accentColor.opacity(0.10) : Color.clear)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .hoverEffect(.highlight)
                    .accessibilityLabel("Step \(index + 1) of \(stepTitles.count), \(title)")
                    .accessibilityValue(index < currentPage ? "Completed" : (index == currentPage ? "Current" : ""))
                    .accessibilityAddTraits(index == currentPage ? .isSelected : [])
                    .accessibilityIdentifier("onboarding.step.\(index)")
                }
            }

            if currentPage == 2 {
                goalPreviewCard
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            Spacer()
        }
        .padding(OFJSpace.s20)
        .background(Color(.secondarySystemBackground).opacity(0.6).ignoresSafeArea())
        .animation(OFJMotion.standardSpring, value: currentPage)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("onboarding.rail")
    }

    /// An illustrative (not logged) day so a goal change is visible as the
    /// amount left, before any real food exists.
    private var goalPreviewCard: some View {
        let sample: [(String, Double, Double, String, Color)] = [
            ("Calories", 1_470, calorieGoal, "kcal", OFJColor.calories),
            ("Protein", 103, proteinGoal, "g", OFJColor.journalProtein),
            ("Carbs", 160, carbsGoal, "g", OFJColor.journalCarbohydrates),
            ("Fat", 48, fatGoal, "g", OFJColor.journalFat),
        ]
        return VStack(alignment: .leading, spacing: OFJSpace.s12) {
            Text("Example day")
                .font(.subheadline.weight(.semibold))
            Text("Three logged meals, measured against the goals you are setting.")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(sample, id: \.0) { label, eaten, goal, unit, color in
                let nutrient = JournalNutrientGoal(id: label, label: label, unit: unit, value: eaten, goal: goal, color: color)
                VStack(alignment: .leading, spacing: OFJSpace.s4) {
                    HStack {
                        Text(label).font(.caption.weight(.semibold))
                        Spacer()
                        Text(nutrient.remainingText)
                            .font(.caption.monospacedDigit())
                            .contentTransition(.numericText(value: nutrient.remaining))
                    }
                    JournalGoalBar(progress: nutrient.progress, color: color, height: 5)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Example, \(nutrient.accessibilitySummary)")
            }
        }
        .padding(OFJSpace.s16)
        .modifier(JournalOverviewSurface())
        .accessibilityIdentifier("onboarding.goal-preview")
    }

    // MARK: - Page 0: Welcome

    private var welcomePage: some View {
        VStack(spacing: 32) {
            Spacer()

            Image("AppIconImage")
                .resizable()
                .scaledToFit()
                .frame(width: 120, height: 120)
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                .shadow(radius: 8, y: 4)

            VStack(spacing: 8) {
                Text(welcomeDisplayName)
                    .font(.largeTitle.bold())

                if let badge = OFJBuildEnvironment.current.shortBadge {
                    Text(badge)
                        .font(.caption.bold())
                        .tracking(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.18), in: Capsule())
                        .foregroundStyle(.orange)
                }
            }

            Text("Track your nutrition with AI-powered label scanning, a personal food bank, and smart macro tracking.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            // Feature highlights
            VStack(alignment: .leading, spacing: 16) {
                featureRow(icon: "camera.viewfinder", title: "Scan Labels & Food", subtitle: "AI reads nutrition labels or estimates from food photos")
                featureRow(icon: "chart.bar.fill", title: "Track Macros", subtitle: "Daily calories, protein, carbs, and fat at a glance")
                featureRow(icon: "icloud.fill", title: "Sync Across Devices", subtitle: "Your data syncs via iCloud automatically")
            }
            .padding(.horizontal, 24)

            Spacer()

            nextButton
        }
        .padding()
    }

    // MARK: - Page 1: AI Provider API Key

    private var selectedAIProvider: AIProvider {
        AIProvider(rawValue: aiProviderRawValue) ?? .gemini
    }

    private var selectedAPIKeyBinding: Binding<String> {
        switch selectedAIProvider {
        // The OpenAI-compatible provider is configured in Settings (it also
        // needs a base URL); onboarding only offers Gemini and OpenRouter.
        case .gemini, .openAICompatible:
            return $onboardingAPIKey
        case .openRouter:
            return $onboardingOpenRouterAPIKey
        }
    }

    /// Prompts the user to enter an AI provider key.
    /// This is required for food scanning — without it, the app can't analyze images.
    private var apiKeyPage: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "key.fill")
                .font(.system(size: 60))
                .foregroundStyle(Color.accentColor)

            Text("AI Provider Key")
                .font(.largeTitle.bold())

            Text("OpenFoodJournal can use Gemini directly or OpenRouter for model routing, including Google Vertex routes configured in OpenRouter.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Picker("AI Provider", selection: $aiProviderRawValue) {
                ForEach(AIProvider.onboardingChoices) { provider in
                    Text(provider.displayName).tag(provider.rawValue)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 32)

            // App Store 5.1.2(i) disclosure: clearly state what data goes to Google
            // Using footnote + primary color so it's prominent enough for App Store review
            HStack(spacing: 6) {
                Image(systemName: "info.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("When you scan food, your photo is sent directly to the selected AI provider for analysis. No other personal data is shared.")
                    .font(.footnote)
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 32)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10))

            if selectedAIProvider == .gemini, apiKeySaved {
                Label("Gemini API key saved", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)
            } else if selectedAIProvider == .openRouter, openRouterAPIKeySaved {
                Label("OpenRouter API key saved", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)
            } else {
                VStack(spacing: 12) {
                    Link(destination: URL(string: selectedAIProvider == .gemini ? "https://aistudio.google.com/apikey" : "https://openrouter.ai/keys")!) {
                        Label(selectedAIProvider == .gemini ? "Get Gemini API Key" : "Manage OpenRouter Keys", systemImage: "safari")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.accentColor.opacity(0.15))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    .padding(.horizontal, 32)

                    // API key text field
                    HStack {
                        SecureField("Paste your API key here", text: selectedAPIKeyBinding)
                            .textContentType(.password)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .padding()
                            .background(Color(.systemGray6))
                            .clipShape(RoundedRectangle(cornerRadius: 10))

                        if !selectedAPIKeyBinding.wrappedValue.isEmpty {
                            Button("Save") {
                                let trimmed = selectedAPIKeyBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !trimmed.isEmpty else { return }
                                KeychainService.save(trimmed, for: selectedAIProvider.keychainAccount)
                                switch selectedAIProvider {
                                case .gemini, .openAICompatible:
                                    apiKeySaved = true
                                    onboardingAPIKey = ""
                                case .openRouter:
                                    openRouterAPIKeySaved = true
                                    onboardingOpenRouterAPIKey = ""
                                }
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                    .padding(.horizontal, 32)
                }
            }

            Spacer()

            nextButton
        }
        .padding()
        .onAppear {
            // Check if key was already saved (e.g. from a previous partial onboarding)
            apiKeySaved = KeychainService.hasGeminiAPIKey
            openRouterAPIKeySaved = KeychainService.hasOpenRouterAPIKey
        }
    }

    // MARK: - Page 2: Goals

    private var goalsPage: some View {
        VStack(spacing: 24) {
            Spacer()

            Image(systemName: "target")
                .font(.system(size: 60))
                .foregroundStyle(Color.accentColor)

            Text("Set Your Goals")
                .font(.largeTitle.bold())

            Text("You can always change these later in Settings.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            // Goal sliders
            VStack(spacing: 20) {
                goalSlider(label: "Calories", value: $calorieGoal, range: 1000...5000, step: 50, unit: "kcal")
                goalSlider(label: "Protein", value: $proteinGoal, range: 30...400, step: 5, unit: "g")
                goalSlider(label: "Carbs", value: $carbsGoal, range: 30...600, step: 5, unit: "g")
                goalSlider(label: "Fat", value: $fatGoal, range: 20...250, step: 5, unit: "g")
            }
            .padding(.horizontal, 24)

            Spacer()

            nextButton
        }
        .padding()
    }

    // MARK: - Page 3: Camera

    private var cameraPage: some View {
        VStack(spacing: 32) {
            Spacer()

            Image(systemName: "camera.fill")
                .font(.system(size: 60))
                .foregroundStyle(Color.accentColor)

            Text("Camera Access")
                .font(.largeTitle.bold())

            Text("OpenFoodJournal uses your camera to scan nutrition labels and photograph food for AI analysis.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            if cameraGranted {
                Label("Camera access granted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.headline)
            }

            Spacer()

            // Apple 5.1.1(iv): Button must say "Continue" or "Next", not "Allow".
            // Tapping triggers the system permission dialog, then auto-advances.
            // No separate "Next/Skip" button — user must go through the dialog.
            Button {
                if cameraGranted {
                    withAnimation { currentPage += 1 }
                } else {
                    requestCameraAccess()
                }
            } label: {
                Text(cameraGranted ? "Next" : "Continue")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        .padding()
        .onAppear {
            // Check if already granted (e.g. user granted from Settings)
            cameraGranted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        }
    }

    // MARK: - Page 4: Radial Menu Tutorial

    /// Teaches the press-and-drag gesture for the floating "+" button.
    /// Shows a looping animation of a finger pressing and dragging to the Scan option.
    private var radialMenuTutorialPage: some View {
        VStack(spacing: 24) {
            Spacer()

            Text("Quick Actions")
                .font(.largeTitle.bold())

            Text("Press and drag the + button to quickly select an action. Or just tap it to see your options.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            // The animated demo of the radial menu gesture
            RadialMenuDemo()
                .frame(height: 260)

            Spacer()

            if showsHealthKitPage {
                nextButton
            } else {
                getStartedButton
            }
        }
        .padding()
    }

    private var getStartedButton: some View {
        Button {
            completeOnboarding()
        } label: {
            Text("Get Started")
                .font(.headline.bold())
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.accentColor)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 32)
    }

    // MARK: - Page 5: HealthKit + Finish

    private var healthKitPage: some View {
        VStack(spacing: 32) {
            Spacer()

            Image(systemName: "heart.fill")
                .font(.system(size: 60))
                .foregroundStyle(.red)

            Text("Apple Health")
                .font(.largeTitle.bold())

            Text("Optionally sync your nutrition data with Apple Health for a complete picture of your wellness.")
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Toggle(isOn: $healthKitEnabled) {
                Label("Sync with Apple Health", systemImage: "heart.circle")
                    .font(.headline)
            }
            .padding(.horizontal, 32)

            Spacer()

            // Apple 5.1.1(iv): Use "Get Started" to proceed.
            // HealthKit authorization is triggered during completeOnboarding()
            // only when the user has opted in via the toggle.
            Button {
                completeOnboarding()
            } label: {
                Text("Get Started")
                    .font(.headline.bold())
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.accentColor)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .padding(.horizontal, 32)
            .padding(.bottom, 32)
        }
        .padding()
    }

    // MARK: - Shared Components

    /// A "Next" button that advances to the next page
    private var nextButton: some View {
        Button {
            withAnimation {
                currentPage += 1
            }
        } label: {
            Text("Next")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding()
                .background(Color.accentColor)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .padding(.horizontal, 32)
        .padding(.bottom, 32)
    }

    /// A single feature highlight row with icon, title, and subtitle
    private func featureRow(icon: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .frame(width: 36)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// A slider for setting a macro goal with label, value display, and unit
    private func goalSlider(label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label)
                    .font(.headline)
                Spacer()
                Text("\(Int(value.wrappedValue)) \(unit)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .ofjNumericTextTransition(value: value.wrappedValue)
            }
            Slider(value: value, in: range, step: step)
                .tint(Color.accentColor)
        }
    }

    // MARK: - Actions

    /// Request camera permission via the system prompt, then auto-advance
    private func requestCameraAccess() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            Task { @MainActor in
                cameraGranted = granted
                // Auto-advance after the system dialog resolves (granted or denied)
                withAnimation { currentPage += 1 }
            }
        }
    }

    /// Save goals, enable HealthKit if toggled, and dismiss onboarding
    private func completeOnboarding() {
        // Write goals to UserGoals (which uses @AppStorage internally)
        userGoals.dailyCalories = calorieGoal
        userGoals.dailyProtein = proteinGoal
        userGoals.dailyCarbs = carbsGoal
        userGoals.dailyFat = fatGoal

        // Enable HealthKit only when the HealthKit onboarding step is shown and opted into.
        if showsHealthKitPage && healthKitEnabled {
            UserDefaults.standard.set(true, forKey: "healthkit.enabled")
            Task { await healthKit.requestAuthorization() }
        }

        // Mark onboarding as complete — this flag prevents showing onboarding again
        withAnimation {
            hasCompletedOnboarding = true
        }

        // Also dismiss the view (needed when opened from Settings as a sheet/fullScreenCover)
        dismiss()
    }
}
