import Foundation

/// Local-network enforcement.
///
/// The app is LAN-only by design: it refuses to connect to anything that is not a
/// private local address, and it refuses plaintext WebSocket to a non-loopback host.
///
/// The rules are deliberately conservative:
///   * the host must resolve to a private (RFC1918), loopback, or link-local address;
///   * a hostname that resolves to any public address is rejected outright;
///   * a public IP literal is rejected;
///   * `ws://` (plaintext) is only allowed to loopback addresses.
///
/// Public addresses are rejected even when a public DNS name resolves to a private
/// address, because a DNS answer can change between the check and the connection.
/// The caller resolves the host and passes the resolved addresses in, so the check
/// applies to what will actually be connected to.
public enum LANPolicy {
    public enum Decision: Equatable, Sendable {
        case allow
        case reject(LANPolicyError)
    }

    public enum LANPolicyError: Error, Equatable, Sendable, CustomStringConvertible {
        case publicAddress(String)
        case publicHostname(String)
        case plaintextNotAllowed(String)
        case unresolvableHost(String)
        case invalidPort(Int)

        public var description: String {
            switch self {
            case .publicAddress(let host):
                return "Refusing to connect to public address \(host). This app only connects to devices on your local network."
            case .publicHostname(let host):
                return "Refusing to connect to \(host). This app only connects to devices on your local network."
            case .plaintextNotAllowed(let host):
                return "Refusing an unencrypted connection to \(host). Use a local TLS endpoint or connect over loopback."
            case .unresolvableHost(let host):
                return "Could not resolve \(host) to a local address."
            case .invalidPort(let port):
                return "Invalid port \(port)."
            }
        }
    }

    /// Checks a resolved endpoint against the LAN-only policy.
    ///
    /// - Parameters:
    ///   - host: the host the user entered (hostname or IP literal).
    ///   - resolvedAddresses: the addresses the host resolved to.
    ///   - port: the TCP port.
    ///   - usesTLS: whether the connection is TLS (`wss`/`https`).
    public static func evaluate(
        host: String,
        resolvedAddresses: [String],
        port: Int,
        usesTLS: Bool
    ) -> Decision {
        guard (1...65535).contains(port) else {
            return .reject(.invalidPort(port))
        }

        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedHost.isEmpty else {
            return .reject(.unresolvableHost(trimmedHost))
        }

        // A bare IPv6 literal arrives with brackets from URL parsing.
        let bareHost = trimmedHost
            .trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            .lowercased()

        if isIPLiteral(bareHost) {
            guard isPrivateAddress(bareHost) else {
                return .reject(.publicAddress(bareHost))
            }
            if !usesTLS && !isLoopbackAddress(bareHost) {
                return .reject(.plaintextNotAllowed(bareHost))
            }
            return .allow
        }

        // A hostname must resolve to at least one local address, and every resolved
        // address must be local. A hostname that mixes public and private answers is
        // rejected: that is a DNS rebinding shape.
        guard !resolvedAddresses.isEmpty else {
            return .reject(.unresolvableHost(trimmedHost))
        }
        for address in resolvedAddresses {
            guard isPrivateAddress(address) else {
                return .reject(.publicAddress(address))
            }
        }

        // Plaintext to a non-loopback LAN host is refused: traffic on an untrusted
        // wireless network must be encrypted.
        if !usesTLS && !resolvedAddresses.allSatisfy(isLoopbackAddress) {
            return .reject(.plaintextNotAllowed(trimmedHost))
        }

        return .allow
    }

    // MARK: - Address classification

    /// True when the string is an IPv4 or IPv6 literal (not a hostname).
    public static func isIPLiteral(_ value: String) -> Bool {
        if value.contains(":") {
            return isIPv6Literal(value)
        }
        let parts = value.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return false }
        for part in parts {
            guard !part.isEmpty, part.count <= 3, part.allSatisfy(\.isNumber) else { return false }
            guard let number = Int(part), number <= 255 else { return false }
        }
        return true
    }

    /// True for loopback addresses (127.0.0.0/8, ::1).
    public static func isLoopbackAddress(_ address: String) -> Bool {
        let value = address.lowercased()
        if value == "::1" { return true }
        if value.hasPrefix("127.") {
            let parts = value.split(separator: ".")
            guard parts.count == 4, let first = Int(parts[0]), first == 127 else { return false }
            return parts.dropFirst().allSatisfy { Int($0).map { $0 <= 255 } ?? false }
        }
        return false
    }

    /// True for RFC1918 private ranges, CGNAT, and IPv6 unique-local addresses.
    public static func isPrivateAddress(_ address: String) -> Bool {
        let value = address.lowercased()
        if isLoopbackAddress(value) { return true }

        if isIPv6Literal(value) {
            // fe80::/10 link-local
            if value.hasPrefix("fe8") || value.hasPrefix("fe9") || value.hasPrefix("fea") || value.hasPrefix("feb") {
                return true
            }
            // fc00::/7 unique-local
            if value.hasPrefix("fc") || value.hasPrefix("fd") {
                return true
            }
            return false
        }

        let parts = value.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4 else { return false }
        switch parts[0] {
        case 10:
            return true
        case 172:
            return parts[1] >= 16 && parts[1] <= 31
        case 192:
            return parts[1] == 168
        case 100:
            // CGNAT 100.64.0.0/10
            return parts[1] >= 64 && parts[1] <= 127
        case 169:
            // link-local 169.254.0.0/16
            return parts[1] == 254
        default:
            return false
        }
    }

    private static func isIPv6Literal(_ value: String) -> Bool {
        guard value.contains(":") else { return false }
        let allowed = CharacterSet(charactersIn: "0123456789abcdefABCDEF:.")
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }
}
