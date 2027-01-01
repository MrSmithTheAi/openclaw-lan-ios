import Foundation

/// Builds the signed payload for the Gateway `connect` frame.
///
/// The Gateway accepts v2 and v3. v3 additionally covers the client platform and
/// device family, so this client always uses v3.
///
/// Format (fields joined with `|`):
///   v3|deviceId|clientId|clientMode|role|scopes|signedAtMs|token|nonce|platform|deviceFamily
///
/// `platform` and `deviceFamily` are lowercased and trimmed. `scopes` are joined with
/// commas in the order requested. `token` is the empty string when no shared secret
/// is used.
public enum DeviceAuthPayload {
    public struct Parameters: Sendable {
        public var deviceId: String
        public var clientId: String
        public var clientMode: String
        public var role: String
        public var scopes: [String]
        public var signedAtMs: Int
        public var token: String?
        public var nonce: String
        public var platform: String?
        public var deviceFamily: String?

        public init(
            deviceId: String,
            clientId: String,
            clientMode: String,
            role: String,
            scopes: [String],
            signedAtMs: Int,
            token: String? = nil,
            nonce: String,
            platform: String? = nil,
            deviceFamily: String? = nil
        ) {
            self.deviceId = deviceId
            self.clientId = clientId
            self.clientMode = clientMode
            self.role = role
            self.scopes = scopes
            self.signedAtMs = signedAtMs
            self.token = token
            self.nonce = nonce
            self.platform = platform
            self.deviceFamily = deviceFamily
        }
    }

    /// Builds the v3 payload string.
    public static func buildV3(_ parameters: Parameters) -> String {
        let scopes = parameters.scopes.joined(separator: ",")
        let token = parameters.token ?? ""
        return [
            "v3",
            parameters.deviceId,
            parameters.clientId,
            parameters.clientMode,
            parameters.role,
            scopes,
            String(parameters.signedAtMs),
            token,
            parameters.nonce,
            normalizeMetadata(parameters.platform),
            normalizeMetadata(parameters.deviceFamily),
        ].joined(separator: "|")
    }

    /// Lowercases and trims optional client metadata, matching the Gateway.
    public static func normalizeMetadata(_ value: String?) -> String {
        guard let value else { return "" }
        return value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}

/// The `device` block of the `connect` frame.
public struct ConnectDevice: Codable, Sendable, Equatable {
    public var id: String
    public var publicKey: String
    public var signature: String
    public var signedAt: Int
    public var nonce: String

    public init(id: String, publicKey: String, signature: String, signedAt: Int, nonce: String) {
        self.id = id
        self.publicKey = publicKey
        self.signature = signature
        self.signedAt = signedAt
        self.nonce = nonce
    }
}
