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
        case .checking: "Checking…"
        case .available: "Account available"
        case .noAccount: "Signed out"
        case .restricted: "Restricted"
        case .temporarilyUnavailable: "Unavailable"
        case .unknown: "Unknown"
        case .disabled: "Local only"
        }
    }

    var explanation: String {
        switch self {
        case .checking: "Checking whether this device can access iCloud."
        case .available: "Your journal is set up to sync across devices that use the same Apple Account."
        case .noAccount: "Sign in to your Apple Account in Settings to use iCloud."
        case .restricted: "This device restricts access to iCloud."
        case .temporarilyUnavailable: "iCloud is temporarily unavailable. Try again later."
        case .unknown: "iCloud couldn’t confirm account access. Try again later."
        case .disabled: "This session keeps changes in memory until the app quits."
        }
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

    @discardableResult
    mutating func finish(_ id: UUID, with availability: ICloudAccountAvailability) -> Bool {
        guard currentRequest == id else { return false }
        currentRequest = nil
        self.availability = availability
        return true
    }

    mutating func invalidate(_ availability: ICloudAccountAvailability = .unknown) {
        currentRequest = nil
        self.availability = availability
    }
}
