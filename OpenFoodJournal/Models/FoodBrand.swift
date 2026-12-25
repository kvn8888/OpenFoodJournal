// OpenFoodJournal — brand names that mean the same thing
// AGPL-3.0 License

import Foundation

/// Decides when two brand spellings are the same brand. "LACTAID", "Lactaid"
/// and "lactaid " match; so do "Hershey's" and "Hersheys". "Kirkland" and
/// "Kirkland Signature" do not: only the user can say those are one brand.
///
/// Nothing here rewrites stored foods. Matching happens when brands are
/// grouped, filtered or merged, so every food keeps the spelling it was saved with.
nonisolated enum FoodBrand {
    static func trimmed(_ brand: String?) -> String? {
        let value = brand?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    /// Ignores capitals, accents, full-width letters, punctuation and spacing.
    static func key(_ brand: String?) -> String? {
        guard let brand = trimmed(brand) else { return nil }
        let folded = brand.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
                                   locale: Locale(identifier: "en_US_POSIX"))
        let words = folded
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "’", with: "")
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        // A brand made only of symbols still needs a key of its own.
        return words.isEmpty ? folded : words.joined(separator: " ")
    }

    /// The spelling to show for one brand: the one used most, then one that
    /// isn't all capitals or all lowercase, then alphabetical so it never flickers.
    static func preferredSpelling(_ counts: [String: Int]) -> String? {
        counts.min { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            let mixed = (isMixedCase(lhs.key), isMixedCase(rhs.key))
            if mixed.0 != mixed.1 { return mixed.0 }
            return lhs.key < rhs.key
        }?.key
    }

    /// Reuses the spelling already in the collection, or returns the new one.
    static func matchingSpelling(for brand: String?, in existing: [String?]) -> String? {
        guard let brand = trimmed(brand), let key = key(brand) else { return nil }
        let counts = Dictionary(existing.compactMap(trimmed).filter { Self.key($0) == key }.map { ($0, 1) },
                                uniquingKeysWith: +)
        return preferredSpelling(counts) ?? brand
    }

    private static func isMixedCase(_ text: String) -> Bool {
        text != text.uppercased() && text != text.lowercased()
    }
}
