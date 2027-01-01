import XCTest
import Crypto
@testable import OpenClawLANCore

/// Verifies the client's handshake against a real Gateway.
///
/// The test is skipped unless `OPENCLAW_GATEWAY_TEST_URL` is set, so the suite stays
/// green offline. To run it:
///
///   OPENCLAW_GATEWAY_TEST_URL=ws://127.0.0.1:18789 \
///   OPENCLAW_GATEWAY_TEST_TOKEN=<token> \
///   swift test --filter LiveGatewayTests
///
/// The Gateway must be running and reachable. On first run the Gateway answers
/// `PAIRING_REQUIRED`; approve the device and the test passes with a device token.
final class LiveGatewayTests: XCTestCase {
    private var endpoint: GatewayEndpoint {
        let url = ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_URL"]
        let parts = URL(string: url ?? "") ?? URL(string: "ws://127.0.0.1:18789")!
        let token = ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_TOKEN"]
        // A self-signed Gateway certificate is pinned rather than trusted through
        // the system trust store.
        let pin: TLSPin?
        if let raw = ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_TLS_PIN"] {
            pin = TLSPin(fingerprint: raw)
        } else {
            pin = nil
        }

        return GatewayEndpoint(
            host: parts.host ?? "127.0.0.1",
            port: parts.port ?? 18789,
            usesTLS: parts.scheme == "wss",
            sharedSecret: token,
            tlsPin: pin
        )
    }

    private var isEnabled: Bool {
        ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_URL"] != nil
    }

    func testHandshakeAgainstLiveGateway() async throws {
        try XCTSkipUnless(isEnabled, "Set OPENCLAW_GATEWAY_TEST_URL to run the live handshake test.")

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

        do {
            let hello = try await client.connect()
            XCTAssertEqual(hello.protocolVersion, 4)
            XCTAssertEqual(hello.role, "operator")
            XCTAssertTrue(hello.scopes.contains("operator.read"), "scopes: \(hello.scopes)")
            XCTAssertNotNil(hello.deviceToken, "expected a device token after pairing")
            await client.disconnect()
        } catch let error as GatewayClientError {
            if case .gateway(let gatewayError) = error {
                // First run: the Gateway needs this device approved on the host.
                let detailCode = gatewayError.details?.value(at: "code")?.stringValue
                XCTAssertEqual(
                    detailCode,
                    "PAIRING_REQUIRED",
                    "unexpected gateway error: \(gatewayError.code) \(gatewayError.message)"
                )
                print("PAIRING_REQUIRED - approve with: openclaw devices approve")
                return
            }
            throw error
        }
    }
    func testPublicGatewayIsRefusedByPolicy() async throws {
        // The live test must never be able to reach a public host, even if the
        // environment points it somewhere unexpected.
        let decision = await GatewayClient.validateEndpoint(
            GatewayEndpoint(host: "93.184.216.34", port: 18789, usesTLS: true)
        )
        guard case .reject = decision else {
            return XCTFail("a public address must be refused")
        }
    }
}
