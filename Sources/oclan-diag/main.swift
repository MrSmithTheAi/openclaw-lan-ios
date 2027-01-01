// A small diagnostic client that exercises the handshake and chat RPC against a
// live Gateway, printing each step as it happens.
//
//   swift run oclan-diag ws://127.0.0.1:18789 <token>
//
// The credential store is PERSISTENT (a JSON file under the OpenClaw state dir),
// not in-memory. An in-memory store generated a fresh Ed25519 identity on every
// run, so each invocation looked like a brand-new device and needed its own
// pairing approval — which made the tool impossible to use repeatedly. With a
// persistent identity, one approval covers every later run.

import Foundation
import OpenClawLANCore

/// A credential store that persists the device identity and token to disk.
final class PersistentCredentialStore: CredentialStore, @unchecked Sendable {
    private let directory: URL
    private let lock = NSLock()

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            // NOTE: deliberately NOT the peer inbox directory. The estate inbox is a
            // message queue that the poller and the peer agents read; dropping
            // credential files in there pollutes it.
            let base = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".openclaw/oclan-diag", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.directory = base
        }
    }

    private func url(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    private func read<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func write<T: Encodable>(_ value: T, to name: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url(name))
    }

    func loadIdentity() async throws -> DeviceIdentityRecord? {
        read("oclan-diag-identity.json", as: DeviceIdentityRecord.self)
    }

    func saveIdentity(_ record: DeviceIdentityRecord) async throws {
        write(record, to: "oclan-diag-identity.json")
    }

    func loadToken(gatewayIdentifier: String, role: String) async throws -> DeviceTokenRecord? {
        read("oclan-diag-token-\(role).json", as: DeviceTokenRecord.self)
    }

    func saveToken(_ record: DeviceTokenRecord) async throws {
        write(record, to: "oclan-diag-token-\(record.role).json")
    }

    func clearToken(gatewayIdentifier: String, role: String) async throws {
        lock.withLock {
            try? FileManager.default.removeItem(at: url("oclan-diag-token-\(role).json"))
        }
    }
}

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

let store = PersistentCredentialStore()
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
