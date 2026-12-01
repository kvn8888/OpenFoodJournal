// Read-only account availability, scoped to the actual store selected by MacrosApp.
// Attribution of SwiftData transfer-event notifications to this active store has not been verified.
// Account availability is NOT evidence that any particular record has synced.
import CloudKit
import Foundation
import SwiftUI

enum ICloudSyncStore: Hashable {
    case localOnly
    case privateCloud(String)
}

extension EnvironmentValues {
    @Entry var iCloudSyncStore: ICloudSyncStore = .localOnly
}

enum ICloudAccountAvailability: Equatable {
    case checking, available, noAccount, restricted, temporarilyUnavailable, unknown, disabled

    init(accountStatus: CKAccountStatus) {
        switch accountStatus {
        case .available: self = .available
        case .noAccount: self = .noAccount
        case .restricted: self = .restricted
        case .temporarilyUnavailable: self = .temporarilyUnavailable
        case .couldNotDetermine: self = .unknown
        @unknown default: self = .unknown
        }
    }

    var title: String {
        switch self {
        case .checking: "Checking iCloud…"
        case .available: "iCloud available"
        case .noAccount: "Sign in to iCloud"
        case .restricted: "iCloud restricted"
        case .temporarilyUnavailable: "Temporarily unavailable"
        case .unknown: "Availability unknown"
        case .disabled: "Local store only"
        }
    }

    var explanation: String {
        switch self {
        case .checking: "Checking account availability."
        case .available: "This store is configured for automatic private iCloud sync."
        case .noAccount: "Check your Apple Account and iCloud settings on this device."
        case .restricted: "Check whether iCloud access is restricted in device settings."
        case .temporarilyUnavailable: "iCloud is temporarily unavailable. Check your connection or try again later."
        case .unknown: "Could not determine iCloud account availability. Check again later."
        case .disabled: "This app session uses an in-memory store, without iCloud sync or durable persistence."
        }
    }

    var transferStatus: String {
        self == .disabled ? "Not enabled for this store" : "Transfer status unavailable"
    }
}

/// Only current requests may update status, including after account changes.
/// No status or timestamps are persisted in user settings/backups.
struct ICloudAccountCheck {
    private(set) var availability: ICloudAccountAvailability = .disabled
    private var currentRequest: UUID?

    mutating func begin(store: ICloudSyncStore) -> UUID? {
        guard case .privateCloud = store else {
            invalidate(.disabled)
            return nil
        }
        let id = UUID()
        currentRequest = id
        availability = .checking
        return id
    }

    mutating func finish(_ id: UUID, with availability: ICloudAccountAvailability) {
        guard currentRequest == id else { return }
        currentRequest = nil
        self.availability = availability
    }

    mutating func invalidate(_ availability: ICloudAccountAvailability = .unknown) {
        currentRequest = nil
        self.availability = availability
    }
}
