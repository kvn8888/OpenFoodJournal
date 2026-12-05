// OpenFoodJournal — Log Food artwork sizing
// AGPL-3.0 License

import SwiftUI

struct LogFoodArtworkSource: Equatable {
    let inline: Data?
    let generation: UUID?
    let reference: Data?

    init(food: SavedFood, useGenerated: Bool) {
        let usesBitmap = useGenerated || food.normalizedEmoji == nil
        inline = usesBitmap ? food.generatedIconImageData : nil
        generation = usesBitmap ? food.iconGenerationID : nil
        reference = usesBitmap ? food.iconReferenceData : nil
    }

    var hasOriginal: Bool { generation != nil || reference != nil }

    static func pixelLength(_ data: Data?) -> CGFloat {
        guard let data, let size = AssistantImageGeometry.pixelSize(of: data) else { return 0 }
        return max(size.width, size.height)
    }
}

struct LogFoodArtworkLayout {
    static let expandedSide: CGFloat = 156
    private static let minimumPixels = expandedSide * 2
    static let manualResizeKey = "appearance.tapToResizeFoodArtwork"

    private(set) var automatic: Bool
    var manual: Bool?
    var isLocked: Bool

    init(inlinePixels: CGFloat, isEditing: Bool = false) {
        automatic = inlinePixels >= Self.minimumPixels
        isLocked = isEditing
    }

    mutating func resolve(pixels: CGFloat) {
        guard !isLocked else { return }
        automatic = pixels >= Self.minimumPixels
    }

    func expanded(manualEnabled: Bool) -> Bool {
        if manualEnabled, let manual { return manual }
        return automatic
    }
}
