// OpenFoodJournal — Reversible native menu comparison (Preview/Debug only).
import SwiftUI

enum AssistantComposerMenuExperiment: String, CaseIterable, Identifiable {
    case custom
    case nativeMenu
    case sourceBeforeGlass
    case sourceAfterGlass

    static let storageKey = "assistant.preview.composerMenuExperiment"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .custom: "Current custom morph"
        case .nativeMenu: "System Menu"
        case .sourceBeforeGlass: "Matched source → glass"
        case .sourceAfterGlass: "Glass → matched source"
        }
    }

    static func resolved(
        stored: String,
        environment: OFJBuildEnvironment = .current,
        supportsMatchedSourceExperiment: Bool = currentRuntimeSupportsMatchedSource
    ) -> Self {
        guard environment != .release else { return .custom }
        var selection = Self(rawValue: stored) ?? .custom
        #if DEBUG
        let process = ProcessInfo.processInfo.environment
        if process["OFJ_UI_TEST_MODE"] == "1",
           let variant = process["OFJ_COMPOSER_MENU_EXPERIMENT"],
           let fixtureSelection = Self(rawValue: variant) {
            selection = fixtureSelection
        }
        #endif
        switch selection {
        case .sourceBeforeGlass, .sourceAfterGlass:
            // The modifier APIs themselves exist earlier, but this is an
            // iOS 27 runtime-animation hypothesis. On iOS 26 preserve the
            // reviewed custom implementation, not an unverified popover.
            return supportsMatchedSourceExperiment ? selection : .custom
        case .custom, .nativeMenu:
            return selection
        }
    }

    private static var currentRuntimeSupportsMatchedSource: Bool {
        if #available(iOS 27, *) { return true }
        return false
    }
}
