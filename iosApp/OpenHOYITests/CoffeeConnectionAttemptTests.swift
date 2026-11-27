import XCTest
@testable import OpenHOYI

final class CoffeeConnectionAttemptTests: XCTestCase {
    func testSelectingSecondDeviceUsesItsOwnIdentityAndSavedCredential() {
        let credentials = ["first-machine": "123456", "selected-machine": "654321"]
        var requestedIds: [String] = []
        let attempt = CoffeeConnectionAttempt.prepare(id: "selected-machine", name: "Selected", draft: nil) {
            requestedIds.append($0)
            return credentials[$0]
        }
        XCTAssertEqual(requestedIds, ["selected-machine"])
        XCTAssertEqual(attempt?.id, "selected-machine")
        XCTAssertEqual(attempt?.name, "Selected")
        XCTAssertEqual(attempt?.password, "654321")
    }

    func testNewDeviceDoesNotBorrowAnotherMachinesPasswordOrAssumeDefault() {
        let saved = ["old-machine": "123456"]
        XCTAssertNil(CoffeeConnectionAttempt.prepare(id: "new-machine", name: nil, draft: nil) { saved[$0] })
    }

    func testExplicitPasswordIsFrozenForThisAttempt() {
        var field = "654321"
        let attempt = CoffeeConnectionAttempt.prepare(id: "machine", name: nil, draft: field) { _ in "123456" }
        field = "111111"
        XCTAssertEqual(attempt?.password, "654321")
        XCTAssertEqual(field, "111111")
    }

    func testInvalidManualInputDoesNotFallBackToAStoredPassword() {
        for invalid in ["", "12345", "1234567", "１２３４５６", "١٢٣٤٥٦", "12345a"] {
            XCTAssertNil(CoffeeConnectionAttempt.prepare(id: "machine", name: nil, draft: invalid) { _ in "123456" })
        }
    }

    func testRememberedReconnectNeedsNoRepeatedManualInput() {
        let attempt = CoffeeConnectionAttempt.prepare(id: "machine", name: nil, draft: nil) { _ in "123456" }
        XCTAssertEqual(attempt?.password, "123456")
    }
}
