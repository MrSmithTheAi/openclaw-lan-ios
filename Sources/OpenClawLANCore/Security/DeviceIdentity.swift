import Foundation
@preconcurrency import Crypto

/// A device identity used for OpenClaw Gateway pairing.
///
/// The Gateway derives and checks `deviceId` as:
///   sha256(raw 32-byte Ed25519 public key) -> lowercase hex
///
/// and verifies the connect signature over the v3 payload string. The public key is
/// sent as base64url of the raw 32 bytes, and the signature as base64url of the raw
/// 64-byte Ed25519 signature.
public struct DeviceIdentity: Sendable, Equatable {
    /// Lowercase hex SHA-256 of the raw Ed25519 public key.
    public let deviceId: String
    /// Raw 32-byte Ed25519 public key.
    public let publicKeyRaw: Data
    /// CryptoKit private key handle (never leaves the device).
    public let privateKey: Curve25519.Signing.PrivateKey

    public static func == (lhs: DeviceIdentity, rhs: DeviceIdentity) -> Bool {
        lhs.deviceId == rhs.deviceId && lhs.publicKeyRaw == rhs.publicKeyRaw
    }

    public init(privateKey: Curve25519.Signing.PrivateKey) {
        self.privateKey = privateKey
        let raw = privateKey.publicKey.rawRepresentation
        self.publicKeyRaw = raw
        self.deviceId = DeviceIdentity.fingerprint(publicKeyRaw: raw)
    }

    public init(rawPrivateKey: Data) throws {
        self.privateKey = try Curve25519.Signing.PrivateKey(rawRepresentation: rawPrivateKey)
        let raw = privateKey.publicKey.rawRepresentation
        self.publicKeyRaw = raw
        self.deviceId = DeviceIdentity.fingerprint(publicKeyRaw: raw)
    }

    /// sha256 over the raw 32-byte public key, lowercase hex.
    public static func fingerprint(publicKeyRaw: Data) -> String {
        SHA256.hash(data: publicKeyRaw).map { String(format: "%02x", $0) }.joined()
    }

    /// base64url of the raw public key (no padding).
    public var publicKeyBase64URL: String {
        Base64URL.encode(publicKeyRaw)
    }

    /// Signs the payload with the device private key, returning base64url bytes.
    public func sign(payload: String) throws -> String {
        let signature = try privateKey.signature(for: Data(payload.utf8))
        return Base64URL.encode(signature)
    }

    /// Raw private key bytes, for persisting in the Keychain.
    public var privateKeyRaw: Data {
        privateKey.rawRepresentation
    }
}

/// The bytes of a device identity as stored on disk.
public struct DeviceIdentityRecord: Codable, Sendable, Equatable {
    public var deviceId: String
    public var publicKeyBase64URL: String
    public var privateKeyBase64URL: String
    public var createdAtMs: Int

    public init(deviceId: String, publicKeyBase64URL: String, privateKeyBase64URL: String, createdAtMs: Int) {
        self.deviceId = deviceId
        self.publicKeyBase64URL = publicKeyBase64URL
        self.privateKeyBase64URL = privateKeyBase64URL
        self.createdAtMs = createdAtMs
    }

    public init(identity: DeviceIdentity, createdAtMs: Int) {
        self.deviceId = identity.deviceId
        self.publicKeyBase64URL = identity.publicKeyBase64URL
        self.privateKeyBase64URL = Base64URL.encode(identity.privateKeyRaw)
        self.createdAtMs = createdAtMs
    }

    /// Rebuilds the identity, verifying the stored fingerprint still matches the key.
    public func makeIdentity() throws -> DeviceIdentity {
        guard let privateKeyData = Base64URL.decode(privateKeyBase64URL) else {
            throw DeviceIdentityError.corruptRecord
        }
        let identity = try DeviceIdentity(rawPrivateKey: privateKeyData)
        guard identity.deviceId == deviceId,
              identity.publicKeyBase64URL == publicKeyBase64URL else {
            throw DeviceIdentityError.corruptRecord
        }
        return identity
    }
}

public enum DeviceIdentityError: Error, Equatable {
    case corruptRecord
    case generationFailed
}

/// Base64url without padding, matching Node's `Buffer.toString("base64url")`.
public enum Base64URL {
    public static func encode(_ data: Data) -> String {
        var encoded = data.base64EncodedString()
        while encoded.hasSuffix("=") {
            encoded.removeLast()
        }
        return encoded
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
    }

    public static func decode(_ string: String) -> Data? {
        guard !string.isEmpty else { return nil }
        var normalized = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder > 0 {
            normalized += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: normalized)
    }
}
