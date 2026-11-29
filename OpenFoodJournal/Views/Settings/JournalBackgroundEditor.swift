// OpenFoodJournal — Journal appearance
import SwiftUI

private typealias CalorieState = OFJColor.JournalCalorieState

private extension CalorieState {
    var title: String {
        switch self {
        case .belowGoal: "Below goal"
        case .approachingGoal: "Near goal"
        case .goalMet: "Goal met"
        case .overGoal: "Over goal"
        }
    }

    var rangeLabel: String {
        switch self {
        case .belowGoal: "Under 80%"
        case .approachingGoal: "80–95%"
        case .goalMet: "95–105%"
        case .overGoal: "Over 105%"
        }
    }

    var spokenRange: String {
        switch self {
        case .belowGoal: "under 80 percent"
        case .approachingGoal: "80 to 95 percent"
        case .goalMet: "95 to 105 percent"
        case .overGoal: "over 105 percent"
        }
    }

    var sampleProgress: Double {
        switch self {
        case .belowGoal: 0.60
        case .approachingGoal: 0.88
        case .goalMet: 1
        case .overGoal: 1.13
        }
    }

    static func sample(_ progress: Double) -> Self {
        progress < 0.80 ? .belowGoal : progress < 0.95 ? .approachingGoal : progress < 1.05 ? .goalMet : .overGoal
    }
}

private extension JournalPalette.Part {
    /// Name of the adaptive app default, as shown beside the color row.
    func defaultName(for state: CalorieState, in scheme: ColorScheme) -> String {
        switch (self, state) {
        case (.ring, .belowGoal): scheme == .dark ? "White" : "Black"
        case (.ring, .approachingGoal): "Soft green"
        case (.ring, .goalMet), (_, .goalMet): "Green"
        case (.ring, .overGoal), (.outer, .overGoal): "Coral"
        case (.inner, .overGoal): "Orange"
        case (.inner, _): "Yellow"
        case (.outer, _): "Orange"
        }
    }
}

struct JournalBackgroundRow: View {
    @Environment(\.journalPalette) private var palette
    var body: some View {
        LabeledContent("Background gradient") {
            HStack(spacing: 6) {
                Text(palette.strength == 0 ? "Off" : palette == JournalPalette() ? "Default" : "Custom")
                HStack(spacing: 0) {
                    ForEach(CalorieState.allCases, id: \.self) { state in
                        Rectangle().fill(palette.color(.inner, for: state))
                    }
                }
                .frame(width: 32, height: 14).clipShape(Capsule())
                .accessibilityHidden(true)
            }
        }
    }
}

// MARK: - Editor

struct JournalBackgroundEditor: View {
    @AppStorage(JournalPalette.storageKey) private var data = Data()
    @Environment(UserGoals.self) private var goals
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.self) private var environment
    @State private var state = CalorieState.belowGoal
    @State private var selectedScheme: ColorScheme?
    @State private var confirmReset = false
    @ScaledMetric(relativeTo: .subheadline) private var stateRingSize: CGFloat = 18

    private var palette: JournalPalette { JournalPalette.read(data) }
    private var scheme: ColorScheme { selectedScheme ?? systemScheme }
    private var linked: Bool { state == .approachingGoal && palette.linkNear }
    private static let presets: [(name: String, rgb: UInt32)] = [
        ("Yellow", 0xFFCC00), ("Orange", 0xFF9500), ("Coral", 0xD86669),
        ("Green", 0x34C759), ("Blue", 0x0A84FF), ("Purple", 0xAF52DE)
    ]

    var body: some View {
        GeometryReader { geometry in
            // Like the approved design, the preview stays put while the controls
            // scroll, unless the screen is short or text is accessibility-sized.
            let pin = geometry.size.height >= 620 && !typeSize.isAccessibilitySize
            VStack(spacing: 0) {
                if pin {
                    previewCard
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 6)
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if !pin { previewCard }
                        colorGroup
                        strengthGroup
                        restoreGroup
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, pin ? 16 : 8)
                    .padding(.bottom, 32)
                }
            }
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Journal Background")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func edit(_ change: (inout JournalPalette) -> Void) {
        var next = palette
        change(&next)
        data = next.encoded
    }

    // MARK: Preview

    private var previewCard: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .center, spacing: 16))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        return layout {
            JournalMiniPreview(
                state: state,
                palette: palette,
                goal: max(1, Int(goals.dailyCalories.rounded()))
            )
            .environment(\.colorScheme, scheme)
            previewControls
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .journalEditorModule()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Preview")
    }

    private var previewControls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 5) {
                Image(systemName: "eye")
                Text("Preview only").textCase(.uppercase).tracking(0.6)
            }
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
            .padding(.horizontal, 9)
            .background(Color(.quaternarySystemFill), in: .capsule)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Preview only. These choices aren't saved.")

            VStack(alignment: .leading, spacing: 6) {
                fieldLabel("Appearance")
                Picker("Preview appearance", selection: Binding(get: { scheme }, set: { selectedScheme = $0 })) {
                    Text("Light").tag(ColorScheme.light)
                    Text("Dark").tag(ColorScheme.dark)
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 6) {
                fieldLabel("Calorie state")
                VStack(spacing: 2) {
                    ForEach(CalorieState.allCases, id: \.self) { item in
                        stateChoice(item)
                    }
                }
            }
        }
    }

    private func fieldLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.leading, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private func stateChoice(_ item: CalorieState) -> some View {
        let selected = item == state
        return Button {
            state = item
        } label: {
            HStack(spacing: 9) {
                ProgressRing(
                    progress: item.sampleProgress,
                    color: palette.color(.ring, for: item),
                    track: Color(.quaternarySystemFill),
                    lineWidth: 3
                )
                .frame(width: stateRingSize, height: stateRingSize)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.subheadline.weight(selected ? .semibold : .medium))
                        .foregroundStyle(.primary)
                    Text(item.rangeLabel)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color(.quaternarySystemFill))
                }
            }
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.title), \(item.spokenRange) of calorie goal")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Colors

    private var colorGroup: some View {
        let footer = linked
            ? "Near goal uses the Below goal glow. Its calendar ring color is still set here."
            : "The inner color glows from the top of the screen; the outer color fades out behind your meals. Each glow color is used in Light and Dark, at an intensity tuned for each. The ring color marks \(state.title) days in the calendar."
        return JournalEditorGroup(header: "\(state.title) colors", footer: footer) {
            if state == .approachingGoal {
                Toggle(isOn: Binding(
                    get: { palette.linkNear },
                    set: { newValue in edit { $0.setLinkNear(newValue) } }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Same as Below goal")
                        Text("By default, Near and Below goal share one glow.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
                .frame(minHeight: 56)
                JournalEditorSeparator()
            }
            if linked {
                Button {
                    state = .belowGoal
                } label: {
                    HStack {
                        Text("Edit Below goal colors").foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.horizontal, 18)
                    .frame(minHeight: 56)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            } else {
                colorStack(.inner)
                JournalEditorSeparator()
                colorStack(.outer)
            }
            JournalEditorSeparator()
            colorStack(.ring)
        }
    }

    private func colorStack(_ part: JournalPalette.Part) -> some View {
        let current = palette.value(part, for: state)
        let preset = Self.presets.first { $0.rgb == current }
        let isCustom = current != nil && preset == nil
        let valueText: String = if let current {
            preset?.name ?? String(format: "#%06X", current)
        } else {
            "Default · \(part.defaultName(for: state, in: scheme))"
        }
        let title = part == .ring ? "Ring color" : part.label

        return VStack(alignment: .leading, spacing: 10) {
            JournalValueHeader(title: title, value: valueText)

            JournalSwatchFlow(spacing: 8) {
                Button {
                    edit { $0.set(part, for: state, to: nil) }
                } label: {
                    HStack(spacing: 7) {
                        Circle()
                            .fill(JournalPalette().color(part, for: state))
                            .environment(\.colorScheme, scheme)
                            .overlay { Circle().strokeBorder(.black.opacity(0.1)) }
                            .frame(width: 22, height: 22)
                        Text("Default")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                    }
                    .padding(.leading, 5)
                    .padding(.trailing, 12)
                    .frame(minHeight: 32)
                    .background(Color(.quaternarySystemFill), in: .capsule)
                    .journalSelectionRing(current == nil, shape: Capsule())
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("App default, \(part.defaultName(for: state, in: scheme))")
                .accessibilityAddTraits(current == nil ? .isSelected : [])

                ForEach(Self.presets, id: \.rgb) { option in
                    Button {
                        edit { $0.set(part, for: state, to: option.rgb) }
                    } label: {
                        Circle()
                            .fill(JournalPalette.color(option.rgb))
                            .overlay { Circle().strokeBorder(.black.opacity(0.1)) }
                            .frame(width: 32, height: 32)
                            .journalSelectionRing(current == option.rgb, shape: Circle())
                            .contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.name)
                    .accessibilityAddTraits(current == option.rgb ? .isSelected : [])
                }

                AnyColorWell(
                    title: "Choose any \(title.lowercased())",
                    selection: colorBinding(part),
                    custom: isCustom ? palette.color(part, for: state) : nil
                )
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
        .padding(.horizontal, 18)
        .padding(.top, 12)
        .padding(.bottom, 14)
    }

    private func colorBinding(_ part: JournalPalette.Part) -> Binding<Color> {
        Binding(
            get: { palette.color(part, for: state) },
            set: { color in
                var env = environment
                env.colorScheme = scheme
                let rgb = color.resolve(in: env)
                func byte(_ channel: Float) -> UInt32 { UInt32((min(1, max(0, channel)) * 255).rounded()) }
                let value = (byte(rgb.red) << 16) | (byte(rgb.green) << 8) | byte(rgb.blue)
                edit { $0.set(part, for: state, to: value) }
            }
        )
    }

    // MARK: Strength and restore

    private var strengthText: String {
        let value = palette.strength
        return "\(value)%" + (value == 100 ? " · Default" : value == 0 ? " · Off" : "")
    }

    private var strengthGroup: some View {
        JournalEditorGroup(
            header: "All states",
            footer: "Scales the glow for all four calorie states. Calendar rings and macro colors don’t change."
        ) {
            VStack(alignment: .leading, spacing: 4) {
                JournalValueHeader(title: "Strength", value: strengthText)
                    .accessibilityHidden(true)
                Slider(value: Binding(
                    get: { Double(palette.strength) },
                    set: { value in edit { $0.strength = Int(value.rounded()) } }
                ), in: 0...200, step: 10)
                .accessibilityLabel("Glow strength")
                .accessibilityValue(strengthText.replacingOccurrences(of: " · ", with: ", "))
                HStack {
                    Text("Off")
                    Spacer()
                    Text("Bold")
                }
                .overlay { Text("Default") }
                .font(.caption)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 18)
            .padding(.top, 12)
            .padding(.bottom, 14)
        }
    }

    private var restoreGroup: some View {
        let isDefault = palette == JournalPalette()
        return JournalEditorGroup(
            footer: "Color and strength changes save as you make them and apply wherever the Journal glow and calendar rings appear."
        ) {
            Button {
                confirmReset = true
            } label: {
                HStack(spacing: 16) {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 22)
                    Text("Restore app defaults")
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.tint)
                .opacity(isDefault ? 0.42 : 1)
                .padding(.horizontal, 18)
                .frame(minHeight: 56)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .disabled(isDefault)
            // Anchored here so the iOS 26 popover points at the row.
            .confirmationDialog("Restore all gradient and ring colors and reset strength to 100%?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Restore defaults", role: .destructive) { data = Data() }
                Button("Cancel", role: .cancel) {}
            }
        }
    }
}

// MARK: - Editor building blocks

private struct JournalEditorGroup<Content: View>: View {
    var header: String?
    var footer: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let header {
                Text(header)
                    .font(.footnote.weight(.semibold))
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 18)
                    .padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
            }
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .journalEditorModule()
            if let footer {
                Text(footer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineSpacing(2)
                    .padding(.horizontal, 18)
                    .padding(.top, 9)
            }
        }
    }
}

/// Title with its current value trailing, stacked at accessibility sizes.
private struct JournalValueHeader: View {
    let title: String
    let value: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            Text(title)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 0) }
            Text(value)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct JournalEditorSeparator: View {
    var body: some View {
        Divider().padding(.leading, 18)
    }
}

private extension View {
    func journalEditorModule() -> some View {
        background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            }
    }

    /// A 2 pt gap and a 2 pt label-colored ring outside the shape.
    func journalSelectionRing<S: Shape>(_ selected: Bool, shape: S) -> some View {
        overlay {
            if selected {
                shape.stroke(Color.primary, lineWidth: 2).padding(-3)
            }
        }
    }
}

/// Leading-aligned wrapping row for the swatches.
private struct JournalSwatchFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(width: width, subviews: subviews)
        let height = rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1))
        let used = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (indices: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if !current.indices.isEmpty, current.width + spacing + size.width > width {
                rows.append(current)
                current = ([], 0, 0)
            }
            current.width += (current.indices.isEmpty ? 0 : spacing) + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

/// The system color well, dressed as the approved rainbow "+" swatch. Taps
/// pass through the decoration to the native picker underneath.
private struct AnyColorWell: View {
    let title: String
    @Binding var selection: Color
    let custom: Color?

    var body: some View {
        ColorPicker(title, selection: $selection, supportsOpacity: false)
            .labelsHidden()
            .frame(width: 32, height: 32)
            .overlay {
                ZStack {
                    Circle().fill(AngularGradient(
                        colors: [.red, .orange, .yellow, .green, .blue, .purple, .red],
                        center: .center,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(270)
                    ))
                    Circle().fill(Color(.secondarySystemGroupedBackground)).padding(3)
                    if let custom {
                        Circle().fill(custom).padding(5)
                    } else {
                        Image(systemName: "plus")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.secondary)
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .journalSelectionRing(custom != nil, shape: Circle())
            .accessibilityAddTraits(custom != nil ? .isSelected : [])
    }
}

private struct ProgressRing: View {
    let progress: Double
    let color: Color
    let track: Color
    let lineWidth: CGFloat
    var dashed = false

    var body: some View {
        ZStack {
            if dashed {
                Circle()
                    .inset(by: lineWidth / 2)
                    .stroke(track, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [2.5, 4]))
            } else {
                Circle().inset(by: lineWidth / 2).stroke(track, lineWidth: lineWidth)
                Circle()
                    .inset(by: lineWidth / 2)
                    .trim(from: 0, to: min(1, max(0, progress)))
                    .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
    }
}

// MARK: - Mini Journal

/// A miniature Journal laid out in 402 × 874 pt iPhone points, then scaled,
/// using the production Journal background. It is a picture, so its type does
/// not scale with Dynamic Type; its accessibility label describes it instead.
private struct JournalMiniPreview: View {
    let state: CalorieState
    let palette: JournalPalette
    let goal: Int

    @AppStorage(JournalAppearanceSettings.showFoodImagesKey) private var showImages = JournalAppearanceSettings.defaultShowFoodImages
    @Environment(\.colorScheme) private var scheme

    private static let scale: CGFloat = 0.34
    private static let size = CGSize(width: 402, height: 874)

    private var dark: Bool { scheme == .dark }
    private var card: Color { dark ? .white.opacity(0.07) : .white.opacity(0.62) }
    private var edge: Color { dark ? .white.opacity(0.08) : .black.opacity(0.06) }
    private var separator: Color {
        dark ? Color(red: 84 / 255, green: 84 / 255, blue: 88 / 255).opacity(0.45)
            : Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255).opacity(0.14)
    }
    private var track: Color { Color(red: 120 / 255, green: 120 / 255, blue: 128 / 255).opacity(dark ? 0.3 : 0.16) }

    private func kcal(_ progress: Double) -> Int { Int((Double(goal) * progress / 10).rounded()) * 10 }

    var body: some View {
        let s = Self.scale
        ZStack(alignment: .top) {
            JournalCalorieBackground(state: state)
            VStack(spacing: 0) {
                statusBar
                navigationBar
                calendar
                summary
                meals
                Spacer(minLength: 0)
            }
            fab
            Capsule().fill(.primary).frame(width: 140, height: 5)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 8)
        }
        .foregroundStyle(.primary)
        .ignoresSafeArea()
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.journalPalette, palette)
        .dynamicTypeSize(.large)
        .scaleEffect(s, anchor: .topLeading)
        .frame(width: Self.size.width * s, height: Self.size.height * s, alignment: .topLeading)
        .clipShape(.rect(cornerRadius: 48 * s, style: .continuous))
        .background {
            RoundedRectangle(cornerRadius: 48 * s, style: .continuous)
                .stroke(Color(red: 0x1D / 255, green: 0x1D / 255, blue: 0x1F / 255), lineWidth: 5)
        }
        .shadow(color: .black.opacity(0.16), radius: 12, y: 10)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(accessibilityDescription)
    }

    private var accessibilityDescription: String {
        let total = kcal(state.sampleProgress)
        let glow = palette.strength == 0 ? "Glow off" : "Glow at \(palette.strength)% strength"
        return "Journal preview, \(dark ? "Dark" : "Light") appearance, \(state.title): \(total.formatted()) of \(goal.formatted()) kcal. \(glow)."
    }

    private var statusBar: some View {
        HStack {
            Text("9:41").font(.system(size: 17, weight: .semibold))
            Spacer()
            HStack(spacing: 6) {
                ForEach(Array([17, 17, 26].enumerated()), id: \.offset) { _, width in
                    RoundedRectangle(cornerRadius: 3).frame(width: CGFloat(width), height: 11)
                }
            }
        }
        .padding(.leading, 50)
        .padding(.trailing, 34)
        .padding(.top, 12)
        .frame(height: 54)
    }

    private var navigationBar: some View {
        HStack {
            glassButton
            Spacer()
            Text("Today").font(.system(size: 17, weight: .semibold))
            Spacer()
            glassButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 4)
        .padding(.bottom, 6)
    }

    private var glassButton: some View {
        Circle()
            .fill(card)
            .overlay { Circle().strokeBorder(edge) }
            .overlay {
                VStack(spacing: 3) {
                    ForEach(0..<3, id: \.self) { _ in Capsule().frame(width: 18, height: 3) }
                }
                .foregroundStyle(.secondary)
            }
            .frame(width: 44, height: 44)
    }

    private var calendar: some View {
        let days: [(String, Int, Double?)] = [
            ("MON", 24, 0.62), ("TUE", 25, 1.01), ("WED", 26, 0.88), ("THU", 27, 1.14),
            ("FRI", 28, state.sampleProgress), ("SAT", 29, nil), ("SUN", 30, nil)
        ]
        return HStack(spacing: 2) {
            ForEach(days.indices, id: \.self) { index in
                let (name, number, progress) = days[index]
                let selected = number == 28
                let future = progress == nil
                let tone: HierarchicalShapeStyle = selected ? .primary : future ? .tertiary : .secondary
                VStack(spacing: 4) {
                    Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(tone)
                    ZStack {
                        if let progress {
                            ProgressRing(
                                progress: progress,
                                color: palette.color(.ring, for: .sample(progress)),
                                track: track,
                                lineWidth: 3
                            )
                        } else {
                            ProgressRing(progress: 0, color: .clear, track: Color(.tertiaryLabel), lineWidth: 3, dashed: true)
                        }
                        Text("\(number)").font(.system(size: 20, weight: selected ? .bold : .regular)).foregroundStyle(tone)
                    }
                    .frame(width: 40, height: 40)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(card)
                            .overlay { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(edge) }
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
        .padding(.bottom, 8)
    }

    private var summary: some View {
        let progress = state.sampleProgress
        return HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(kcal(progress).formatted())
                    .font(.system(size: 32, weight: .bold, design: .rounded))
                    .tracking(-0.64)
                Text("of \(goal.formatted()) kcal")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: -5) {
                ForEach(Array([(Color.blue, 0.72), (Color.green, 0.8), (Color.yellow, 0.66)].enumerated()), id: \.offset) { _, ring in
                    ProgressRing(progress: ring.1 * progress, color: ring.0, track: track, lineWidth: 4.3)
                        .frame(width: 40, height: 40)
                }
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .background(card, in: .rect(cornerRadius: 24, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(edge) }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 14)
    }

    private static let mealSamples: [(String, [(String, String, Int)])] = [
        ("Breakfast", [("Greek yogurt & berries", "1 bowl", 260), ("Oat milk latte", "16 fl oz", 190)]),
        ("Lunch", [("Chicken grain bowl", "1 bowl", 640), ("Apple", "1 medium", 95)]),
        ("Dinner", [("Pesto pasta", "1½ cups", 520)])
    ]
    private static let photos: [(Color, Color)] = [
        (Color(red: 0.965, green: 0.890, blue: 0.769), Color(red: 0.851, green: 0.627, blue: 0.420)),
        (Color(red: 0.784, green: 0.635, blue: 0.478), Color(red: 0.478, green: 0.322, blue: 0.212)),
        (Color(red: 0.843, green: 0.902, blue: 0.702), Color(red: 0.561, green: 0.682, blue: 0.353)),
        (Color(red: 1.000, green: 0.706, blue: 0.635), Color(red: 0.851, green: 0.325, blue: 0.310)),
        (Color(red: 0.953, green: 0.886, blue: 0.663), Color(red: 0.725, green: 0.537, blue: 0.227))
    ]

    private var meals: some View {
        VStack(spacing: 0) {
            ForEach(Array(Self.mealSamples.enumerated()), id: \.offset) { mealIndex, meal in
                HStack(alignment: .firstTextBaseline) {
                    Text(meal.0).font(.system(size: 20, weight: .bold))
                    Spacer()
                    Text("\(meal.1.reduce(0) { $0 + $1.2 }) kcal")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 4)
                ForEach(Array(meal.1.enumerated()), id: \.offset) { rowIndex, row in
                    let photo = Self.photos[(Self.mealSamples.prefix(mealIndex).reduce(0) { $0 + $1.1.count } + rowIndex) % Self.photos.count]
                    HStack(spacing: 12) {
                        if showImages {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(LinearGradient(colors: [photo.0, photo.1], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .frame(width: 44, height: 44)
                        }
                        VStack(alignment: .leading, spacing: 0) {
                            Text(row.0).font(.system(size: 17))
                            Text(row.1).font(.system(size: 14)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(row.2)")
                            .font(.system(size: 16, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .overlay(alignment: .top) {
                        if rowIndex > 0 {
                            Rectangle().fill(separator).frame(height: 1).padding(.leading, 20)
                        }
                    }
                }
            }
        }
    }

    private var fab: some View {
        Circle()
            .fill(card)
            .overlay { Circle().strokeBorder(edge) }
            .overlay {
                ZStack {
                    Capsule().frame(width: 24, height: 3)
                    Capsule().frame(width: 3, height: 24)
                }
            }
            .frame(width: 62, height: 62)
            .shadow(color: .black.opacity(0.14), radius: 11, y: 8)
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 40)
    }
}
