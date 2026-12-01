import CloudKit
import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct ICloudSyncStatusTests {
    @Test func publicAccountStatusesUseAccountLabels() {
        let cases: [(CKAccountStatus, ICloudAccountAvailability, String)] = [
            (.available, .available, "Account available"),
            (.noAccount, .noAccount, "Signed out"),
            (.restricted, .restricted, "Restricted"),
            (.temporarilyUnavailable, .temporarilyUnavailable, "Unavailable"),
            (.couldNotDetermine, .unknown, "Unknown")
        ]
        for (status, expected, title) in cases {
            let availability = ICloudAccountAvailability(accountStatus: status)
            #expect(availability == expected)
            #expect(availability.title == title)
        }
    }

    @Test func localStoreNeverStartsAccountCheck() {
        var state = ICloudAccountCheck()
        let accountRequest = state.begin(store: .localOnly)
        #expect(accountRequest == nil)
        #expect(state.availability == .disabled)
        #expect(state.availability.title == "Local only")
    }

    @Test func overlappingChecksIgnoreOlderCallbacksAndInvalidation() throws {
        var state = ICloudAccountCheck()
        let firstRequest = state.begin(store: .privateCloud("fixture-a"))
        let first = try #require(firstRequest)
        #expect(state.availability == .checking)
        let secondRequest = state.begin(store: .privateCloud("fixture-b"))
        let second = try #require(secondRequest)
        let acceptedOldRequest = state.finish(first, with: .available)
        #expect(!acceptedOldRequest)
        #expect(state.availability == .checking)
        let acceptedCurrentRequest = state.finish(second, with: .temporarilyUnavailable)
        #expect(acceptedCurrentRequest)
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
