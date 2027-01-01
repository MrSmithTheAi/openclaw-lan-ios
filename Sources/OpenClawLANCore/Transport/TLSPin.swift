import Foundation

/// A pinned TLS certificate fingerprint.
///
/// The OpenClaw Gateway can serve `wss://` with a self-signed certificate. iOS will
/// not trust that certificate through the normal system trust store, so a client that
/// wants to talk to a self-signed Gateway must pin the certificate instead.
///
/// The upstream gateway client does exactly this: it turns off system trust
/// verification and then compares the SHA-256 fingerprint of the peer certificate
/// against a pinned value. A mismatch fails the connection.
///
/// This type is platform independent so the core builds and tests on Linux. The
/// platform specific certificate handling lives in `CertificateValidator`.
public struct TLSPin: Equatable, Sendable {
    /// The expected fingerprint, as 64 lowercase hex characters.
    public let fingerprint: String

    /// Creates a pin from a fingerprint string.
    ///
    /// Accepts the forms Apple and OpenSSL print:
    /// - `CC:F2:87:...` (colon separated)
    /// - `CCF287...` (plain hex)
    /// - `sha256:CCF287...` (prefixed)
    public init?(fingerprint: String) {
        guard let normalized = TLSPin.normalize(fingerprint) else { return nil }
        self.fingerprint = normalized
    }

    /// Normalizes a fingerprint string to 64 lowercase hex characters.
    public static func normalize(_ value: String) -> String? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.lowercased().hasPrefix("sha256:") {
            text = String(text.dropFirst("sha256:".count))
        }
        text = text.replacingOccurrences(of: ":", with: "")
        text = text.lowercased()

        guard text.count == 64, text.allSatisfy({ $0.isHexDigit }) else { return nil }
        return text
    }

    /// The fingerprint formatted the way OpenSSL prints it.
    public var colonSeparated: String {
        stride(from: 0, to: fingerprint.count, by: 2)
            .map { offset -> String in
                let start = fingerprint.index(fingerprint.startIndex, offsetBy: offset)
                let end = fingerprint.index(start, offsetBy: 2)
                return String(fingerprint[start..<end]).uppercased()
            }
            .joined(separator: ":")
    }
}
