import Foundation

/// A message in a conversation.
public struct ChatMessage: Equatable, Sendable, Identifiable {
    public enum Role: String, Equatable, Sendable {
        case user
        case assistant
        case system
    }

    public let id: String
    public var role: Role
    public var text: String
    public var isStreaming: Bool

    public init(id: String, role: Role, text: String, isStreaming: Bool = false) {
        self.id = id
        self.role = role
        self.text = text
        self.isStreaming = isStreaming
    }
}

/// Turns Gateway `chat` events into a conversation.
///
/// This holds the protocol-level decisions about what an event means, so the logic
/// can be unit tested without a UI. The app renders the result.
public struct ChatEventReducer: Sendable {
    public private(set) var messages: [ChatMessage] = []
    /// The text streamed so far for the run in progress.
    public private(set) var streamingText: String = ""
    /// The run the streamed text belongs to.
    public private(set) var streamingRunId: String?

    public init() {}

    /// Applies one `chat` event payload.
    public mutating func apply(_ payload: JSONValue) {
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
            let text = ChatAPI.displayText(from: payload["message"]) ?? streamingText
            if !text.isEmpty {
                messages.append(ChatMessage(id: runId, role: .assistant, text: text))
            }
            streamingText = ""
            streamingRunId = nil

        case "error":
            let text = payload["errorMessage"]?.stringValue
                ?? ChatAPI.displayText(from: payload["message"])
                ?? "The agent run failed."
            messages.append(ChatMessage(id: UUID().uuidString, role: .system, text: text))
            streamingText = ""
            streamingRunId = nil

        case "aborted":
            messages.append(
                ChatMessage(id: UUID().uuidString, role: .system, text: "The run was interrupted.")
            )
            streamingText = ""
            streamingRunId = nil

        default:
            break
        }
    }

    /// Adds a message the user sent.
    public mutating func appendUserMessage(id: String, text: String) {
        messages.append(ChatMessage(id: id, role: .user, text: text))
    }

    /// Adds a local system note, e.g. a failed send.
    public mutating func appendSystemMessage(text: String) {
        messages.append(ChatMessage(id: UUID().uuidString, role: .system, text: text))
    }

    /// Clears the conversation.
    public mutating func reset() {
        messages.removeAll()
        streamingText = ""
        streamingRunId = nil
    }

    /// Replaces the conversation with history rows.
    ///
    /// History rows carry the text directly or inside a `message` object.
    public mutating func applyHistory(rows: [JSONValue]) {
        messages = rows.compactMap { row in
            let text = ChatAPI.displayText(from: row)
                ?? ChatAPI.displayText(from: row["message"])
                ?? row["text"]?.stringValue
            guard let text, !text.isEmpty else { return nil }

            let roleString = row["role"]?.stringValue ?? "assistant"
            let role: ChatMessage.Role = roleString == "user"
                ? .user
                : (roleString == "system" ? .system : .assistant)
            let id = row["id"]?.stringValue ?? UUID().uuidString
            return ChatMessage(id: id, role: role, text: text)
        }
    }
}

/// A session the operator can see.
public struct SessionSummary: Equatable, Sendable, Identifiable {
    public let id: String
    public let key: String
    public let title: String
    public let agentId: String?

    public init(id: String, key: String, title: String, agentId: String?) {
        self.id = id
        self.key = key
        self.title = title
        self.agentId = agentId
    }

    /// Builds summaries from a `sessions.list` result.
    public static func parse(_ result: JSONValue) -> [SessionSummary] {
        let rows = result["sessions"]?.arrayValue ?? []
        return rows.compactMap { row in
            guard let key = row["key"]?.stringValue ?? row["sessionKey"]?.stringValue else {
                return nil
            }
            let title = row["title"]?.stringValue
                ?? row["displayName"]?.stringValue
                ?? key
            let id = row["id"]?.stringValue ?? key
            return SessionSummary(id: id, key: key, title: title, agentId: row["agentId"]?.stringValue)
        }
    }
}
