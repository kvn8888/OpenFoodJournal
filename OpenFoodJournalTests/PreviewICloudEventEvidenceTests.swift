#if DEBUG || PREVIEW
import CoreData
import Foundation
import SwiftData
import Testing
@testable import OpenFoodJournal

@MainActor
struct PreviewICloudEventEvidenceTests {
    @Test func storeAttributionRequiresAnExactPublicIdentifier() {
        let direct = PreviewICloudEventEvidence.Attribution.swiftData("journal")
        #expect(direct.match(eventStore: "journal") { nil } == .activeStore)
        #expect(direct.match(eventStore: "other") { "other" } == .differentStore)
        let sender = PreviewICloudEventEvidence.Attribution.senderAtStoreURL
        #expect(sender.match(eventStore: "journal") { "journal" } == .activeStore)
        #expect(sender.match(eventStore: "other") { "journal" } == .differentStore)
        #expect(sender.match(eventStore: "journal") { nil } == .unattributed)
        #expect(sender.match(eventStore: "") { "" } == .unattributed)
    }

    @Test func onlyMatchedCompletedSuccessfulTransfersSupplyTimes() {
        let start = Date.now
        let first = start.addingTimeInterval(1)
        let latest = start.addingTimeInterval(2)
        var evidence = PreviewICloudEventEvidence(startingAt: start)
        evidence.record(match: .activeStore, type: .setup, started: start, ended: latest, succeeded: true)
        evidence.record(match: .differentStore, type: .import, started: start, ended: latest, succeeded: true)
        evidence.record(match: .unattributed, type: .export, started: start, ended: latest, succeeded: true)
        evidence.record(match: .activeStore, type: .export, started: start, ended: nil, succeeded: false)
        evidence.record(match: .activeStore, type: .import, started: start, ended: first, succeeded: false)
        #expect(evidence.setups == 1)
        #expect(evidence.differentStore == 1 && evidence.unattributed == 1)
        #expect(evidence.failures == 1)
        #expect(evidence.lastImport == nil && evidence.lastExport == nil)

        evidence.record(match: .activeStore, type: .import, started: start, ended: latest, succeeded: true)
        evidence.record(match: .activeStore, type: .import, started: start, ended: first, succeeded: true)
        evidence.record(match: .activeStore, type: .export, started: start, ended: first, succeeded: true)
        #expect(evidence.lastImport == latest && evidence.lastExport == first)
    }

    @Test func accountChangeDiscardsDelayedCompletionsFromPreviousGeneration() {
        let previous = Date.now
        let changed = previous.addingTimeInterval(2)
        var evidence = PreviewICloudEventEvidence(startingAt: changed)
        evidence.record(match: .activeStore, type: .import, started: previous,
                        ended: changed.addingTimeInterval(1), succeeded: true)
        #expect(evidence.imports == 0 && evidence.lastImport == nil)
    }

    /// Tests the public identity bridge on disk with an empty, CloudKit-disabled temp store.
    /// This does not emit a CloudKit event or establish actual Preview transfer behavior.
    @Test func swiftDataIdentifierMatchesUnderlyingSQLiteStoreUUID() throws {
        guard #available(iOS 27.0, *) else { return }
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "journal.store")
        let config = ModelConfiguration(url: url, cloudKitDatabase: .none)
        let container = try ModelContainer(for: GeminiCostAccumulator.self, configurations: config)
        let identifier = try #require(container.storeIdentifier(forConfigurationNamed: config.name))
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            type: .sqlite, at: url, options: [NSReadOnlyPersistentStoreOption: true]
        )
        let uuid = try #require(metadata[NSStoreUUIDKey] as? String)
        #expect(!identifier.isEmpty && identifier == uuid)
    }
}
#endif
