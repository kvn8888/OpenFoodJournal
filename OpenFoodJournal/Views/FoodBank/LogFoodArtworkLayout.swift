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
    /// Clear space between the whole illustration and the nutrition card.
    static let cardClearance: CGFloat = 22
    /// Food name to the top of the sheet: the system grabber plus breathing room.
    static let titleTop: CGFloat = 36

    /// Where the header starts, relative to the navigation bar's safe area.
    /// Logging has no bar buttons, so its header moves up under the grabber.
    /// With a close button on screen the header stays below the bar.
    static func headerTop(safeAreaTop: CGFloat, showsBarButtons: Bool) -> CGFloat {
        guard !showsBarButtons, safeAreaTop > titleTop else { return OFJSpace.s12 }
        return titleTop - safeAreaTop
    }

    /// Lines the stepper's center up with the middle of the illustration.
    static func stepperTop(stepperHeight: CGFloat) -> CGFloat {
        max(0, (expandedSide - stepperHeight) / 2)
    }

    static let manualResizeKey = "appearance.tapToResizeFoodArtwork"

    var expanded = true
}
