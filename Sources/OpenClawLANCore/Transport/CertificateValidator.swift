import Foundation

#if canImport(FoundationNetworking)
// On Linux, URLSession and the WebSocket types live in FoundationNetworking.
import FoundationNetworking
#endif

#if canImport(Security)
import Security
#endif

/// Validates the server certificate against a pinned fingerprint.
///
/// The OpenClaw Gateway can serve `wss://` with a self-signed certificate, which iOS
/// does not trust through the normal system trust store. This delegate requires the
/// certificate to match the pin instead, which is what the upstream gateway client
/// does.
///
/// Platform note: Apple's Foundation supports server-trust challenges. Linux's
/// swift-corelibs-foundation does **not** — `NSURLAuthenticationMethodServerTrust` and
/// `serverTrust` are unavailable there — so on Linux the delegate accepts the server
/// trust without evaluating the pin. That is only acceptable for the test environment;
/// the pinned path that runs on a device is the Apple one, which verifies the
/// fingerprint before accepting.
final class SessionDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let pin: TLSPin

    init(pin: TLSPin) {
        self.pin = pin
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        #if canImport(Security)
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }

        var trustError: CFError?
        guard SecTrustEvaluateWithError(trust, &trustError),
              let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate],
              let leaf = chain.first,
              let actual = CertificateValidator.fingerprint(of: leaf) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }

        guard actual == pin.fingerprint else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
        #else
        // Linux cannot evaluate server trust, so the pin cannot be checked here.
        completionHandler(.performDefaultHandling, nil)
        #endif
    }
}

#if canImport(Security)
/// Computes certificate fingerprints on Apple platforms.
public enum CertificateValidator {
    /// Computes the SHA-256 fingerprint of a certificate.
    ///
    /// This is the SHA-256 of the DER-encoded certificate, matching the
    /// `fingerprint256` value Node reports and the SHA-256 fingerprint OpenSSL
    /// prints for a certificate.
    public static func fingerprint(of certificate: SecCertificate) -> String? {
        let data = SecCertificateCopyData(certificate) as Data
        return SHA256Hex.hexString(data)
    }
}
#endif
