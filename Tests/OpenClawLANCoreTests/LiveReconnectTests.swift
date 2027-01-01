import XCTest
@testable import OpenClawLANCore

/// Reconnect behaviour against a live Gateway.
///
/// The app reconnects the same client instance after a network drop or when the
/// user pulls to refresh, so a client must be reusable after `disconnect()`.
///
/// Skipped unless `OPENCLAW_GATEWAY_TEST_URL` is set.
final class LiveReconnectTests: XCTestCase {
    private var endpoint: GatewayEndpoint {
        let url = URL(string: ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_URL"]!)!
        return GatewayEndpoint(
            host: url.host ?? "127.0.0.1",
            port: url.port ?? 18789,
            usesTLS: url.scheme == "wss",
            sharedSecret: ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_TOKEN"]
        )
    }

    func testReconnectAfterDisconnectUsesTheStoredDeviceToken() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_URL"] != nil,
            "Set OPENCLAW_GATEWAY_TEST_URL to run the live reconnect test."
        )

        let store = InMemoryCredentialStore()
        let client = GatewayClient(
            endpoint: endpoint,
            client: ClientDescriptor(
                version: "0.1.0-test",
                platform: "linux",
                deviceFamily: "test"
            ),
            store: store
        )

        // First connection: pairs and stores a device token.
        let first = try await client.connect()
        XCTAssertEqual(first.protocolVersion, 4)
        await client.disconnect()

        let storedToken = try await store.loadToken(
            gatewayIdentifier: "127.0.0.1:18789",
            role: "operator"
        )
        XCTAssertNotNil(storedToken?.token, "the device token should be persisted")

        // Second connection: the same client instance must work again.
        let second = try await client.connect()
        XCTAssertEqual(second.protocolVersion, 4)
        XCTAssertEqual(second.role, "operator")
        await client.disconnect()
    }
}
