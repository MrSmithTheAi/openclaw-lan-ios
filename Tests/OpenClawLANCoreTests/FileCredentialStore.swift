import Foundation
import Crypto
@testable import OpenClawLANCore

/// A credential store that persists to disk, so a device identity survives across
/// test runs and process restarts.
///
/// The live Gateway tests each create a client. Without a persisted identity every
/// run looks like a new device and needs its own pairing approval. Sharing one
/// identity means a single approval covers every test.
final class FileCredentialStore: CredentialStore, @unchecked Sendable {
    private let directory: URL
    private let lock = NSLock()

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.temporaryDirectory
                .appendingPathComponent("openclaw-lan-ios-test", isDirectory: true)
            try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            self.directory = base
        }
    }

    private func url(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    private func read<T: Decodable>(_ name: String, as type: T.Type) -> T? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private func write<T: Encodable>(_ value: T, to name: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url(name))
    }

    func loadIdentity() async throws -> DeviceIdentityRecord? {
        read("identity.json", as: DeviceIdentityRecord.self)
    }

    func saveIdentity(_ record: DeviceIdentityRecord) async throws {
        write(record, to: "identity.json")
    }

    func loadToken(gatewayIdentifier: String, role: String) async throws -> DeviceTokenRecord? {
        read("token-\(role).json", as: DeviceTokenRecord.self)
    }

    func saveToken(_ record: DeviceTokenRecord) async throws {
        write(record, to: "token-\(record.role).json")
    }

    func clearToken(gatewayIdentifier: String, role: String) async throws {
        lock.withLock {
            try? FileManager.default.removeItem(at: url("token-\(role).json"))
        }
    }
}
