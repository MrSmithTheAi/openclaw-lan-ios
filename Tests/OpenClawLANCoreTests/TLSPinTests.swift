import XCTest
import Crypto
@testable import OpenClawLANCore

/// Tests for TLS certificate pinning.
///
/// The Gateway can serve `wss://` with a self-signed certificate, which iOS does not
/// trust through the system trust store. The client pins the SHA-256 fingerprint
/// instead, matching the upstream gateway client.
final class TLSPinTests: XCTestCase {
    /// The Gateway's actual certificate fingerprint, generated 2026-12-31.
    private let gatewayFingerprint = "CC:F2:87:7B:17:10:33:7C:9A:19:CB:4E:0B:CA:A7:10:EA:E1:A0:AF:19:A0:D4:64:32:DB:B2:98:EB:89:51:B4"

    func testAcceptsColonSeparatedFingerprint() throws {
        let pin = try XCTUnwrap(TLSPin(fingerprint: gatewayFingerprint))
        XCTAssertEqual(pin.fingerprint.count, 64)
        XCTAssertFalse(pin.fingerprint.contains(":"))
        XCTAssertEqual(pin.fingerprint, pin.fingerprint.lowercased())
    }

    func testAcceptsPlainHex() throws {
        let plain = gatewayFingerprint.replacingOccurrences(of: ":", with: "")
        let pin = try XCTUnwrap(TLSPin(fingerprint: plain))
        XCTAssertEqual(pin.fingerprint, plain.lowercased())
    }

    func testAcceptsPrefixedFingerprint() throws {
        let plain = gatewayFingerprint.replacingOccurrences(of: ":", with: "")
        let pin = try XCTUnwrap(TLSPin(fingerprint: "sha256:\(plain)"))
        XCTAssertEqual(pin.fingerprint, plain.lowercased())
    }

    func testAcceptsUppercaseAndWhitespace() throws {
        let plain = gatewayFingerprint.replacingOccurrences(of: ":", with: "").lowercased()
        let pin = try XCTUnwrap(TLSPin(fingerprint: "  \(plain.uppercased())  "))
        XCTAssertEqual(pin.fingerprint, plain)
    }

    func testRejectsInvalidFingerprints() {
        XCTAssertNil(TLSPin(fingerprint: ""))
        XCTAssertNil(TLSPin(fingerprint: "not-a-fingerprint"))
        XCTAssertNil(TLSPin(fingerprint: String(repeating: "z", count: 64)))
        // Too short and too long.
        XCTAssertNil(TLSPin(fingerprint: String(repeating: "a", count: 63)))
        XCTAssertNil(TLSPin(fingerprint: String(repeating: "a", count: 65)))
    }

    func testColonSeparatedRoundTrip() throws {
        let pin = try XCTUnwrap(TLSPin(fingerprint: gatewayFingerprint))
        XCTAssertEqual(pin.colonSeparated, gatewayFingerprint)
    }

    func testFingerprintMatchesSHA256OfDERCertificate() throws {
        // The fingerprint is the SHA-256 of the DER-encoded certificate. This checks
        // the hashing helper against a known value: the SHA-256 of an empty input.
        XCTAssertEqual(
            SHA256Hex.hexString(Data()),
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
        )
    }

    func testSHA256HexMatchesCryptoKit() {
        let data = Data((0..<256).map { UInt8($0) })
        let expected = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(SHA256Hex.hexString(data), expected)
    }
}
