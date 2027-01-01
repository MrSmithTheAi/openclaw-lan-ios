// A small diagnostic client that exercises the handshake and chat RPC against a
// live Gateway, printing each step as it happens.
//
//   swift run oclan-diag ws://127.0.0.1:18789 <token>

import Foundation
import OpenClawLANCore

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    print("usage: oclan-diag <ws-url> [token]")
    exit(2)
}

let url = URL(string: arguments[1])!
let token = arguments.count >= 3 ? arguments[2] : ProcessInfo.processInfo.environment["OPENCLAW_GATEWAY_TOKEN"]

let endpoint = GatewayEndpoint(
    host: url.host ?? "127.0.0.1",
    port: url.port ?? 18789,
    usesTLS: url.scheme == "wss",
    sharedSecret: token
)

let store = InMemoryCredentialStore()
let client = GatewayClient(
    endpoint: endpoint,
    client: ClientDescriptor(version: "0.1.0-diag", platform: "linux", deviceFamily: "test"),
    store: store
)

func step(_ label: String) { print("→ \(label)") }

step("connecting to \(url.absoluteString)")
await client.onRawFrame { text in
    if text.contains("\"state\":\"final\"") && text.contains("\"event\":\"chat\"") {
        print("  ← FINAL: \(text.prefix(900))")
    }
}
do {
    let hello = try await client.connect()
    print("✓ handshake complete")
    print("  protocol:   \(hello.protocolVersion)")
    print("  server:     \(hello.serverVersion)")
    print("  role:       \(hello.role)")
    print("  scopes:     \(hello.scopes.joined(separator: ", "))")
    print("  deviceToken: \(hello.deviceToken == nil ? "none" : "granted")")
    print("  capabilities: \(hello.capabilities.count)")

    step("sessions.list")
    let sessions = try await ChatAPI.listSessions(client: client, limit: 5)
    let rows = sessions["sessions"]?.arrayValue ?? []
    print("✓ sessions.list returned \(rows.count) rows")
    guard let first = rows.first else {
        print("no sessions visible; stopping")
        await client.disconnect()
        exit(0)
    }
    let key = first["key"]?.stringValue ?? first["sessionKey"]?.stringValue ?? ""
    print("  first session: \(key)")

    step("sessions.messages.subscribe")
    let subscription = try await ChatAPI.subscribeSessionMessages(
        client: client,
        sessionKey: key,
        subscriptionId: "oclan-diag"
    )
    print("✓ subscribed: \(subscription["key"]?.stringValue ?? key)")

    step("chat.send")
    let idempotencyKey = UUID().uuidString
    let send = try await ChatAPI.send(
        client: client,
        sessionKey: key,
        message: "openclaw-lan-ios diagnostic ping",
        idempotencyKey: idempotencyKey,
        timeoutMs: 60_000
    )
    print("✓ chat.send accepted")
    print("  runId: \(send["runId"]?.stringValue ?? "none")")

    step("chat.send retry with same idempotencyKey")
    let retry = try await ChatAPI.send(
        client: client,
        sessionKey: key,
        message: "openclaw-lan-ios diagnostic ping",
        idempotencyKey: idempotencyKey,
        timeoutMs: 60_000
    )
    let sameRun = retry["runId"]?.stringValue == send["runId"]?.stringValue
    print("\(sameRun ? "✓" : "✗") retry runId \(sameRun ? "matches" : "DIFFERS") (no second run)")

    // Watch the streaming events for this run.
    let runId = send["runId"]?.stringValue ?? ""
    step("waiting for chat events (run \(runId))")
    let deadline = Date().addingTimeInterval(20)
    while Date() < deadline {
        try? await Task.sleep(for: .milliseconds(500))
    }

    step("chat.history")
    let history = try await ChatAPI.history(client: client, sessionKey: key, limit: 5)
    let messages = history["messages"]?.arrayValue ?? []
    print("✓ chat.history returned \(messages.count) rows")

    await client.disconnect()
    print("✓ disconnected cleanly")
    exit(0)
} catch {
    print("✗ failed: \(error)")
    exit(1)
}
