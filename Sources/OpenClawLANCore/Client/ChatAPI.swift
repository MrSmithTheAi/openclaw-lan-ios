import Foundation

/// Chat operations against the Gateway.
///
/// These wrap the `chat.*` and `sessions.*` RPC methods with the parameter shapes
/// the Gateway expects.
public enum ChatAPI {
    /// Sends a message to a session and starts a run.
    ///
    /// - Parameters:
    ///   - sessionKey: the session to send into.
    ///   - message: the message text.
    ///   - idempotencyKey: a stable key for this submission. Reuse it when retrying
    ///     the same send so the Gateway does not run the message twice.
    ///   - agentId: needed when the session key does not name an agent.
    public static func send(
        client: GatewayClient,
        sessionKey: String,
        message: String,
        idempotencyKey: String,
        agentId: String? = nil,
        timeoutMs: Int? = nil
    ) async throws -> JSONValue {
        var params: [String: JSONValue] = [
            "sessionKey": .string(sessionKey),
            "message": .string(message),
            "idempotencyKey": .string(idempotencyKey),
        ]
        if let agentId {
            params["agentId"] = .string(agentId)
        }
        if let timeoutMs {
            params["timeoutMs"] = .int(timeoutMs)
        }
        return try await client.request(method: "chat.send", params: .object(params), timeoutMs: timeoutMs)
    }

    /// Loads recent history for a session.
    public static func history(
        client: GatewayClient,
        sessionKey: String,
        limit: Int = 50
    ) async throws -> JSONValue {
        try await client.request(
            method: "chat.history",
            params: .object([
                "sessionKey": .string(sessionKey),
                "limit": .int(limit),
            ])
        )
    }

    /// Lists sessions visible to the authenticated operator.
    public static func listSessions(
        client: GatewayClient,
        limit: Int = 60,
        ownerFirst: Bool = true
    ) async throws -> JSONValue {
        try await client.request(
            method: "sessions.list",
            params: .object([
                "limit": .int(limit),
                "ownerFirst": .bool(ownerFirst),
            ])
        )
    }

    /// Subscribes to session updates, so the client learns about new sessions
    /// without polling.
    public static func subscribeSessions(
        client: GatewayClient,
        limit: Int = 60
    ) async throws -> JSONValue {
        try await client.request(
            method: "sessions.subscribe",
            params: .object([
                "limit": .int(limit),
                "ownerFirst": .bool(true),
            ])
        )
    }

    /// Subscribes to the message stream of one session.
    ///
    /// The Gateway requires this before it delivers `chat` events for the session.
    /// The parameter is `key`; the acknowledgment returns the normalized key and
    /// the resolved `agentId`.
    public static func subscribeSessionMessages(
        client: GatewayClient,
        sessionKey: String,
        agentId: String? = nil,
        subscriptionId: String? = nil
    ) async throws -> JSONValue {
        var params: [String: JSONValue] = ["key": .string(sessionKey)]
        if let agentId {
            params["agentId"] = .string(agentId)
        }
        if let subscriptionId {
            params["subscriptionId"] = .string(subscriptionId)
        }
        return try await client.request(
            method: "sessions.messages.subscribe",
            params: .object(params)
        )
    }

    /// Removes a session message subscription.
    public static func unsubscribeSessionMessages(
        client: GatewayClient,
        sessionKey: String,
        subscriptionId: String? = nil
    ) async throws -> JSONValue {
        var params: [String: JSONValue] = ["key": .string(sessionKey)]
        if let subscriptionId {
            params["subscriptionId"] = .string(subscriptionId)
        }
        return try await client.request(
            method: "sessions.messages.unsubscribe",
            params: .object(params)
        )
    }

    /// Extracts displayable text from a Gateway message object.
    ///
    /// A message carries either a plain `text` string, an `openclawDisplayContent`
    /// string, or a `content` array of blocks such as
    /// `{ "type": "text", "text": "..." }`. All three are handled.
    public static func displayText(from message: JSONValue?) -> String? {
        guard let message else { return nil }

        if let display = message["openclawDisplayContent"]?.stringValue, !display.isEmpty {
            return display
        }
        if let text = message["text"]?.stringValue, !text.isEmpty {
            return text
        }
        if let content = message["content"]?.arrayValue {
            let parts = content.compactMap { block -> String? in
                guard block["type"]?.stringValue ?? "text" == "text" else { return nil }
                return block["text"]?.stringValue
            }
            let joined = parts.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }
}
