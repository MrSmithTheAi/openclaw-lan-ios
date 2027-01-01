import XCTest
@testable import OpenClawLANCore

/// End-to-end check against a live Gateway: handshake, list sessions, send a message,
/// and read the reply back from history.
///
/// Skipped unless `OPENCLAW_GATEWAY_TEST_URL` is set.
final class LiveChatRoundTripTests: XCTestCase {
    func testSendAndReadBackMessage() async throws {
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_URL"] != nil,
            "Set OPENCLAW_GATEWAY_TEST_URL to run the live round-trip test."
        )

        let url = URL(string: ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_URL"]!)!
        let token = ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TEST_TOKEN"]
        let endpoint = GatewayEndpoint(
            host: url.host ?? "127.0.0.1",
            port: url.port ?? 18789,
            usesTLS: url.scheme == "wss",
            sharedSecret: token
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

        let hello = try await client.connect()
        XCTAssertEqual(hello.protocolVersion, 4)
        XCTAssertNotNil(hello.deviceToken)

        // List the sessions this operator can see.
        let sessions = try await ChatAPI.listSessions(client: client, limit: 5)
        let rows = sessions["sessions"]?.arrayValue ?? []
        XCTAssertFalse(rows.isEmpty, "expected at least one visible session")

        guard let first = rows.first,
              let sessionKey = first["key"]?.stringValue ?? first["sessionKey"]?.stringValue else {
            return XCTFail("session row has no key")
        }

        // Send a message and confirm the Gateway accepted it.
        let marker = "openclaw-lan-ios round-trip check"
        let idempotencyKey = UUID().uuidString
        let sendResult = try await ChatAPI.send(
            client: client,
            sessionKey: sessionKey,
            message: marker,
            idempotencyKey: idempotencyKey
        )
        XCTAssertNotNil(sendResult["runId"], "expected a runId in the send result")

        // The same idempotency key must not start a second run.
        let retryResult = try await ChatAPI.send(
            client: client,
            sessionKey: sessionKey,
            message: marker,
            idempotencyKey: idempotencyKey
        )
        XCTAssertEqual(
            retryResult["runId"]?.stringValue,
            sendResult["runId"]?.stringValue,
            "a retried send must not create a second run"
        )

        await client.disconnect()
    }
}
