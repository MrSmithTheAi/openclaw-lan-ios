import Foundation
import SwiftUI
import UIKit
import OpenClawLANCore

/// The app's model: connection state, sessions, and the current transcript.
///
/// The protocol decisions live in `ChatEventReducer` and `SessionSummary` inside the
/// tested core, so this type only holds view state and calls the client.
@MainActor
final class ChatModel: ObservableObject {
    enum ConnectionState: Equatable {
        case idle
        case connecting
        case pairingRequired(requestId: String?)
        case connected(HelloInfo)
        case failed(String)

        var isConnected: Bool {
            if case .connected = self { return true }
            return false
        }
    }

    @Published var connection: ConnectionState = .idle
    @Published var sessions: [SessionSummary] = []
    @Published var messages: [ChatMessage] = []
    @Published var draft: String = ""
    @Published var selectedSessionKey: String?
    @Published var streamingText: String = ""
    @Published var isSending = false

    private var client: GatewayClient?
    private let store: CredentialStore
    private var endpoint: GatewayEndpoint
    private var reducer = ChatEventReducer()

    init(endpoint: GatewayEndpoint, store: CredentialStore = KeychainCredentialStore()) {
        self.endpoint = endpoint
        self.store = store
    }

    /// The endpoint saved in the app's settings.
    static func storedEndpoint() -> GatewayEndpoint {
        let defaults = UserDefaults.standard
        let host = defaults.string(forKey: "gatewayHost") ?? ""
        let port = defaults.object(forKey: "gatewayPort") as? Int ?? 18789
        let useTLS = defaults.object(forKey: "gatewayUseTLS") as? Bool ?? true
        let secret = defaults.string(forKey: "gatewaySharedSecret") ?? ""
        let bootstrap = defaults.string(forKey: "gatewayBootstrapToken") ?? ""
        let fingerprint = defaults.string(forKey: "gatewayTLSPin") ?? ""
        return GatewayEndpoint(
            host: host,
            port: port,
            usesTLS: useTLS,
            sharedSecret: secret.isEmpty ? nil : secret,
            bootstrapToken: bootstrap.isEmpty ? nil : bootstrap,
            // A self-signed Gateway certificate is pinned rather than trusted
            // through the system trust store.
            tlsPin: fingerprint.isEmpty ? nil : TLSPin(fingerprint: fingerprint)
        )
    }

    /// The device family reported to the Gateway.
    ///
    /// The Gateway uses this to decide which commands and capabilities a client
    /// supports, so it must match the real hardware.
    static var currentDeviceFamily: String {
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .pad {
            return "ipad"
        }
        return "iphone"
        #else
        return "unknown"
        #endif
    }

    // MARK: - Connection

    func connect() async {
        connection = .connecting
        let descriptor = ClientDescriptor(
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0",
            platform: "ios",
            deviceFamily: ChatModel.currentDeviceFamily
        )
        let client = GatewayClient(
            endpoint: endpoint,
            client: descriptor,
            store: store
        )
        self.client = client

        await client.onEvent { [weak self] name, payload in
            guard name == "chat" else { return }
            Task { @MainActor in
                self?.applyChatEvent(payload)
            }
        }

        do {
            let hello = try await client.connect()
            connection = .connected(hello)
            try await loadSessions()
        } catch let error as GatewayClientError {
            if case .pairingRequired(let requestId) = error {
                connection = .pairingRequired(requestId: requestId)
            } else {
                connection = .failed(error.description)
            }
        } catch {
            connection = .failed(error.localizedDescription)
        }
    }

    func disconnect() async {
        await client?.disconnect()
        client = nil
        connection = .idle
        sessions = []
        reducer.reset()
        messages = []
        streamingText = ""
    }

    /// Re-reads the gateway settings and reconnects.
    ///
    /// Called after the settings sheet closes so a new address takes effect.
    func applySettingsAndReconnect() async {
        endpoint = Self.storedEndpoint()
        await disconnect()
        await connect()
    }

    /// Retries the handshake, e.g. after the device was approved on the host.
    func retryAfterPairing() async {
        await disconnect()
        await connect()
    }

    // MARK: - Sessions

    func loadSessions() async throws {
        guard let client else { return }
        let result = try await ChatAPI.listSessions(client: client)
        sessions = SessionSummary.parse(result)

        if selectedSessionKey == nil {
            selectedSessionKey = sessions.first?.key
        }
        if let selectedSessionKey {
            try await loadHistory(sessionKey: selectedSessionKey)
            await subscribeToSession(selectedSessionKey)
        }
    }

    func selectSession(_ key: String) async {
        selectedSessionKey = key
        try? await loadHistory(sessionKey: key)
        await subscribeToSession(key)
    }

    func loadHistory(sessionKey: String) async throws {
        guard let client else { return }
        let result = try await ChatAPI.history(client: client, sessionKey: sessionKey)
        reducer.applyHistory(rows: result["messages"]?.arrayValue ?? [])
        messages = reducer.messages
    }

    /// Subscribes to the live event stream for a session.
    ///
    /// The Gateway only delivers `chat` events for sessions this connection has
    /// subscribed to, so this must run before replies stream in.
    private func subscribeToSession(_ key: String) async {
        guard let client else { return }
        _ = try? await ChatAPI.subscribeSessionMessages(
            client: client,
            sessionKey: key,
            subscriptionId: "openclaw-lan-ios"
        )
    }

    // MARK: - Sending

    func send() async {
        guard let client,
              let sessionKey = selectedSessionKey else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isSending else { return }

        isSending = true
        streamingText = ""
        let idempotencyKey = UUID().uuidString

        reducer.appendUserMessage(id: idempotencyKey, text: text)
        messages = reducer.messages
        draft = ""

        do {
            _ = try await ChatAPI.send(
                client: client,
                sessionKey: sessionKey,
                message: text,
                idempotencyKey: idempotencyKey
            )
        } catch {
            reducer.appendSystemMessage(text: "Send failed: \(error.localizedDescription)")
            messages = reducer.messages
        }
        isSending = false
    }

    // MARK: - Streaming

    private func applyChatEvent(_ payload: JSONValue) {
        reducer.apply(payload)
        messages = reducer.messages
        streamingText = reducer.streamingText
    }
}
