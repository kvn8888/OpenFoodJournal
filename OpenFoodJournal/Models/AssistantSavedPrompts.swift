// OpenFoodJournal — Assistant saved prompts
// AGPL-3.0 License
//
// Reusable prompts saved from a text selection in the Assistant composer.
// They live in UserDefaults as versioned JSON rather than SwiftData: a new
// CloudKit record type would need a manual production-schema promotion for
// the Preview container, and prompts are small, device-local preferences.
// JSON backups carry them; the Turso mirror and diagnostics never do.

import Foundation
import Observation
import SwiftUI

/// Saved prompts and editable custom instructions ship to OFJ Dev and OFJ
/// Preview first. Release keeps its established composer and instructions.
enum AssistantSavedPromptsFeature {
    static func isEnabled(in environment: OFJBuildEnvironment? = nil) -> Bool {
        (environment ?? .current) != .release
    }
}

nonisolated struct AssistantSavedPrompt: Codable, Equatable, Hashable, Identifiable, Sendable {
    var id: UUID
    /// The exact selected text, including line breaks and emoji.
    var text: String
    /// Optional manual label. Empty means "show the prompt itself".
    var title: String
    /// Optional single leading glyph (one grapheme: emoji, letter or symbol).
    var glyph: String
    var createdAt: Date
    var updatedAt: Date

    init(id: UUID = UUID(), text: String, title: String = "", glyph: String = "", createdAt: Date = Date()) {
        self.id = id
        self.text = text
        self.title = AssistantSavedPrompt.normalizedTitle(title)
        self.glyph = AssistantSavedPrompt.normalizedGlyph(glyph)
        self.createdAt = createdAt
        self.updatedAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, text, title, glyph, createdAt, updatedAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        text = try container.decode(String.self, forKey: .text)
        title = AssistantSavedPrompt.normalizedTitle(try container.decodeIfPresent(String.self, forKey: .title) ?? "")
        glyph = AssistantSavedPrompt.normalizedGlyph(try container.decodeIfPresent(String.self, forKey: .glyph) ?? "")
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
        updatedAt = try container.decodeIfPresent(Date.self, forKey: .updatedAt) ?? createdAt
    }

    /// Chip label: the manual title, else the complete prompt on one line.
    var displayLabel: String {
        title.isEmpty ? Self.flattened(text) : title
    }

    var hasCustomTitle: Bool { !title.isEmpty }

    /// Collapses every run of whitespace, including line and paragraph
    /// separators, to one space so a multiline prompt reads as one label.
    static func flattened(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
    }

    static func normalizedTitle(_ title: String) -> String {
        flattened(title)
    }

    /// Keeps only the first grapheme cluster, so a ZWJ family emoji or a
    /// flag stays whole while extra characters are dropped.
    static func normalizedGlyph(_ glyph: String) -> String {
        let trimmed = glyph.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "" }
        return String(first)
    }

    /// Whether `text` contains anything worth saving.
    static func isSavable(_ text: String) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Built-in starters shown on an empty conversation. Users can hide them
/// or copy one into their own saved prompts.
nonisolated struct AssistantStarterPrompt: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let text: String

    static let defaults: [AssistantStarterPrompt] = [
        .init(
            id: "plan-next-meal",
            title: "Plan my next meal",
            text: "Check my remaining calories and macros today, look at my logged micronutrients, and suggest a meal or snack that fits my goals."
        ),
        .init(
            id: "review-week",
            title: "Review my week",
            text: "Review my logged meals from the last 7 days against my goals, and highlight my main macro patterns and any notable micronutrient gaps."
        ),
        .init(
            id: "log-meal",
            title: "Log a meal",
            text: "Help me log a meal. Check my saved foods or look up official nutrition facts first, and show me the macros and key micronutrients before saving. I had: "
        ),
    ]
}

/// Inserts a prompt into an existing draft without replacing what the user
/// typed. With a selection, the prompt goes after it rather than over it.
nonisolated enum AssistantPromptInsertion {
    nonisolated struct Result: Equatable {
        var text: String
        /// Caret position after insertion, in UTF-16 units.
        var caretUTF16Offset: Int
    }

    static func inserting(_ prompt: String, into draft: String, selection: NSRange?) -> Result {
        let utf16Count = (draft as NSString).length
        let anchor = selection.map { min(max(0, $0.location + $0.length), utf16Count) } ?? utf16Count
        let prefix = (draft as NSString).substring(to: anchor)
        let suffix = (draft as NSString).substring(from: anchor)
        let separator = separatorBefore(prompt, after: prefix)
        let inserted = separator + prompt
        return Result(
            text: prefix + inserted + suffix,
            caretUTF16Offset: anchor + (inserted as NSString).length
        )
    }

    /// One space between existing text and the prompt, unless one side
    /// already has whitespace.
    static func separatorBefore(_ prompt: String, after prefix: String) -> String {
        guard let last = prefix.last, !last.isWhitespace, !last.isNewline,
              let first = prompt.first, !first.isWhitespace, !first.isNewline
        else { return "" }
        return " "
    }
}

/// Owns the ordered saved prompts and the starter visibility preference.
/// Created once by the app and injected through the environment so the
/// Assistant bar and Settings always show the same list.
@Observable
@MainActor
final class AssistantSavedPromptStore {
    static let promptsKey = "assistant.savedPrompts.v1"
    static let startersHiddenKey = "assistant.starterPromptsHidden"

    private(set) var prompts: [AssistantSavedPrompt]
    var startersHidden: Bool {
        didSet { defaults.set(startersHidden, forKey: Self.startersHiddenKey) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        prompts = Self.decode(defaults.data(forKey: Self.promptsKey))
        startersHidden = defaults.bool(forKey: Self.startersHiddenKey)
    }

    static func decode(_ data: Data?) -> [AssistantSavedPrompt] {
        guard let data, let decoded = try? JSONDecoder().decode([AssistantSavedPrompt].self, from: data) else {
            return []
        }
        var seen = Set<UUID>()
        return decoded.filter { AssistantSavedPrompt.isSavable($0.text) && seen.insert($0.id).inserted }
    }

    func prompt(id: UUID) -> AssistantSavedPrompt? {
        prompts.first { $0.id == id }
    }

    /// Saves `text` exactly as selected. An identical prompt is not
    /// duplicated; the existing one is returned with `isNew == false`.
    @discardableResult
    func add(text: String, now: Date = Date()) -> (prompt: AssistantSavedPrompt, isNew: Bool)? {
        guard AssistantSavedPrompt.isSavable(text) else { return nil }
        if let existing = prompts.first(where: { $0.text == text }) {
            return (existing, false)
        }
        let prompt = AssistantSavedPrompt(text: text, createdAt: now)
        // Newest first so a just-saved prompt is visible without scrolling.
        prompts.insert(prompt, at: 0)
        persist()
        return (prompt, true)
    }

    func update(_ id: UUID, text: String? = nil, title: String? = nil, glyph: String? = nil, now: Date = Date()) {
        guard let index = prompts.firstIndex(where: { $0.id == id }) else { return }
        var prompt = prompts[index]
        if let text, AssistantSavedPrompt.isSavable(text) { prompt.text = text }
        if let title { prompt.title = AssistantSavedPrompt.normalizedTitle(title) }
        if let glyph { prompt.glyph = AssistantSavedPrompt.normalizedGlyph(glyph) }
        guard prompt != prompts[index] else { return }
        prompt.updatedAt = now
        prompts[index] = prompt
        persist()
    }

    func delete(_ id: UUID) {
        prompts.removeAll { $0.id == id }
        persist()
    }

    func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        prompts.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    /// Moves one step toward the leading (-1) or trailing (+1) edge.
    func move(_ id: UUID, by step: Int) {
        guard let index = prompts.firstIndex(where: { $0.id == id }) else { return }
        let target = index + step
        guard prompts.indices.contains(target) else { return }
        prompts.swapAt(index, target)
        persist()
    }

    func canMove(_ id: UUID, by step: Int) -> Bool {
        guard let index = prompts.firstIndex(where: { $0.id == id }) else { return false }
        return prompts.indices.contains(index + step)
    }

    /// Restores prompts from a backup, replacing the current list.
    func replaceAll(with prompts: [AssistantSavedPrompt], startersHidden: Bool) {
        let encoded = try? JSONEncoder().encode(prompts)
        self.prompts = Self.decode(encoded)
        self.startersHidden = startersHidden
        persist()
    }

    /// UI tests start from an empty list unless they are checking persistence.
    func resetForUITesting() {
        prompts = []
        startersHidden = false
        defaults.removeObject(forKey: Self.promptsKey)
        defaults.removeObject(forKey: Self.startersHiddenKey)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(prompts) {
            defaults.set(data, forKey: Self.promptsKey)
        }
    }
}
