import XCTest
@testable import OpenClawLANCore

/// Tests for decoding Gateway setup codes.
final class SetupCodeTests: XCTestCase {
    /// A real setup code shape, captured from `openclaw qr`.
    private let sample = "eyJ1cmwiOiJ3c3M6Ly8xMC4xLjMwLjExMDoxODc4OSIsImJvb3RzdHJhcFRva2VuIjoiUnZ5LVdITFNKanFzaWdObzNjSjFELTNzZmJBTm1xNW1PekNxY09SckFpayIsImV4cGlyZXNBdE1zIjoxNzk4Nzc3MjYxMDc3LCJ0bHNGaW5nZXJwcmludCI6IjIzZDkyOTdmZTNhNjA5OTczNTE0NTJkNTE3MTkzYTFjMWRlMGYyZDBiZTBkMGNmYzFlODk0OGMwYWQyYzg3ZWEifQ"

    func testDecodesARealSetupCode() throws {
        let code = try XCTUnwrap(SetupCode(string: sample))
        XCTAssertEqual(code.url.scheme, "wss")
        XCTAssertEqual(code.url.host, "10.1.30.110")
        XCTAssertEqual(code.url.port, 18789)
        XCTAssertFalse(code.bootstrapToken.isEmpty)
        XCTAssertGreaterThan(code.expiresAtMs, 0)
    }

    func testExtractsTheTLSFingerprint() throws {
        let code = try XCTUnwrap(SetupCode(string: sample))
        let fingerprint = try XCTUnwrap(code.tlsFingerprint)
        XCTAssertEqual(fingerprint.count, 64)
        XCTAssertFalse(fingerprint.contains(":"))
        // The fingerprint in the code must match the Gateway's real certificate.
        XCTAssertEqual(
            fingerprint.uppercased(),
            "23D9297FE3A60997351452D517193A1C1DE0F2D0BE0D0CFC1E8948C0AD2C87EA"
        )
    }

    func testBuildsAnEndpointWithThePin() throws {
        let code = try XCTUnwrap(SetupCode(string: sample))
        let endpoint = code.endpoint
        XCTAssertEqual(endpoint.host, "10.1.30.110")
        XCTAssertEqual(endpoint.port, 18789)
        XCTAssertTrue(endpoint.usesTLS)
        // The bootstrap token pairs the device; it is not the shared gateway secret.
        XCTAssertEqual(endpoint.bootstrapToken, code.bootstrapToken)
        XCTAssertNil(endpoint.sharedSecret)
        XCTAssertNotNil(endpoint.tlsPin)
    }

    func testRejectsGarbage() {
        XCTAssertNil(SetupCode(string: ""))
        XCTAssertNil(SetupCode(string: "not-base64!!"))
        XCTAssertNil(SetupCode(string: "aGVsbG8=")) // valid base64, not JSON
    }

    func testRejectsJSONWithoutRequiredFields() throws {
        let missingToken = Data(#"{"url":"wss://x:1/"}"#.utf8).base64EncodedString()
        XCTAssertNil(SetupCode(string: missingToken))

        let missingURL = Data(#"{"bootstrapToken":"abc"}"#.utf8).base64EncodedString()
        XCTAssertNil(SetupCode(string: missingURL))
    }

    func testExpiryDetection() throws {
        let expired = Data(
            #"{"url":"wss://10.0.0.1:18789","bootstrapToken":"t","expiresAtMs":1000}"#.utf8
        ).base64EncodedString()
        let code = try XCTUnwrap(SetupCode(string: expired))
        XCTAssertTrue(code.isExpired())

        let noExpiry = Data(
            #"{"url":"wss://10.0.0.1:18789","bootstrapToken":"t"}"#.utf8
        ).base64EncodedString()
        let code2 = try XCTUnwrap(SetupCode(string: noExpiry))
        XCTAssertFalse(code2.isExpired())
    }

    func testColonSeparatedFingerprintIsNormalised() throws {
        let json = """
        {"url":"wss://10.0.0.1:18789","bootstrapToken":"t",\
        "tlsFingerprint":"23:D9:29:7F:E3:A6:09:97:35:14:52:D5:17:19:3A:1C:1D:E0:F2:D0:BE:0D:0C:FC:1E:89:48:C0:AD:2C:87:EA"}
        """
        let code = try XCTUnwrap(SetupCode(string: Data(json.utf8).base64EncodedString()))
        XCTAssertEqual(
            try XCTUnwrap(code.tlsFingerprint),
            "23d9297fe3a60997351452d517193a1c1de0f2d0be0d0cfc1e8948c0ad2c87ea"
        )
    }
}
