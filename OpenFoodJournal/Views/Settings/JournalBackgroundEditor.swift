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
        case .approachingGoal: "80% to under 95%"
        case .goalMet: "95% to under 105%"
        case .overGoal: "105% or more"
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

struct JournalBackgroundEditor: View {
    @AppStorage(JournalPalette.storageKey) private var data = Data()
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.self) private var environment
    @State private var state = CalorieState.belowGoal
    @State private var selectedScheme: ColorScheme?
    @State private var confirmReset = false

    private var palette: JournalPalette { JournalPalette.read(data) }
    private var scheme: ColorScheme { selectedScheme ?? systemScheme }
    private var linked: Bool { state == .approachingGoal && palette.linkNear }
    private let presets: [(String, UInt32)] = [
        ("Yellow", 0xFFCC00), ("Orange", 0xFF9500), ("Coral", 0xD86669),
        ("Green", 0x34C759), ("Blue", 0x0A84FF), ("Purple", 0xAF52DE)
    ]

    var body: some View {
        GeometryReader { geometry in
            let pin = geometry.size.height >= 740 && !typeSize.isAccessibilitySize
            VStack(spacing: 0) {
                if pin { preview.padding(.horizontal).padding(.vertical, 6) }
                Form {
                    if !pin { Section { preview } }
                    Section {
                        if state == .approachingGoal {
                            Toggle("Match below-goal gradient", isOn: Binding(
                                get: { palette.linkNear },
                                set: { newValue in edit { $0.setLinkNear(newValue) } }
                            ))
                        }
                        if !linked {
                            colorRow(.inner)
                            colorRow(.outer)
                        }
                        colorRow(.ring)
                    } header: { Text("\(state.title) colors") }
                    Section("All states") {
                        LabeledContent("Gradient strength", value: "\(palette.strength)%")
                        Slider(value: Binding(
                            get: { Double(palette.strength) },
                            set: { value in edit { $0.strength = Int(value.rounded()) } }
                        ), in: 0...200, step: 10)
                        .accessibilityLabel("Gradient strength")
                        .accessibilityValue("\(palette.strength) percent")
                    }
                    Section {
                        Button("Restore app defaults", role: .destructive) { confirmReset = true }
                            .disabled(palette == JournalPalette())
                    }
                }
            }
        }
        .navigationTitle("Journal Background")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Restore all gradient and ring colors and reset strength to 100%?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Restore defaults", role: .destructive) { data = Data() }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func edit(_ change: (inout JournalPalette) -> Void) {
        var next = palette
        change(&next)
        data = next.encoded
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Preview").font(.headline)
                Spacer()
                Picker("Preview appearance", selection: Binding(get: { scheme }, set: { selectedScheme = $0 })) {
                    Text("Light").tag(ColorScheme.light)
                    Text("Dark").tag(ColorScheme.dark)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 160)
            }
            JournalPalettePreview(state: state, palette: palette)
                .environment(\.colorScheme, scheme)
                .environment(\.journalPalette, palette)
            Picker("Calorie state", selection: $state) {
                ForEach(CalorieState.allCases, id: \.self) { state in
                    Text("\(state.title) · \(state.rangeLabel)").tag(state)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .accessibilityLabel("Preview calorie state")
        }
    }

    private func colorRow(_ part: JournalPalette.Part) -> some View {
        let current = palette.value(part, for: state)
        let binding = Binding<Color>(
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
        return VStack(alignment: .leading, spacing: 2) {
            ColorPicker(part.label, selection: binding, supportsOpacity: false)
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    Button("Default") { edit { $0.set(part, for: state, to: nil) } }
                        .font(.caption).padding(.trailing, 8)
                        .accessibilityAddTraits(current == nil ? .isSelected : [])
                    ForEach(presets, id: \.1) { name, rgb in
                        Button {
                            edit { $0.set(part, for: state, to: rgb) }
                        } label: {
                            Circle().fill(JournalPalette.color(rgb)).frame(width: 23, height: 23)
                                .padding(3)
                                .overlay { if current == rgb { Circle().stroke(.primary, lineWidth: 2) } }
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("\(part.label), \(name)")
                        .accessibilityAddTraits(current == rgb ? .isSelected : [])
                    }
                }
                .buttonStyle(.borderless)
            }
            .scrollIndicators(.hidden)
        }
        .padding(.vertical, 4)
    }
}

private struct JournalPalettePreview: View {
    let state: CalorieState
    let palette: JournalPalette
    @AppStorage(JournalAppearanceSettings.showFoodImagesKey) private var showImages = JournalAppearanceSettings.defaultShowFoodImages

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Journal").font(.headline)
            HStack {
                ForEach(Array(["M", "T", "W", "T", "F", "S", "S"].enumerated()), id: \.offset) { index, name in
                    let dayState = index == 4 ? state : CalorieState.allCases[index % 4]
                    VStack(spacing: 2) {
                        Text(name).font(.caption2)
                        ZStack {
                            Circle().stroke(.secondary.opacity(0.18), lineWidth: 2)
                            if index < 5 {
                                Circle().trim(from: 0, to: min(1, dayState.sampleProgress))
                                    .stroke(palette.color(.ring, for: dayState), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                            }
                            Text("\(index + 8)").font(.caption2)
                        }
                        .frame(width: 23, height: 23)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                    .background { if index == 4 { RoundedRectangle(cornerRadius: 7).fill(.thinMaterial) } }
                }
            }
            Text("\(Int(state.sampleProgress * 2000)) / 2,000 kcal").font(.subheadline.bold())
            HStack {
                if showImages { Image(systemName: "fork.knife").accessibilityHidden(true) }
                Text("Lunch").bold()
                Spacer()
                Text("Rice bowl")
            }.font(.caption)
        }
        .padding(12)
        .foregroundStyle(.primary)
        .background { JournalCalorieBackground(radiusScale: 0.32, state: state) }
        .clipShape(.rect(cornerRadius: 14))
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.secondary.opacity(0.2)) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Sample Journal, \(state.title), \(state.rangeLabel)")
    }
}
