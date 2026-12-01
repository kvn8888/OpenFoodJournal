#if DEBUG || PREVIEW
import CoreData
import Foundation

/// Reduced notification metadata for one account/store generation. Debug builds this for unit tests.
struct PreviewICloudEventEvidence {
    enum Match: Equatable { case activeStore, differentStore, unattributed }

    enum Attribution {
        case swiftData(String)
        case senderAtStoreURL

        func match(eventStore: String, senderStoreAtURL: () -> String?) -> Match {
            let expected: String?
            switch self {
            case .swiftData(let identifier): expected = identifier
            case .senderAtStoreURL: expected = senderStoreAtURL()
            }
            guard let expected, !expected.isEmpty, !eventStore.isEmpty else { return .unattributed }
            return expected == eventStore ? .activeStore : .differentStore
        }
    }

    let generationStart: Date
    private(set) var setups = 0
    private(set) var imports = 0
    private(set) var exports = 0
    private(set) var differentStore = 0
    private(set) var unattributed = 0
    private(set) var failures = 0
    private(set) var lastImport: Date?
    private(set) var lastExport: Date?

    init(startingAt date: Date = .now) {
        generationStart = date
    }

    mutating func record(match: Match, type: NSPersistentCloudKitContainer.EventType,
                         started: Date, ended: Date?, succeeded: Bool) {
        guard started >= generationStart else { return }
        switch match {
        case .differentStore:
            differentStore += 1
            return
        case .unattributed:
            unattributed += 1
            return
        case .activeStore:
            break
        }
        switch type {
        case .setup: setups += 1
        case .import: imports += 1
        case .export: exports += 1
        @unknown default: return
        }
        guard let ended, ended >= started else { return }
        guard succeeded else {
            failures += 1
            return
        }
        switch type {
        case .import: lastImport = max(lastImport ?? ended, ended)
        case .export: lastExport = max(lastExport ?? ended, ended)
        default: break
        }
    }
}
#endif
