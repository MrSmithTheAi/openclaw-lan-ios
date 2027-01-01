import Foundation

/// Wire frames for the OpenClaw Gateway WebSocket protocol (wire version 4).
///
/// Frame shapes follow the Gateway protocol transport spec:
///   request  `{type:"req", id, method, params}`
///   response `{type:"res", id, ok, payload|error}`
///   event    `{type:"event", event, payload, seq?}`
public enum FrameType: String, Codable, Sendable {
    case req
    case res
    case event
}

/// A frame as it arrives on the wire. The Gateway sends JSON text frames.
public struct GatewayFrame: Codable, Sendable, Equatable {
    public var type: FrameType
    public var id: String?
    public var method: String?
    public var params: JSONValue?
    public var event: String?
    public var payload: JSONValue?
    public var ok: Bool?
    public var error: GatewayError?
    public var seq: Int?
}

/// A Gateway error payload. `code` is stable; `message` may change.
public struct GatewayError: Codable, Sendable, Equatable, Error {
    public var code: String
    public var message: String
    public var details: JSONValue?
    public var retryable: Bool?
    public var retryAfterMs: Int?

    public init(code: String, message: String, details: JSONValue? = nil, retryable: Bool? = nil, retryAfterMs: Int? = nil) {
        self.code = code
        self.message = message
        self.details = details
        self.retryable = retryable
        self.retryAfterMs = retryAfterMs
    }
}

/// Error detail codes the client acts on (from `error.details.code`).
public enum ErrorDetailCode: String, Sendable {
    case pairingRequired = "PAIRING_REQUIRED"
    case deviceNonceRequired = "DEVICE_AUTH_NONCE_REQUIRED"
    case deviceNonceMismatch = "DEVICE_AUTH_NONCE_MISMATCH"
    case deviceSignatureInvalid = "DEVICE_AUTH_SIGNATURE_INVALID"
    case deviceSignatureExpired = "DEVICE_AUTH_SIGNATURE_EXPIRED"
    case deviceIdentityMismatch = "DEVICE_AUTH_DEVICE_ID_MISMATCH"
    case devicePublicKeyInvalid = "DEVICE_AUTH_PUBLIC_KEY_INVALID"
    case authTokenMismatch = "AUTH_TOKEN_MISMATCH"
    case authScopeMismatch = "AUTH_SCOPE_MISMATCH"
    case operatorAccessDenied = "OPERATOR_ACCESS_DENIED"
    case missingScope = "MISSING_SCOPE"
    case chatInputFailed = "chat-input-failed"
    case chatRequestConflict = "chat-request-conflict"
}

/// A minimal, order-preserving JSON tree.
///
/// The Gateway protocol has many optional, evolving shapes. The client only needs to
/// read a handful of well-known fields, so a lossless-but-untyped tree keeps the core
/// small and forward compatible with newer Gateways.
public enum JSONValue: Codable, Sendable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case int(Int)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

// MARK: - Convenient accessors

public extension JSONValue {
    var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    var intValue: Int? {
        switch self {
        case .int(let value): return value
        case .number(let value): return Int(value)
        default: return nil
        }
    }

    var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    subscript(key: String) -> JSONValue? {
        guard case .object(let object) = self else { return nil }
        return object[key]
    }

    /// Reads a nested value by a dotted path, e.g. `details.code`.
    func value(at path: String) -> JSONValue? {
        var current: JSONValue? = self
        for component in path.split(separator: ".") {
            guard let value = current else { return nil }
            current = value[component.description]
        }
        return current
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}
