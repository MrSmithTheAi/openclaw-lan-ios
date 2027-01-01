import Foundation

#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Resolves a hostname to IP addresses.
///
/// Used by the LAN-only policy: the check must apply to the addresses that will
/// actually be connected to, not only to the name the user typed.
public struct HostResolver: Sendable {
    public init() {}

    /// Resolves the host to IPv4 and IPv6 addresses.
    public func resolve(_ host: String) async -> [String] {
        let trimmed = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if LANPolicy.isIPLiteral(trimmed) {
            return [trimmed]
        }

        var hints = addrinfo(
            ai_flags: AI_ADDRCONFIG,
            ai_family: AF_UNSPEC,
            ai_socktype: Int32(SOCK_STREAM.rawValue),
            ai_protocol: 0,
            ai_addrlen: 0,
            ai_addr: nil,
            ai_canonname: nil,
            ai_next: nil
        )

        var result: UnsafeMutablePointer<addrinfo>?
        let status = getaddrinfo(trimmed, nil, &hints, &result)
        guard status == 0, let first = result else {
            return []
        }
        defer { freeaddrinfo(first) }

        var addresses: [String] = []
        var cursor: UnsafeMutablePointer<addrinfo>? = first
        while let entry = cursor {
            let address = Self.describe(entry)
            if !address.isEmpty {
                addresses.append(address)
            }
            cursor = entry.pointee.ai_next
        }
        return addresses
    }

    /// Formats one address as a numeric IP string.
    private static func describe(_ entry: UnsafeMutablePointer<addrinfo>) -> String {
        guard let address = entry.pointee.ai_addr else { return "" }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let status = getnameinfo(
            address,
            entry.pointee.ai_addrlen,
            &host,
            socklen_t(host.count),
            nil,
            0,
            NI_NUMERICHOST
        )
        guard status == 0 else { return "" }
        let bytes = host.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
