import Foundation
import Security
import OpenClawLANCore

/// Keychain-backed storage for the device identity and device token.
///
/// The private key and the device token never leave the Keychain. Both are stored
/// with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, so they are not restored
/// to a different device and are not readable while the phone is locked.
public struct KeychainCredentialStore: CredentialStore {
    private let service: String
    private let accessGroup: String?

    public init(service: String = "ai.openclaw.lan-ios", accessGroup: String? = nil) {
        self.service = service
        self.accessGroup = accessGroup
    }

    // MARK: - CredentialStore

    public func loadIdentity() async throws -> DeviceIdentityRecord? {
        try load(account: "device-identity")
    }

    public func saveIdentity(_ record: DeviceIdentityRecord) async throws {
        try save(record, account: "device-identity")
    }

    public func loadToken(gatewayIdentifier: String, role: String) async throws -> DeviceTokenRecord? {
        try load(account: tokenAccount(gatewayIdentifier: gatewayIdentifier, role: role))
    }

    public func saveToken(_ record: DeviceTokenRecord) async throws {
        try save(record, account: tokenAccount(gatewayIdentifier: record.gatewayIdentifier, role: record.role))
    }

    public func clearToken(gatewayIdentifier: String, role: String) async throws {
        try delete(account: tokenAccount(gatewayIdentifier: gatewayIdentifier, role: role))
    }

    // MARK: - Account naming

    private func tokenAccount(gatewayIdentifier: String, role: String) -> String {
        "device-token|\(role)|\(gatewayIdentifier)"
    }

    // MARK: - Keychain primitives

    private func baseQuery(account: String) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return query
    }

    private func load<T: Decodable>(account: String) throws -> T? {
        var query = baseQuery(account: account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { return nil }
            return try JSONDecoder().decode(T.self, from: data)
        case errSecItemNotFound:
            return nil
        default:
            throw KeychainError.status(status)
        }
    }

    private func save<T: Encodable>(_ value: T, account: String) throws {
        let data = try JSONEncoder().encode(value)
        var query = baseQuery(account: account)

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw KeychainError.status(updateStatus)
        }

        query.merge(attributes) { _, new in new }
        let addStatus = SecItemAdd(query as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainError.status(addStatus)
        }
    }

    private func delete(account: String) throws {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainError.status(status)
        }
    }

    public enum KeychainError: Error, Equatable {
        case status(OSStatus)
    }
}
