import Foundation

/// A Gateway setup code.
///
/// OpenClaw setup codes are base64-encoded JSON. They carry everything a client needs
/// to connect and pair in one step: the gateway URL, a short-lived bootstrap token,
/// an expiry, and the TLS certificate fingerprint.
///
/// Decoding a setup code is the easiest way to configure the app, because the
/// fingerprint comes with it. That means the app never has to be told to trust an
/// unknown certificate.
public struct SetupCode: Equatable, Sendable {
    public let url: URL
    public let bootstrapToken: String
    public let expiresAtMs: Int
    public let tlsFingerprint: String?

    public init(url: URL, bootstrapToken: String, expiresAtMs: Int, tlsFingerprint: String?) {
        self.url = url
        self.bootstrapToken = bootstrapToken
        self.expiresAtMs = expiresAtMs
        self.tlsFingerprint = tlsFingerprint
    }

    /// Decodes a setup code.
    public init?(string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        guard let data = Self.decodeBase64(trimmed),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        guard let urlString = object["url"] as? String,
              let url = URL(string: urlString),
              let bootstrapToken = object["bootstrapToken"] as? String,
              !bootstrapToken.isEmpty else {
            return nil
        }

        let expiresAtMs = (object["expiresAtMs"] as? NSNumber)?.intValue ?? 0

        // The fingerprint may be raw hex or colon separated.
        var fingerprint: String?
        if let raw = object["tlsFingerprint"] as? String, !raw.isEmpty {
            fingerprint = TLSPin.normalize(raw)
        }

        self.url = url
        self.bootstrapToken = bootstrapToken
        self.expiresAtMs = expiresAtMs
        self.tlsFingerprint = fingerprint
    }

    /// True when the code has expired.
    public func isExpired(now: Date = Date()) -> Bool {
        guard expiresAtMs > 0 else { return false }
        return Int(now.timeIntervalSince1970 * 1000) >= expiresAtMs
    }

    /// Decodes standard or URL-safe base64, with or without padding.
    ///
    /// Setup codes are emitted without padding, so `Data(base64Encoded:)` alone
    /// rejects them.
    private static func decodeBase64(_ value: String) -> Data? {
        var normalized = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = normalized.count % 4
        if remainder > 0 {
            normalized += String(repeating: "=", count: 4 - remainder)
        }
        return Data(base64Encoded: normalized)
    }

    /// The endpoint this code describes, with the TLS pin when one is included.
    public var endpoint: GatewayEndpoint {
        let host = url.host ?? ""
        let port = url.port ?? (url.scheme == "wss" ? 443 : 80)
        let usesTLS = url.scheme == "wss" || url.scheme == "https"
        let pin = tlsFingerprint.flatMap { TLSPin(fingerprint: $0) }
        return GatewayEndpoint(
            host: host,
            port: port,
            usesTLS: usesTLS,
            path: url.path == "/" ? "" : url.path,
            // The bootstrap token pairs the device; it is not the shared gateway secret.
            bootstrapToken: bootstrapToken,
            tlsPin: pin
        )
    }
}
