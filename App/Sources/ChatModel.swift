import Foundation
import SwiftUI
import OpenClawLANCore

/// The app's model: connection state, sessions, and the current transcript.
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

    struct Session: Identifiable, Equatable {
        let id: String
        let key: String
        let title: String
        let agentId: String?
    }

    struct Message: Identifiable, Equatable {
        enum Role: String, Equatable {
            case user
            case assistant
            case system
        }

        let id: String
        let role: Role
        var text: String
        var isStreaming: Bool
    }

    @Published var connection: ConnectionState = .idle
    @Published var sessions: [Session] = []
    @Published var messages: [Message] = []
    @Published var draft: String = ""
    @Published var selectedSessionKey: String?
    @Published var streamingText: String = ""
    @Published var isSending = false

    /// The run the streamed text belongs to.
    private var streamingRunId: String?

    private var client: GatewayClient?
    private let store: CredentialStore
    private var endpoint: GatewayEndpoint

    init(endpoint: GatewayEndpoint, store: CredentialStore = KeychainCredentialStore()) {
        self.endpoint = endpoint
        self.store = store
    }

    // MARK: - Connection

    func connect() async {
        connection = .connecting
        let descriptor = ClientDescriptor(
            version: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0",
            platform: "ios",
            deviceFamily: "iphone"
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
                self?.handleChatEvent(payload)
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
        messages = []
        streamingText = ""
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
        let rows = result["sessions"]?.arrayValue ?? []
        sessions = rows.compactMap { row in
            guard let key = row["key"]?.stringValue ?? row["sessionKey"]?.stringValue else { return nil }
            let title = row["title"]?.stringValue
                ?? row["displayName"]?.stringValue
                ?? key
            let id = row["id"]?.stringValue ?? key
            let agentId = row["agentId"]?.stringValue
            return Session(id: id, key: key, title: title, agentId: agentId)
        }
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

    /// Subscribes to the live event stream for a session.
    ///
    /// The Gateway only delivers `chat` events for sessions this connection has
    /// subscribed to, so this must run before replies stream in.
    private func subscribeToSession(_ key: String) async {
        guard let client else { return }
        do {
            let result = try await ChatAPI.subscribeSessionMessages(
                client: client,
                sessionKey: key,
                subscriptionId: "openclaw-lan-ios"
            )
            // Keep the agentId the Gateway resolved, needed for `global` sessions.
            if let resolved = result["agentId"]?.stringValue {
                subscribedAgentId = resolved
            }
        } catch {
            // A missing subscription only costs live streaming; history still works.
            subscribedAgentId = nil
        }
    }

    /// The agent the Gateway resolved for the subscribed session.
    private var subscribedAgentId: String?

    func loadHistory(sessionKey: String) async throws {
        guard let client else { return }
        let result = try await ChatAPI.history(client: client, sessionKey: sessionKey)
        let rows = result["messages"]?.arrayValue ?? []
        messages = rows.compactMap { row in
            // A history row may carry the text directly or inside a message object.
            let text = ChatAPI.displayText(from: row)
                ?? ChatAPI.displayText(from: row["message"])
                ?? row["text"]?.stringValue
            guard let text, !text.isEmpty else { return nil }

            let roleString = row["role"]?.stringValue ?? "assistant"
            let role: Message.Role = roleString == "user" ? .user : (roleString == "system" ? .system : .assistant)
            let id = row["id"]?.stringValue ?? UUID().uuidString
            return Message(id: id, role: role, text: text, isStreaming: false)
        }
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

        messages.append(
            Message(id: idempotencyKey, role: .user, text: text, isStreaming: false)
        )
        draft = ""

        do {
            try await ChatAPI.send(
                client: client,
                sessionKey: sessionKey,
                message: text,
                idempotencyKey: idempotencyKey
            )
        } catch {
            messages.append(
                Message(id: UUID().uuidString, role: .system, text: "Send failed: \(error.localizedDescription)", isStreaming: false)
            )
        }
        isSending = false
    }

    // MARK: - Streaming

    /// Handles a `chat` event.
    ///
    /// The event shapes follow the Gateway protocol: `state` is `delta`, `final`,
    /// `error`, or `status`. Deltas carry `deltaText` and may set `replace`, in which
    /// case the text replaces the previous snapshot instead of appending.
    private func handleChatEvent(_ payload: JSONValue) {
        let state = payload["state"]?.stringValue ?? ""
        let runId = payload["runId"]?.stringValue ?? UUID().uuidString

        switch state {
        case "delta":
            let delta = payload["deltaText"]?.stringValue ?? ""
            let replaces = payload["replace"]?.boolValue ?? false
            if replaces {
                streamingText = delta
            } else {
                streamingText += delta
            }
            streamingRunId = runId

        case "final":
            let text = ChatAPI.displayText(from: payload["message"])
                ?? streamingText
            if !text.isEmpty {
                messages.append(
                    Message(id: runId, role: .assistant, text: text, isStreaming: false)
                )
            }
            streamingText = ""
            streamingRunId = nil

        case "error":
            let message = payload["errorMessage"]?.stringValue
                ?? ChatAPI.displayText(from: payload["message"])
                ?? "The agent run failed."
            messages.append(
                Message(id: UUID().uuidString, role: .system, text: message, isStreaming: false)
            )
            streamingText = ""
            streamingRunId = nil

        case "aborted":
            messages.append(
                Message(id: UUID().uuidString, role: .system, text: "The run was interrupted.", isStreaming: false)
            )
            streamingText = ""
            streamingRunId = nil

        default:
            break
        }
    }
}
