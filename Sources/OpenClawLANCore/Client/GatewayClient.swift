import Foundation
import Crypto

/// A client for the OpenClaw Gateway WebSocket protocol (wire version 4).
///
/// The client is LAN-only by construction: `connect` refuses any endpoint that does
/// not pass the `LANPolicy` check, so there is no way to reach a public host through
/// this type.
public actor GatewayClient {
    public enum ClientState: Sendable, Equatable {
        case idle
        case connecting
        case pairingRequired(requestId: String?)
        case connected(HelloInfo)
        case failed(String)
    }

    // MARK: - Stored state

    private let endpoint: GatewayEndpoint
    private let client: ClientDescriptor
    private let store: CredentialStore
    private let resolver: HostResolver
    private let transport: WebSocketTransport

    private var transportTask: Task<Void, Never>?
    private var pendingRequests: [String: CheckedContinuation<JSONValue, Error>] = [:]
    private var requestCounter: Int = 0
    private var helloInfo: HelloInfo?
    private var currentState: ClientState = .idle
    private var eventHandler: (@Sendable (String, JSONValue) -> Void)?
    /// Receives every raw text frame, for diagnostics.
    private var traceHandler: (@Sendable (String) -> Void)?
    /// Reassembles frames that arrive in several pieces.
    private var assembler = JSONFrameAssembler()

    /// The wire protocol version this client speaks.
    public static let protocolVersion = 4

    /// Default deadline for a single RPC call.
    public static let defaultRequestTimeout = Duration.seconds(30)

    public init(
        endpoint: GatewayEndpoint,
        client: ClientDescriptor,
        store: CredentialStore,
        resolver: HostResolver = HostResolver()
    ) {
        self.endpoint = endpoint
        self.client = client
        self.store = store
        self.resolver = resolver
        self.transport = WebSocketTransport(pin: endpoint.tlsPin)
    }

    /// The current connection state.
    public var state: ClientState { currentState }

    /// Registers a handler for Gateway events, e.g. streamed chat text.
    public func onEvent(_ handler: @escaping @Sendable (String, JSONValue) -> Void) {
        eventHandler = handler
    }

    /// Registers a handler that receives every raw text frame, for diagnostics.
    public func onRawFrame(_ handler: @escaping @Sendable (String) -> Void) {
        traceHandler = handler
    }

    // MARK: - Connection

    /// Validates the endpoint against the LAN-only policy.
    ///
    /// Call this before `connect` when the user edits the gateway address, so the UI
    /// can reject a public host before any socket is opened.
    public nonisolated static func validateEndpoint(_ endpoint: GatewayEndpoint) async -> LANPolicy.Decision {
        let resolved = await HostResolver().resolve(endpoint.host)
        return LANPolicy.evaluate(
            host: endpoint.host,
            resolvedAddresses: resolved,
            port: endpoint.port,
            usesTLS: endpoint.usesTLS
        )
    }

    /// Opens the connection and completes the handshake.
    ///
    /// Throws `GatewayClientError.pairingRequired` when the Gateway needs a human to
    /// approve the device.
    public func connect() async throws -> HelloInfo {
        currentState = .connecting

        let decision = await Self.validateEndpoint(endpoint)
        guard case .allow = decision else {
            let error = LANPolicy.LANPolicyError.publicAddress("").description
            currentState = .failed(error)
            if case .reject(let reason) = decision {
                currentState = .failed(reason.description)
                throw GatewayClientError.lanPolicy(reason)
            }
            throw GatewayClientError.lanPolicy(.unresolvableHost(endpoint.host))
        }

        guard let url = endpoint.webSocketURL else {
            currentState = .failed("Invalid gateway URL")
            throw GatewayClientError.invalidURL
        }

        do {
            try await transport.connect(to: url)
        } catch {
            currentState = .failed(error.localizedDescription)
            throw GatewayClientError.transport(String(describing: error))
        }

        transportTask = Task { [weak self] in
            await self?.readLoop()
        }

        let identity = try await loadOrCreateIdentity()
        let hello = try await performHandshake(identity: identity)
        helloInfo = hello
        currentState = .connected(hello)

        if let token = hello.deviceToken {
            try? await store.saveToken(
                DeviceTokenRecord(
                    token: token,
                    scopes: hello.scopes,
                    role: hello.role,
                    gatewayIdentifier: gatewayIdentifier
                )
            )
        }
        return hello
    }

    /// Closes the connection.
    public func disconnect() async {
        transportTask?.cancel()
        transportTask = nil
        await transport.close()
        failPendingRequests(with: GatewayClientError.disconnected)
        helloInfo = nil
        currentState = .idle
    }

    // MARK: - Handshake

    private func performHandshake(identity: DeviceIdentity) async throws -> HelloInfo {
        let challenge = try await awaitChallenge()
        guard let nonce = challenge["nonce"]?.stringValue, !nonce.isEmpty else {
            throw GatewayClientError.badChallenge
        }
        guard let ts = challenge["ts"]?.intValue, ts >= 0 else {
            throw GatewayClientError.badChallenge
        }

        let storedToken = try await store.loadToken(gatewayIdentifier: gatewayIdentifier, role: "operator")
        let sharedSecret = endpoint.sharedSecret
        let scopes = storedToken?.scopes ?? ClientScopes.defaultScopes

        let payload = DeviceAuthPayload.buildV3(
            DeviceAuthPayload.Parameters(
                deviceId: identity.deviceId,
                clientId: client.id,
                clientMode: client.mode,
                role: "operator",
                scopes: scopes,
                signedAtMs: ts,
                token: sharedSecret ?? endpoint.bootstrapToken,
                nonce: nonce,
                platform: client.platform,
                deviceFamily: client.deviceFamily
            )
        )

        let signature = try identity.sign(payload: payload)

        var connectParams: [String: JSONValue] = [
            "minProtocol": .int(Self.protocolVersion),
            "maxProtocol": .int(Self.protocolVersion),
            "client": .object([
                "id": .string(client.id),
                "version": .string(client.version),
                "platform": .string(client.platform),
                "mode": .string(client.mode),
                "deviceFamily": .string(client.deviceFamily),
            ]),
            "role": .string("operator"),
            "scopes": .array(scopes.map { .string($0) }),
            "caps": .array([.string("tool-events")]),
            "locale": .string(Locale.current.identifier),
            "userAgent": .string("openclaw-lan-ios/\(client.version)"),
            "device": .object([
                "id": .string(identity.deviceId),
                "publicKey": .string(identity.publicKeyBase64URL),
                "signature": .string(signature),
                "signedAt": .int(ts),
                "nonce": .string(nonce),
            ]),
        ]
        if let sharedSecret {
            let key = endpoint.sharedSecretIsPassword ? "password" : "token"
            connectParams["auth"] = .object([key: .string(sharedSecret)])
        } else if let bootstrapToken = endpoint.bootstrapToken {
            // A setup-code bootstrap token pairs the device during the handshake.
            connectParams["auth"] = .object(["bootstrapToken": .string(bootstrapToken)])
        } else if let storedToken {
            connectParams["auth"] = .object(["deviceToken": .string(storedToken.token)])
        }

        let requestId = nextRequestId()
        let frame = GatewayFrame(
            type: .req,
            id: requestId,
            method: "connect",
            params: .object(connectParams)
        )

        do {
            let response = try await sendRequest(id: requestId, frame: frame, method: "connect")
            // sendRequest already resolves to the response payload.
            return try parseHello(response)
        } catch let error as GatewayClientError {
            if case .pairingRequired(let requestId) = error {
                currentState = .pairingRequired(requestId: requestId)
            } else {
                currentState = .failed(error.localizedDescription)
            }
            throw error
        }
    }

    private func awaitChallenge() async throws -> JSONValue {
        // The Gateway sends the challenge immediately after the socket opens. The
        // read loop may therefore see it before this continuation is installed, so
        // the challenge is buffered when it arrives.
        if let buffered = bufferedChallenge {
            bufferedChallenge = nil
            return buffered
        }
        return try await withCheckedThrowingContinuation { continuation in
            challengeContinuation = continuation
        }
    }

    private func parseHello(_ payload: JSONValue) throws -> HelloInfo {
        guard let protocolVersion = payload["protocol"]?.intValue else {
            throw GatewayClientError.badHello
        }
        guard protocolVersion == Self.protocolVersion else {
            throw GatewayClientError.unsupportedProtocol(protocolVersion)
        }

        let auth = payload["auth"]
        let role = auth?["role"]?.stringValue ?? "operator"
        let scopes = auth?["scopes"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let deviceToken = auth?["deviceToken"]?.stringValue

        let policy = payload["policy"]
        let attachments = policy?["attachments"]

        let capabilities = payload["features"]?["capabilities"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let events = payload["features"]?["events"]?.arrayValue?.compactMap(\.stringValue) ?? []
        let serverVersion = payload["server"]?["version"]?.stringValue ?? "unknown"

        return HelloInfo(
            protocolVersion: protocolVersion,
            serverVersion: serverVersion,
            role: role,
            scopes: scopes,
            deviceToken: deviceToken,
            maxPayload: policy?["maxPayload"]?.intValue,
            maxImageBytes: attachments?["maxImageBytes"]?.intValue,
            maxBytes: attachments?["maxBytes"]?.intValue,
            capabilities: capabilities,
            events: events
        )
    }

    // MARK: - Identity

    private func loadOrCreateIdentity() async throws -> DeviceIdentity {
        if let record = try await store.loadIdentity() {
            return try record.makeIdentity()
        }
        let key = Curve25519.Signing.PrivateKey()
        let identity = DeviceIdentity(privateKey: key)
        try await store.saveIdentity(DeviceIdentityRecord(identity: identity, createdAtMs: Int(Date().timeIntervalSince1970 * 1000)))
        return identity
    }

    /// A stable identifier for this Gateway, used to key stored tokens.
    private var gatewayIdentifier: String {
        "\(endpoint.host):\(endpoint.port)\(endpoint.usesTLS ? ":tls" : "")"
    }

    // MARK: - Requests

    /// Sends a request frame and waits for the matching response.
    @discardableResult
    public func request(method: String, params: JSONValue, timeoutMs: Int? = nil) async throws -> JSONValue {
        guard case .connected = currentState else {
            throw GatewayClientError.notConnected
        }
        let id = nextRequestId()
        let frame = GatewayFrame(type: .req, id: id, method: method, params: params)
        return try await sendRequest(id: id, frame: frame, method: method, timeoutMs: timeoutMs)
    }

    private func sendRequest(id: String, frame: GatewayFrame, method: String, timeoutMs: Int? = nil) async throws -> JSONValue {
        let data = try JSONEncoder().encode(frame)
        guard let text = String(data: data, encoding: .utf8) else {
            throw GatewayClientError.encodingFailed
        }
        let timeout = timeoutMs.map { Duration.milliseconds($0) } ?? Self.defaultRequestTimeout
        return try await withCheckedThrowingContinuation { continuation in
            pendingRequests[id] = continuation
            Task {
                do {
                    try await transport.send(text: text)
                } catch {
                    self.pendingRequests[id] = nil
                    continuation.resume(throwing: GatewayClientError.transport(String(describing: error)))
                }
            }
            Task {
                // A request that never gets a response must not hang the app forever.
                try? await Task.sleep(for: timeout)
                guard let pending = self.pendingRequests.removeValue(forKey: id) else { return }
                pending.resume(throwing: GatewayClientError.requestTimeout(method))
            }
        }
    }

    private func nextRequestId() -> String {
        requestCounter += 1
        return "req-\(requestCounter)-\(UUID().uuidString.prefix(8))"
    }

    // MARK: - Read loop

    private func readLoop() async {
        let stream = await transport.events
        for await event in stream {
            switch event {
            case .text(let text):
                await handleText(text)
            case .ping:
                await transport.sendPong()
            case .pong:
                break
            case .close(let code, let reason):
                failPendingRequests(with: GatewayClientError.closed(code: code, reason: reason))
                currentState = .idle
                return
            case .failure(let error):
                failPendingRequests(with: GatewayClientError.transport(String(describing: error)))
                currentState = .failed(error.localizedDescription)
                return
            }
        }
    }

    private func handleText(_ text: String) async {
        // A single Gateway message can arrive as several text pieces, so frames are
        // assembled before decoding.
        for frameText in assembler.append(text) {
            await handleFrameText(frameText)
        }
    }

    private func handleFrameText(_ text: String) async {
        if let trace = traceHandler {
            trace(text)
        }
        guard let data = text.data(using: .utf8) else { return }
        guard let frame = try? JSONDecoder().decode(GatewayFrame.self, from: data) else {
            if let trace = traceHandler {
                trace("[undecodable frame] \(text.prefix(500))")
            }
            return
        }

        switch frame.type {
        case .event:
            if frame.event == "connect.challenge" {
                let payload = frame.payload ?? .null
                if let continuation = challengeContinuation {
                    challengeContinuation = nil
                    continuation.resume(returning: payload)
                } else {
                    bufferedChallenge = payload
                }
                return
            }
            if frame.event == "device.pair.resolved" {
                let decision = frame.payload?["decision"]?.stringValue
                pairResolutionContinuation?.resume(returning: decision)
                pairResolutionContinuation = nil
                return
            }
            if let name = frame.event {
                eventHandler?(name, frame.payload ?? .null)
            }
        case .res:
            guard let id = frame.id else { return }
            guard let continuation = pendingRequests.removeValue(forKey: id) else { return }
            if frame.ok == true {
                continuation.resume(returning: frame.payload ?? .null)
            } else {
                let error = frame.error ?? GatewayError(code: "UNKNOWN", message: "Unknown error")
                continuation.resume(throwing: GatewayClientError.gateway(error))
            }
        case .req:
            break
        }
    }

    private func failPendingRequests(with error: Error) {
        let continuations = pendingRequests.values
        pendingRequests.removeAll()
        for continuation in continuations {
            continuation.resume(throwing: error)
        }
    }

    // MARK: - Continuations

    private var challengeContinuation: CheckedContinuation<JSONValue, Error>?
    private var pairResolutionContinuation: CheckedContinuation<String?, Error>?
    /// Holds a challenge that arrived before the handshake awaited it.
    private var bufferedChallenge: JSONValue?

    /// Waits for the Gateway to resolve a pending pairing request.
    ///
    /// The Gateway closes the socket after resolving the pairing, so this returns when
    /// the decision arrives or the connection ends.
    public func waitForPairingResolution() async throws -> String? {
        try await withCheckedThrowingContinuation { continuation in
            pairResolutionContinuation = continuation
        }
    }
}

/// Errors raised by `GatewayClient`.
public enum GatewayClientError: Error, Equatable, CustomStringConvertible {
    case invalidURL
    case transport(String)
    case closed(code: UInt16, reason: String)
    case disconnected
    case notConnected
    case badChallenge
    case badHello
    case unsupportedProtocol(Int)
    case encodingFailed
    case requestTimeout(String)
    case pairingRequired(requestId: String?)
    case gateway(GatewayError)
    case lanPolicy(LANPolicy.LANPolicyError)

    public var description: String {
        switch self {
        case .invalidURL:
            return "The gateway address is not a valid URL."
        case .transport(let message):
            return "Connection failed: \(message)"
        case .closed(let code, let reason):
            return reason.isEmpty ? "The gateway closed the connection (\(code))." : "The gateway closed the connection: \(reason)"
        case .disconnected:
            return "The connection closed."
        case .notConnected:
            return "Not connected to the gateway."
        case .badChallenge:
            return "The gateway sent an invalid connection challenge."
        case .badHello:
            return "The gateway sent an invalid hello response."
        case .unsupportedProtocol(let version):
            return "The gateway speaks protocol version \(version); this app speaks version \(GatewayClient.protocolVersion)."
        case .encodingFailed:
            return "Could not encode the request."
        case .requestTimeout(let method):
            return "The gateway did not answer \(method) in time."
        case .pairingRequired:
            return "This device needs approval. Approve it on the gateway host with `openclaw devices approve`."
        case .gateway(let error):
            return error.message
        case .lanPolicy(let reason):
            return reason.description
        }
    }
}
