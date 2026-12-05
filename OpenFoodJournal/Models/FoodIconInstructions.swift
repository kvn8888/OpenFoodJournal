// OpenFoodJournal — food icon generation instructions
// AGPL-3.0 License

import Foundation

enum FoodIconInstructions {
    static let textKey = "foodBank.iconInstructions.text"
    static let defaultStyle = """
    Create one simple centered 3D emoji-style food icon with no text.
    Keep clear margin around the complete food silhouette. Avoid props, plates,
    outlines, reflections, ambient glow, and cast shadows.
    """

    static func instructions(style: String?, transparent: Bool) -> String {
        let background = transparent ? "Isolate the food on a transparent background." : """
        Judge the dominant food object's brightness before rendering:
        - For a dark food, use a uniform warm off-white background.
        - For a light food, use a uniform charcoal background.
        Use exactly one flat background color. No gradient, texture, horizon, or vignette.
        """
        return [style ?? defaultStyle, background].joined(separator: "\n\n")
    }

    // https://developers.openai.com/api/docs/guides/image-prompting
    // https://developers.openai.com/api/reference/resources/images/methods/generate
    static func supportsTransparency(provider: FoodIconImageProvider, model: String) -> Bool {
        guard provider == .openAI else { return false }
        switch model {
        case "gpt-image-2.6-flare", "gpt-image-2.6-sunburst",
             "gpt-image-2.5-flare", "gpt-image-2.5-sunburst",
             "gpt-image-2.5-flare-2026-09-08", "gpt-image-2.5-sunburst-2026-09-08",
             "gpt-image-2", "gpt-image-2-2026-04-21", "gpt-image-1.5", "gpt-image-1-mini":
            return true
        default:
            return false
        }
    }
}
