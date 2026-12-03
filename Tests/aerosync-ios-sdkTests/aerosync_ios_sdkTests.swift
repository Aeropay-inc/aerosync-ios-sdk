import XCTest
@testable import aerosync_ios_sdk

final class AerosyncSuccessPayloadTests: XCTestCase {
    private let single = """
    {"type":"pageSuccess","payload":{"connectionId":"conn-1","clientName":"Aeropay","aeroPassUserUuid":"uuid-1"%@}}
    """
    private let multi = """
    {"type":"pageSuccess","payload":{"accounts":[{"connectionId":"conn-1","accountType":"checking","accountNumberDisplay":"••••1234"},{"connectionId":"conn-2","accountType":"savings","accountNumberDisplay":"••••5678"}],"clientName":"Aeropay","aeroPassUserUuid":"uuid-1"%@}}
    """

    private func json(_ template: String, extra: String = "") -> String {
        String(format: template, extra)
    }

    func testSingleAccountWithoutMatchIndicatorStillParses() throws {
        guard case .singleAccount(let payload) = AerosyncSuccessPayload.parse(from: json(single)) else {
            return XCTFail("expected singleAccount")
        }
        XCTAssertEqual(payload.connectionId, "conn-1")
        XCTAssertEqual(payload.clientName, "Aeropay")
        XCTAssertEqual(payload.aeroPassUserUuid, "uuid-1")
        XCTAssertNil(payload.matchIndicator)
    }

    func testSingleAccountWithEachKnownMatchIndicator() {
        let cases: [(String, AerosyncMatchIndicator)] = [
            ("MATCH", .match), ("REVIEW", .review), ("NOT_APPLICABLE", .notApplicable),
        ]
        for (raw, expected) in cases {
            let result = AerosyncSuccessPayload.parse(from: json(single, extra: ",\"matchIndicator\":\"\(raw)\""))
            guard case .singleAccount(let payload) = result else {
                return XCTFail("expected singleAccount for \(raw)")
            }
            XCTAssertEqual(payload.matchIndicator, expected)
            XCTAssertEqual(result?.matchIndicator, expected)
            XCTAssertEqual(expected.rawValue, raw)
        }
    }

    func testMultiAccountWithoutMatchIndicatorStillParses() {
        let result = AerosyncSuccessPayload.parse(from: json(multi))
        guard case .multiAccount(let payload) = result else {
            return XCTFail("expected multiAccount")
        }
        XCTAssertEqual(payload.accounts.count, 2)
        XCTAssertEqual(payload.accounts.map(\.connectionId), ["conn-1", "conn-2"])
        XCTAssertTrue(payload.accounts.allSatisfy { $0.matchIndicator == nil })
        XCTAssertNil(result?.matchIndicator)
    }

    func testMultiAccountPerAccountMatchIndicator() {
        let message = #"""
        {"type":"pageSuccess","payload":{"accounts":[
          {"connectionId":"c-1","accountType":"CHECKING","accountNumberDisplay":"1001","matchIndicator":"MATCH"},
          {"connectionId":"c-2","accountType":"SAVINGS","accountNumberDisplay":"1002","matchIndicator":"REVIEW"},
          {"connectionId":"c-3","accountType":"CHECKING","accountNumberDisplay":"1003","matchIndicator":"NOT_APPLICABLE"},
          {"connectionId":"c-4","accountType":"CHECKING","accountNumberDisplay":"1004","matchIndicator":"SOMETHING_NEW"},
          {"connectionId":"c-5","accountType":"SAVINGS","accountNumberDisplay":"1005"}
        ],"clientName":"Aeropay","aeroPassUserUuid":"uuid-1"}}
        """#
        let result = AerosyncSuccessPayload.parse(from: message)
        guard case .multiAccount(let payload) = result else {
            return XCTFail("expected multiAccount")
        }
        XCTAssertEqual(payload.accounts.map(\.matchIndicator),
                       [.match, .review, .notApplicable, .unknown("SOMETHING_NEW"), nil])
        XCTAssertEqual(payload.accounts[3].matchIndicator?.rawValue, "SOMETHING_NEW")
        // No whole-link value in multi-account: the accessor is nil.
        XCTAssertNil(result?.matchIndicator)
    }

    func testMultiAccountTargetPayloadHasNoTopLevelMatchIndicator() {
        let message = #"{"type":"pageSuccess","payload":{"accounts":[{"connectionId":"conn-1","accountType":"CHECKING","accountNumberDisplay":"1006","matchIndicator":"REVIEW"}],"clientName":"Aeropay","aeroPassUserUuid":"uuid-1"}}"#
        let result = AerosyncSuccessPayload.parse(from: message)
        guard case .multiAccount(let payload) = result else {
            return XCTFail("expected multiAccount")
        }
        XCTAssertEqual(payload.accounts.count, 1)
        XCTAssertEqual(payload.accounts[0].accountType, "CHECKING")
        XCTAssertEqual(payload.accounts[0].accountNumberDisplay, "1006")
        XCTAssertEqual(payload.accounts[0].matchIndicator, .review)
        XCTAssertEqual(result?.clientName, "Aeropay")
        XCTAssertNil(result?.matchIndicator)
    }

    func testMultiAccountIgnoresStrayTopLevelMatchIndicator() {
        let result = AerosyncSuccessPayload.parse(from: json(multi, extra: ",\"matchIndicator\":\"REVIEW\""))
        guard case .multiAccount(let payload) = result else {
            return XCTFail("expected multiAccount")
        }
        XCTAssertTrue(payload.accounts.allSatisfy { $0.matchIndicator == nil })
        XCTAssertNil(result?.matchIndicator)
    }

    func testPerAccountNullAndNonStringMatchIndicatorDoNotBreakParsing() {
        let message = #"{"accounts":[{"connectionId":"c-1","accountType":"CHECKING","accountNumberDisplay":"1001","matchIndicator":null},{"connectionId":"c-2","accountType":"SAVINGS","accountNumberDisplay":"1002","matchIndicator":42}],"clientName":"Aeropay","aeroPassUserUuid":"uuid-1"}"#
        guard case .multiAccount(let payload) = AerosyncSuccessPayload.parse(from: message) else {
            return XCTFail("expected multiAccount")
        }
        XCTAssertNil(payload.accounts[0].matchIndicator)
        XCTAssertEqual(payload.accounts[1].matchIndicator, .unknown(""))
    }

    func testUnknownMatchIndicatorDoesNotBreakParsing() {
        let result = AerosyncSuccessPayload.parse(from: json(single, extra: ",\"matchIndicator\":\"SOMETHING_NEW\""))
        XCTAssertEqual(result?.matchIndicator, .unknown("SOMETHING_NEW"))
        XCTAssertEqual(result?.matchIndicator?.rawValue, "SOMETHING_NEW")
    }

    func testNonStringMatchIndicatorDoesNotBreakParsing() {
        let result = AerosyncSuccessPayload.parse(from: json(single, extra: ",\"matchIndicator\":42"))
        guard case .singleAccount = result else {
            return XCTFail("expected singleAccount")
        }
        XCTAssertEqual(result?.matchIndicator, .unknown(""))
    }

    func testNullMatchIndicatorIsNil() {
        let result = AerosyncSuccessPayload.parse(from: json(single, extra: ",\"matchIndicator\":null"))
        XCTAssertNotNil(result)
        XCTAssertNil(result?.matchIndicator)
    }

    func testUnwrappedPayloadWithMatchIndicator() {
        let bare = #"{"connectionId":"conn-1","clientName":"Aeropay","aeroPassUserUuid":"uuid-1","matchIndicator":"MATCH"}"#
        XCTAssertEqual(AerosyncSuccessPayload.parse(from: bare)?.matchIndicator, .match)
    }

    func testInvalidJsonReturnsNil() {
        XCTAssertNil(AerosyncSuccessPayload.parse(from: "not json"))
    }
}

final class AerosyncWidgetErrorTests: XCTestCase {
    private let nameMismatch = #"{"type":"widgetError","payload":"Type: NAME_MISMATCH | Code: AC-166 | Message: For your security, you can only link a bank account that is in your name."}"#

    func testNameMismatchEnvelopeFromWebView() throws {
        let error = try XCTUnwrap(AerosyncWidgetError.parse(from: nameMismatch))
        XCTAssertEqual(error.type, "NAME_MISMATCH")
        XCTAssertEqual(error.code, "AC-166")
        XCTAssertEqual(error.message, "For your security, you can only link a bank account that is in your name.")
        XCTAssertTrue(error.isNameMismatch)
        XCTAssertTrue(error.raw.hasPrefix("Type: NAME_MISMATCH"))
    }

    func testBareErrorString() throws {
        let error = try XCTUnwrap(AerosyncWidgetError.parse(from: "Type: SERVER_ERROR | Code: AC-100 | Message: Something went wrong"))
        XCTAssertEqual(error.type, "SERVER_ERROR")
        XCTAssertEqual(error.code, "AC-100")
        XCTAssertEqual(error.message, "Something went wrong")
        XCTAssertFalse(error.isNameMismatch)
    }

    func testDictionaryBody() throws {
        let body: [String: Any] = ["type": "widgetError", "payload": "Type: NAME_MISMATCH | Code: AC-166 | Message: x"]
        XCTAssertTrue(try XCTUnwrap(AerosyncWidgetError.parse(from: body)).isNameMismatch)
    }

    func testCodeAloneMarksNameMismatch() throws {
        let error = try XCTUnwrap(AerosyncWidgetError.parse(from: "Code: AC-166 | Message: x"))
        XCTAssertNil(error.type)
        XCTAssertTrue(error.isNameMismatch)
    }

    func testMessageContainingSeparatorIsKeptWhole() throws {
        let error = try XCTUnwrap(AerosyncWidgetError.parse(from: "Type: SERVER_ERROR | Code: AC-1 | Message: a | b"))
        XCTAssertEqual(error.message, "a | b")
    }

    func testGenericErrorWithoutTypeOrCode() throws {
        let error = try XCTUnwrap(AerosyncWidgetError.parse(from: #"{"type":"widgetError","payload":"Error | Message: boom"}"#))
        XCTAssertNil(error.type)
        XCTAssertNil(error.code)
        XCTAssertEqual(error.message, "boom")
        XCTAssertEqual(error.raw, "Error | Message: boom")
    }

    func testUnparseableBodiesReturnNil() {
        XCTAssertNil(AerosyncWidgetError.parse(from: 42))
        XCTAssertNil(AerosyncWidgetError.parse(from: ""))
        XCTAssertNil(AerosyncWidgetError.parse(from: ["payload": 1]))
    }
}
