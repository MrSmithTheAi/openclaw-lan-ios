import Foundation

/// A stored device token plus the scopes it was granted.
///
/// The token is opaque and bound to this device and role. It is what lets the app
/// reconnect without re-pairing.
public struct DeviceTokenRecord: Codable, Sendable, Equatable {
    public var token: String
    public var scopes: [String]
    public var role: String
    public var gatewayIdentifier: String

    public init(token: String, scopes: [String], role: String, gatewayIdentifier: String) {
        self.token = token
        self.scopes = scopes
        self.role = role
        self.gatewayIdentifier = gatewayIdentifier
    }
}

/// Storage for the device identity and device token.
///
/// The iOS app implements this with the Keychain. The test suite uses an in-memory
/// implementation.
public protocol CredentialStore: Sendable {
    func loadIdentity() async throws -> DeviceIdentityRecord?
    func saveIdentity(_ record: DeviceIdentityRecord) async throws
    func loadToken(gatewayIdentifier: String, role: String) async throws -> DeviceTokenRecord?
    func saveToken(_ record: DeviceTokenRecord) async throws
    func clearToken(gatewayIdentifier: String, role: String) async throws
}

/// An in-memory credential store. Used by tests and by the command-line client.
public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var identity: DeviceIdentityRecord?
    private var tokens: [String: DeviceTokenRecord] = [:]

    public init(identity: DeviceIdentityRecord? = nil) {
        self.identity = identity
    }

    private func key(_ gatewayIdentifier: String, _ role: String) -> String {
        "\(gatewayIdentifier)|\(role)"
    }

    public func loadIdentity() async throws -> DeviceIdentityRecord? {
        lock.withLock { identity }
    }

    public func saveIdentity(_ record: DeviceIdentityRecord) async throws {
        lock.withLock { identity = record }
    }

    public func loadToken(gatewayIdentifier: String, role: String) async throws -> DeviceTokenRecord? {
        lock.withLock { tokens[key(gatewayIdentifier, role)] }
    }

    public func saveToken(_ record: DeviceTokenRecord) async throws {
        lock.withLock { tokens[key(record.gatewayIdentifier, record.role)] = record }
    }

    public func clearToken(gatewayIdentifier: String, role: String) async throws {
        lock.withLock { _ = tokens.removeValue(forKey: key(gatewayIdentifier, role)) }
    }
}
