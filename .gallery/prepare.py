"""Apply disposable simulator fixture instrumentation inside the checked-out release source."""
from pathlib import Path
import sys
root = Path('OpenFoodJournal')
current = (root/'Services/OFJBuildEnvironment.swift').exists()
def edit(file, *pairs):
    p=root/file
    s=p.read_text()
    for a,b in pairs:
        if a not in s: raise ValueError(f'{p}: {a}')
        s=s.replace(a,b,1)
    p.write_text(s)
p=root/'Models/ScreenshotFixtures.swift'
s=p.read_text().replace('#if DEBUG','#if targetEnvironment(simulator)').replace('if !AssistantComposerDemo.isActive {','if false {')
p.write_text(s+'\n'+(Path(__file__).parent/'Probe.swift').read_text())
app=root/'OpenFoodJournalApp.swift'
s=app.read_text().replace('#if DEBUG\n        ScreenshotConfiguration.prepare()', '#if targetEnvironment(simulator)\n        GalleryProbe.install()\n        ScreenshotConfiguration.prepare()').replace('defaults.set(true, forKey: "hasCompletedOnboarding")','defaults.set(!GalleryProbe.page.hasPrefix("onboard"), forKey: "hasCompletedOnboarding")').replace('#if DEBUG\n        if ScreenshotConfiguration.isEnabled','#if targetEnvironment(simulator)\n        if ScreenshotConfiguration.isEnabled')
a=s.index('#if DEBUG\n        if isUITest')
b=s.index('_chatService = State(initialValue:',a)
s=s[:a]+'#if targetEnvironment(simulator)\n        if isUITest {\n            '+s[b:]
app.write_text(s)
edit('Services/ChatModelProxy.swift',('#if DEBUG\n/// Deterministic', '#if targetEnvironment(simulator)\n/// Deterministic'))
edit('ContentView.swift',('AppTab = .journal','AppTab = AppTab(rawValue: GalleryProbe.env["OFJ_TAB"] ?? "") ?? .journal'))
edit('Views/Onboarding/OnboardingView.swift',('private var currentPage = 0','private var currentPage = Int(GalleryProbe.env["OFJ_STEP"] ?? "") ?? 0'))
edit('Views/DailyLog/DailyLogView.swift',('private var presentedSheet: DailyLogSheet?', '''private var presentedSheet: DailyLogSheet? = GalleryProbe.page.hasPrefix("scan") ? .scan : nil
    @State private var galleryPath: [JournalRoute] = GalleryProbe.page.hasPrefix("settings") ? [.settings] : []'''),('NavigationStack {','NavigationStack(path: $galleryPath) {'))
if current:
    # Heterogeneous route types used in the hub require a NavigationPath.
    edit('Views/DailyLog/DailyLogView.swift',('galleryPath: [JournalRoute] = GalleryProbe.page.hasPrefix("settings") ? [.settings] : []','galleryPath = NavigationPath(GalleryProbe.page.hasPrefix("settings") ? [JournalRoute.settings] : [])'))
    routes='environment appearance journalBackground goalsMeals micronutrientGoals ai scanning assistant research keys usage foodBank shelf foodIcons connections appleHealth turso data safety disclaimers about'.split()
    switch='\n'.join(f'case "settings-{r}": .{r}' for r in routes)+'\ncase "settings-key-gemini": .key(.gemini)'
    switch += ''.join(f'\ncase "settings-key-{k}": .key(.{k})' for k in 'openRouter azureOpenAI openAI anthropic museSpark openAICompatible tavily parallel exa'.split())
    edit('Views/Settings/Hub/SettingsHubView.swift',('    var body: some View {',f'''    @State private var galleryRoute: SettingsHubRoute?
    var initialRoute: SettingsHubRoute? {{
        switch GalleryProbe.page {{
        {switch}
        default: nil
        }}
    }}
    var body: some View {{'''),('        .environment(credentials)\n        .onAppear','''        .navigationDestination(item: $galleryRoute) { route in
            SettingsHubDestination(route: route).environment(credentials)
        }
        .task {
            try? await Task.sleep(for: .milliseconds(350))
            galleryRoute = initialRoute
        }
        .environment(credentials)
        .onAppear'''))
chat='Views/Chat/ChatView.swift'
anchor='        .onChange(of: navigation.attachmentTransition.phase)' if current else '            .sheet(isPresented: $showThreadList)'
code='''
        .task {
            try? await Task.sleep(for: .milliseconds(650))
            switch GalleryProbe.page {
            case "composer", "reasoning":
                inputFocused = true
                draft = "How much protein did I log today?"
            default: break
            }
'''
if current: code+='''            if GalleryProbe.page == "sidebar" { openSidebar() }
            if GalleryProbe.page == "attachments" { toggleComposerOverlay(.attachments) }
            if GalleryProbe.page == "reasoning" {
                try? await Task.sleep(for: .milliseconds(450))
                toggleComposerOverlay(.modelMode)
            }
'''
else: code+='            if GalleryProbe.page == "sidebar" { showThreadList = true }\n'
edit(chat,(anchor,code+'        }\n'+anchor))
p=root/'Views/Scan/ScanCaptureView.swift'
s=p.read_text().replace('#if DEBUG\n        if ScreenshotConfiguration.isEnabled', '#if targetEnvironment(simulator)\n        if ScreenshotConfiguration.isEnabled && GalleryProbe.page != "scan-review"').replace('#if DEBUG\n/// Exercises','#if targetEnvironment(simulator)\n/// Exercises')
s=s.replace('await camera.setup()', '''if GalleryProbe.page == "scan-review" {
                let sample = UIGraphicsImageRenderer(size: CGSize(width: 640,height: 640)).image { ctx in
                    UIColor.systemBackground.setFill()
                    ctx.fill(CGRect(x: 0,y: 0,width: 640,height: 640))
                    ("🥣" as NSString).draw(at: CGPoint(x: 135,y: 135), withAttributes: [.font:UIFont.systemFont(ofSize:320)])
                }
                addCapturedPhoto(sample)
                return
            }
            await camera.setup()''',1)
p.write_text(s)
if not current:
    edit('Views/Settings/SettingsView.swift',('    var body: some View {','''    @State private var captureDetail = false
    var body: some View {'''),('.navigationTitle("Settings")','''.navigationTitle("Settings")
        .task { captureDetail = GalleryProbe.page.hasPrefix("settings-") }
        .navigationDestination(isPresented: $captureDetail) {
            switch GalleryProbe.page {
            case "settings-goalsMeals": GoalsEditorView()
            case "settings-shelf": if let prefs = preferences.first { ShelfRecommendationSettingsView(preferences: prefs) }
            case "settings-turso": TursoIntegrationSettingsView()
            default: HealthDisclaimerView()
            }
        }'''))
first_log = root/'Views/Onboarding/FirstLogOnboardingFlow.swift'
if first_log.exists():
    edit('Views/Onboarding/FirstLogOnboardingFlow.swift', ('private var path: [Step] = []', '''private var path: [Step] = {
        switch GalleryProbe.page {
        case "onboard-1": return [.practice]
        case "onboard-2": return [.practice, .targets]
        case "onboard-3": return [.practice, .targets, .aiScanning]
        default: return []
        }
    }()'''))
    edit('Models/ScreenshotFixtures.swift',('id: id(index + 1), name: foodNames[index]', '''id: id(index + 1), name: GalleryProbe.page == "food-bank-long" && index == 0 ? "Berry yogurt bowl with toasted almonds, blueberries and rolled oats" : foodNames[index]'''))
