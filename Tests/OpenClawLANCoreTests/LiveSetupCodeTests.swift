import XCTest
@testable import OpenClawLANCore

/// Verifies that a setup code pairs a device against a live Gateway.
///
/// This is the flow a phone uses: paste the code, connect, and the Gateway pairs the
/// device using the bootstrap token the code carries.
///
/// Setup codes are single use, so this test needs a FRESH code for every run. Point
/// `OPENCLAW_GATEWAY_TEST_SETUP_CODE_FILE` at a file holding a freshly generated
/// code, for example:
///
///   openclaw qr --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["setupCode"])' \
///     > /tmp/openclaw-setup-code.txt
///   OPENCLAW_GATEWAY_TEST_SETUP_CODE_FILE=/tmp/openclaw-setup-code.txt swift test --filter LiveSetupCodeTests
///
/// Skipped unless `OPENCLAW_GATEWAY_TEST_URL` is set.
final class LiveSetupCodeTests: XCTestCase {
    func testSetupCodePairsAgainstLiveGateway() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_URL"] != nil,
            "Set OPENCLAW_GATEWAY_TEST_URL to run the live setup-code test."
        )

        // A fresh setup code, read from the environment or the file on the host.
        let codeString: String
        if let fromEnv = ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_SETUP_CODE"] {
            codeString = fromEnv
        } else {
            let path = ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_SETUP_CODE_FILE"]
                ?? "/tmp/openclaw-setup-code.txt"
            codeString = try String(contentsOfFile: path, encoding: .utf8)
        }

        let code = try XCTUnwrap(SetupCode(string: codeString), "setup code should decode")
        XCTAssertFalse(code.isExpired(), "setup code should not be expired")

        // The endpoint carries the bootstrap token AND the TLS pin, so no manual
        // trust step is needed.
        let endpoint = code.endpoint
        XCTAssertNotNil(endpoint.tlsPin)
        XCTAssertEqual(endpoint.bootstrapToken, code.bootstrapToken)

        let store = FileCredentialStore()
        let client = GatewayClient(
            endpoint: endpoint,
            client: ClientDescriptor(
                version: "0.1.0-test",
                platform: "linux",
                deviceFamily: "test"
            ),
            store: store
        )

        let hello = try await client.connect()
        XCTAssertEqual(hello.protocolVersion, 4)
        XCTAssertEqual(hello.role, "operator")
        XCTAssertNotNil(hello.deviceToken, "pairing should yield a device token")
        await client.disconnect()
    }
}
