#if PREVIEW
import CloudKit
import Combine
import CoreData
import Dispatch
import Foundation
import Observation
import SwiftData
import SwiftUI

extension EnvironmentValues {
    @Entry var previewICloudEventProbe: PreviewICloudEventProbe? = nil
}

/// Only the signed Preview lane instantiates this passive app-lifetime observer.
@MainActor @Observable
final class PreviewICloudEventProbe {
    private(set) var evidence = PreviewICloudEventEvidence()
    private var check = ICloudAccountCheck()
    private(set) var attribution: PreviewICloudEventEvidence.Attribution = .senderAtStoreURL
    @ObservationIgnored private let configuration: ModelConfiguration
    @ObservationIgnored private var subscriptions = Set<AnyCancellable>()
    @ObservationIgnored private var accountRequest: Task<Void, Never>?

    var account: ICloudAccountAvailability { check.availability }

    init?(configuration: ModelConfiguration, store: ICloudSyncStore) {
        guard !configuration.isStoredInMemoryOnly,
              store == .privateCloud(OFJBuildEnvironment.preview.cloudKitContainerIdentifier) else { return nil }
        self.configuration = configuration

        // Subscribe before ModelContainer initialization. Delivery on the main queue runs
        // after attach(), including events posted while SwiftData opens the store.
        NotificationCenter.default.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.observe($0) }
            .store(in: &subscriptions)
        NotificationCenter.default.publisher(for: .CKAccountChanged)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.evidence = PreviewICloudEventEvidence()
                self.refreshAccount()
            }
            .store(in: &subscriptions)
    }

    func attach(to container: ModelContainer) {
        if #available(iOS 27.0, *),
           let identifier = container.storeIdentifier(forConfigurationNamed: configuration.name),
           !identifier.isEmpty {
            attribution = .swiftData(identifier)
        }
        refreshAccount()
    }

    func refreshAccount() {
        if account != .available && account != .checking && account != .disabled {
            evidence = PreviewICloudEventEvidence()
        }
        let containerID = OFJBuildEnvironment.preview.cloudKitContainerIdentifier
        guard let request = check.begin(store: .privateCloud(containerID)) else { return }
        accountRequest?.cancel()
        accountRequest = Task {
            let timeout = Task {
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                finishAccount(request, availability: .unknown)
            }
            defer { timeout.cancel() }
            let status = try? await CKContainer(identifier: containerID).accountStatus()
            guard !Task.isCancelled else { return }
            let availability = status.map { ICloudAccountAvailability(accountStatus: $0) } ?? .unknown
            finishAccount(request, availability: availability)
        }
    }

    private func finishAccount(_ request: UUID, availability: ICloudAccountAvailability) {
        if check.finish(request, with: availability), availability != .available {
            evidence = PreviewICloudEventEvidence()
        }
    }

    private func observe(_ notification: Notification) {
        guard account == .checking || account == .available,
              let event = notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                as? NSPersistentCloudKitContainer.Event else { return }

        let match = attribution.match(eventStore: event.storeIdentifier) {
            // On 26.x (or without a SwiftData identifier), a notification qualifies only
            // if its actual sender owns a store at this configuration's exact file URL.
            guard let sender = notification.object as? NSPersistentCloudKitContainer else { return nil }
            let coordinator = sender.persistentStoreCoordinator
            let storeURL = configuration.url
            return coordinator.performAndWait {
                coordinator.persistentStore(for: storeURL)?.identifier
            }
        }
        evidence.record(match: match, type: event.type, started: event.startDate,
                        ended: event.endDate, succeeded: event.succeeded)
    }
}
#endif
