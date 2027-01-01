import Foundation

/// Configuration for a Gateway connection.
public struct GatewayEndpoint: Sendable, Equatable {
    public var host: String
    public var port: Int
    public var usesTLS: Bool
    /// Optional URL path prefix, e.g. behind a reverse proxy.
    public var path: String
    /// Shared Gateway token or password. Optional when a paired device token exists.
    public var sharedSecret: String?
    /// Whether the shared secret is a password rather than a token.
    public var sharedSecretIsPassword: Bool
    /// A short-lived pairing token from a setup code.
    ///
    /// This is sent as `auth.bootstrapToken`, not `auth.token`. The Gateway uses it
    /// to pair the device during the handshake; the shared secret is a different
    /// credential.
    public var bootstrapToken: String?
    /// Pinned TLS certificate fingerprint, for a self-signed Gateway certificate.
    public var tlsPin: TLSPin?

    public init(
        host: String,
        port: Int = 18789,
        usesTLS: Bool = false,
        path: String = "",
        sharedSecret: String? = nil,
        sharedSecretIsPassword: Bool = false,
        bootstrapToken: String? = nil,
        tlsPin: TLSPin? = nil
    ) {
        self.host = host
        self.port = port
        self.usesTLS = usesTLS
        self.path = path
        self.sharedSecret = sharedSecret
        self.sharedSecretIsPassword = sharedSecretIsPassword
        self.bootstrapToken = bootstrapToken
        self.tlsPin = tlsPin
    }

    /// The WebSocket URL for this endpoint.
    public var webSocketURL: URL? {
        var components = URLComponents()
        components.scheme = usesTLS ? "wss" : "ws"
        components.host = host
        components.port = port
        let normalizedPath = path.hasPrefix("/") ? path : (path.isEmpty ? "" : "/" + path)
        components.path = normalizedPath.isEmpty ? "/" : normalizedPath
        return components.url
    }
}

/// Client identity sent in the `connect` frame.
public struct ClientDescriptor: Sendable, Equatable {
    public var id: String
    public var version: String
    public var platform: String
    public var deviceFamily: String
    public var mode: String

    public init(
        id: String = "openclaw-ios",
        version: String,
        platform: String,
        deviceFamily: String,
        mode: String = "ui"
    ) {
        self.id = id
        self.version = version
        self.platform = platform
        self.deviceFamily = deviceFamily
        self.mode = mode
    }
}

/// Scopes requested by this client.
///
/// `operator.read` covers history and session reads; `operator.write` covers sending
/// messages. The app never requests `operator.admin` or `operator.pairing`, so a
/// compromised phone cannot reconfigure the Gateway or approve other devices.
public enum ClientScopes {
    public static let read = "operator.read"
    public static let write = "operator.write"

    /// The scopes this app asks for.
    public static let defaultScopes: [String] = [read, write]
}

/// The result of a successful handshake.
public struct HelloInfo: Sendable, Equatable {
    public var protocolVersion: Int
    public var serverVersion: String
    public var role: String
    public var scopes: [String]
    public var deviceToken: String?
    public var maxPayload: Int?
    public var maxImageBytes: Int?
    public var maxBytes: Int?
    public var capabilities: [String]
    public var events: [String]

    public init(
        protocolVersion: Int,
        serverVersion: String,
        role: String,
        scopes: [String],
        deviceToken: String?,
        maxPayload: Int?,
        maxImageBytes: Int?,
        maxBytes: Int?,
        capabilities: [String],
        events: [String]
    ) {
        self.protocolVersion = protocolVersion
        self.serverVersion = serverVersion
        self.role = role
        self.scopes = scopes
        self.deviceToken = deviceToken
        self.maxPayload = maxPayload
        self.maxImageBytes = maxImageBytes
        self.maxBytes = maxBytes
        self.capabilities = capabilities
        self.events = events
    }
}
