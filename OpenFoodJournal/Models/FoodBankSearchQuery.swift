// OpenFoodJournal — shared local lexical search for Food Bank and Archive.
// AGPL-3.0 License

import Foundation

nonisolated struct FoodBankSearchQuery: Sendable {
    enum Scope: Sendable {
        case foodBank
        case archive
    }

    private let terms: [String]

    init(_ text: String) {
        terms = Self.words(in: text)
    }

    /// Whitespace and punctuation without searchable words are equivalent to browsing.
    var isEmpty: Bool { terms.isEmpty }

    /// Archive policy is independent of the exact brand filter and result sort.
    func includes(isArchived: Bool, in scope: Scope) -> Bool {
        switch scope {
        case .foodBank: !isEmpty || !isArchived
        case .archive: isArchived
        }
    }

    /// Every query word must match a word in the name OR brand, in any order.
    /// Substrings are intentional: e.g. "berry" finds "Strawberry".
    func matches(name: String, brand: String?) -> Bool {
        guard !isEmpty else { return true }

        let words = Self.words(in: name) + Self.words(in: brand ?? "")
        return terms.allSatisfy { term in
            words.contains { $0.contains(term) }
        }
    }

    private static func words(in text: String) -> [String] {
        text
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
            // Treat apostrophes inside brand/food names as optional.
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
}
