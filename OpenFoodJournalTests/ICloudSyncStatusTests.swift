import CloudKit
import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct ICloudSyncStatusTests {
    @Test func publicAccountStatusesNeverClaimTransfers() {
        let cases: [(CKAccountStatus, ICloudAccountAvailability)] = [
            (.available, .available), (.noAccount, .noAccount),
            (.restricted, .restricted), (.temporarilyUnavailable, .temporarilyUnavailable),
            (.couldNotDetermine, .unknown)
        ]
        for (status, expected) in cases {
            let availability = ICloudAccountAvailability(accountStatus: status)
            #expect(availability == expected)
            #expect(availability.transferStatus == "Transfer status unavailable")
        }
        #expect(ICloudAccountAvailability.available.title == "iCloud available")
    }

    @Test func localStoreNeverStartsAccountCheck() {
        var state = ICloudAccountCheck()
        #expect(state.begin(store: .localOnly) == nil)
        #expect(state.availability == .disabled)
        #expect(state.availability.transferStatus == "Not enabled for this store")
    }

    @Test func overlappingChecksIgnoreOlderCallbacksAndInvalidation() throws {
        var state = ICloudAccountCheck()
        let first = try #require(state.begin(store: .privateCloud("fixture-a")))
        #expect(state.availability == .checking)
        let second = try #require(state.begin(store: .privateCloud("fixture-b")))
        state.finish(first, with: .available)
        #expect(state.availability == .checking)
        state.finish(second, with: .temporarilyUnavailable)
        #expect(state.availability == .temporarilyUnavailable)
        let third = try #require(state.begin(store: .privateCloud("fixture-b")))
        state.invalidate()
        state.finish(third, with: .available)
        #expect(state.availability == .unknown)
        let fourth = try #require(state.begin(store: .privateCloud("fixture-b")))
        _ = state.begin(store: .localOnly)
        state.finish(fourth, with: .available)
        #expect(state.availability == .disabled)
    }

    @Test func timedOutRequestCannotLaterClaimAvailability() throws {
        var state = ICloudAccountCheck()
        let id = try #require(state.begin(store: .privateCloud("fixture")))
        state.finish(id, with: .unknown)
        state.finish(id, with: .available)
        #expect(state.availability == .unknown)
    }
}
