import Foundation
import Testing
@testable import OpenFoodJournal

@MainActor
struct OFFLabelUploadTests {
    let barcode = "3017624010701"

    @Test func photoRequestUsesSeparateHostsAndMatchingMultipartNames() throws {
        for staging in [true, false] {
            let request = try OFFLabelUpload.request(code: barcode, jpeg: Data("photo".utf8),
                                                      username: "tester", password: "test-form-value", staging: staging)
            #expect(request.url?.host == (staging ? "world.openfoodfacts.net" : "world.openfoodfacts.org"))
            #expect(request.httpMethod == "POST")
            #expect((request.value(forHTTPHeaderField: "Authorization") != nil) == staging)
            let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
            for key in ["code", "user_id", "password", "imagefield", "imgupload_nutrition"] {
                #expect(body.contains("name=\"\(key)\""))
            }
        }
    }

    @Test func onlyConfirmedReceiptsForTheScannedProductCount() throws {
        func receipt(_ status: String, _ id: Int, _ code: String) throws -> Data {
            try JSONSerialization.data(withJSONObject: ["status": status, "imgid": id, "code": code])
        }
        let good = try receipt("status ok", 12, barcode)
        try OFFLabelUpload.confirm(good, status: 200, code: barcode)
        for bad in [try receipt("status not ok", 12, barcode), try receipt("status ok", 0, barcode),
                    try receipt("status ok", 12, "00000000"), Data("{}".utf8)] {
            #expect(throws: OFFLabelUpload.Failure.self) { try OFFLabelUpload.confirm(bad, status: 200, code: barcode) }
        }
        #expect(throws: OFFLabelUpload.Failure.self) { try OFFLabelUpload.confirm(good, status: 403, code: barcode) }
        #expect(OFFLabelUpload.isGTIN(barcode))
        #expect(!OFFLabelUpload.isGTIN("3017624010702"))
        #expect(!OFFLabelUpload.isGTIN("00000000"))
    }
}
