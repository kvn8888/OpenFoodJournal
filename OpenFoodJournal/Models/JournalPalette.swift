import SwiftUI

/// Local appearance overrides. An absent color keeps its adaptive system default.
struct JournalPalette: Codable, Equatable {
    typealias State = OFJColor.JournalCalorieState
    static let storageKey = "appearance.journalPalette.v1"

    struct Colors: Codable, Equatable {
        var inner: UInt32?
        var outer: UInt32?
        var ring: UInt32?
    }

    enum Part: CaseIterable {
        case inner, outer, ring

        var label: String {
            switch self {
            case .inner: "Inner color"
            case .outer: "Outer color"
            case .ring: "Calendar ring"
            }
        }

        var keyPath: WritableKeyPath<Colors, UInt32?> {
            switch self {
            case .inner: \.inner
            case .outer: \.outer
            case .ring: \.ring
            }
        }
    }

    private var colors: [String: Colors] = [:]
    var strength = 100
    private(set) var linkNear = true

    static func read(_ data: Data) -> Self {
        guard var palette = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        palette.strength = min(200, max(0, palette.strength))
        return palette
    }

    var encoded: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    private func source(_ state: State, _ part: Part) -> String {
        (state == .approachingGoal && linkNear && part != .ring ? State.belowGoal : state).rawValue
    }

    func value(_ part: Part, for state: State) -> UInt32? {
        colors[source(state, part)]?[keyPath: part.keyPath]
    }

    mutating func set(_ part: Part, for state: State, to value: UInt32?) {
        let key = source(state, part)
        var overrides = colors[key] ?? Colors()
        overrides[keyPath: part.keyPath] = value
        colors[key] = overrides == Colors() ? nil : overrides
    }

    mutating func setLinkNear(_ linked: Bool) {
        guard linked != linkNear else { return }
        let below = colors[State.belowGoal.rawValue] ?? Colors()
        linkNear = false
        set(.inner, for: .approachingGoal, to: linked ? nil : below.inner)
        set(.outer, for: .approachingGoal, to: linked ? nil : below.outer)
        linkNear = linked
    }

    static func color(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    func color(_ part: Part, for state: State) -> Color {
        if let rgb = value(part, for: state) { return Self.color(rgb) }
        switch part {
        case .ring: return state.ringColor
        case .inner: return state.gradientStops.inner
        case .outer: return state.gradientStops.outer
        }
    }
}

extension EnvironmentValues {
    @Entry var journalPalette = JournalPalette()
}
