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
        let accountRequest = state.begin(store: .localOnly)
        #expect(accountRequest == nil)
        #expect(state.availability == .disabled)
        #expect(state.availability.transferStatus == "Not enabled for this store")
    }

    @Test func overlappingChecksIgnoreOlderCallbacksAndInvalidation() throws {
        var state = ICloudAccountCheck()
        let firstRequest = state.begin(store: .privateCloud("fixture-a"))
        let first = try #require(firstRequest)
        #expect(state.availability == .checking)
        let secondRequest = state.begin(store: .privateCloud("fixture-b"))
        let second = try #require(secondRequest)
        state.finish(first, with: .available)
        #expect(state.availability == .checking)
        state.finish(second, with: .temporarilyUnavailable)
        #expect(state.availability == .temporarilyUnavailable)
        let thirdRequest = state.begin(store: .privateCloud("fixture-b"))
        let third = try #require(thirdRequest)
        state.invalidate()
        state.finish(third, with: .available)
        #expect(state.availability == .unknown)
        let fourthRequest = state.begin(store: .privateCloud("fixture-b"))
        let fourth = try #require(fourthRequest)
        _ = state.begin(store: .localOnly)
        state.finish(fourth, with: .available)
        #expect(state.availability == .disabled)
    }

    @Test func timedOutRequestCannotLaterClaimAvailability() throws {
        var state = ICloudAccountCheck()
        let idRequest = state.begin(store: .privateCloud("fixture"))
        let id = try #require(idRequest)
        state.finish(id, with: .unknown)
        state.finish(id, with: .available)
        #expect(state.availability == .unknown)
    }
}
