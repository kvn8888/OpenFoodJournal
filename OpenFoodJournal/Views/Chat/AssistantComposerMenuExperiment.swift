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

    static func resolved(stored: String, environment: OFJBuildEnvironment = .current) -> Self {
        guard environment != .release else { return .custom }
        #if DEBUG
        let process = ProcessInfo.processInfo.environment
        if process["OFJ_UI_TEST_MODE"] == "1",
           let variant = process["OFJ_COMPOSER_MENU_EXPERIMENT"],
           let selection = Self(rawValue: variant) {
            return selection
        }
        #endif
        return Self(rawValue: stored) ?? .custom
    }
}
