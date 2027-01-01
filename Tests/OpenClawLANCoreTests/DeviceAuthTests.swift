import XCTest
import Crypto
@testable import OpenClawLANCore

final class DeviceAuthPayloadTests: XCTestCase {
    func testV3PayloadLayoutMatchesGatewayContract() {
        let payload = DeviceAuthPayload.buildV3(
            DeviceAuthPayload.Parameters(
                deviceId: "abc123",
                clientId: "openclaw-ios",
                clientMode: "ui",
                role: "operator",
                scopes: ["operator.read", "operator.write"],
                signedAtMs: 1737264000000,
                token: "secret",
                nonce: "nonce-1",
                platform: "iOS",
                deviceFamily: "iPhone"
            )
        )

        XCTAssertEqual(
            payload,
            "v3|abc123|openclaw-ios|ui|operator|operator.read,operator.write|1737264000000|secret|nonce-1|ios|iphone"
        )
    }

    func testEmptyTokenBecomesEmptyField() {
        let payload = DeviceAuthPayload.buildV3(
            DeviceAuthPayload.Parameters(
                deviceId: "d",
                clientId: "c",
                clientMode: "ui",
                role: "operator",
                scopes: [],
                signedAtMs: 1,
                token: nil,
                nonce: "n",
                platform: nil,
                deviceFamily: nil
            )
        )
        XCTAssertEqual(payload, "v3|d|c|ui|operator||1||n||")
    }

    func testMetadataIsLowercasedAndTrimmed() {
        XCTAssertEqual(DeviceAuthPayload.normalizeMetadata("  iOS  "), "ios")
        XCTAssertEqual(DeviceAuthPayload.normalizeMetadata(nil), "")
        XCTAssertEqual(DeviceAuthPayload.normalizeMetadata("IPHONE"), "iphone")
    }

    func testScopeOrderIsPreserved() {
        let payload = DeviceAuthPayload.buildV3(
            DeviceAuthPayload.Parameters(
                deviceId: "d",
                clientId: "c",
                clientMode: "ui",
                role: "operator",
                scopes: ["operator.write", "operator.read"],
                signedAtMs: 1,
                token: nil,
                nonce: "n"
            )
        )
        XCTAssertTrue(payload.contains("operator.write,operator.read"))
    }
}

final class DeviceIdentityTests: XCTestCase {
    func testDeviceIdIsSha256OfRawPublicKey() {
        let identity = DeviceIdentity(privateKey: Curve25519.Signing.PrivateKey())

        let expected = SHA256Hex.hexString(identity.publicKeyRaw)
        XCTAssertEqual(identity.deviceId, expected)
        XCTAssertEqual(identity.deviceId.count, 64)
        XCTAssertTrue(identity.deviceId.allSatisfy { $0.isHexDigit && !$0.isUppercase })
    }

    func testPublicKeyIsBase64URLWithoutPadding() {
        let identity = DeviceIdentity(privateKey: Curve25519.Signing.PrivateKey())
        XCTAssertFalse(identity.publicKeyBase64URL.contains("="))
        XCTAssertFalse(identity.publicKeyBase64URL.contains("+"))
        XCTAssertFalse(identity.publicKeyBase64URL.contains("/"))
        XCTAssertEqual(Base64URL.decode(identity.publicKeyBase64URL)?.count, 32)
    }

    func testSignatureVerifiesWithPublicKey() throws {
        let identity = DeviceIdentity(privateKey: Curve25519.Signing.PrivateKey())
        let payload = "v3|test|payload"
        let signature = try identity.sign(payload: payload)

        let signatureData = try XCTUnwrap(Base64URL.decode(signature))
        let publicKey = try Curve25519.Signing.PublicKey(rawRepresentation: identity.publicKeyRaw)
        XCTAssertTrue(publicKey.isValidSignature(signatureData, for: Data(payload.utf8)))
    }

    func testIdentityRoundTripsThroughRecord() throws {
        let identity = DeviceIdentity(privateKey: Curve25519.Signing.PrivateKey())
        let record = DeviceIdentityRecord(identity: identity, createdAtMs: 42)

        let restored = try record.makeIdentity()
        XCTAssertEqual(restored.deviceId, identity.deviceId)
        XCTAssertEqual(restored.publicKeyBase64URL, identity.publicKeyBase64URL)
        XCTAssertEqual(restored.privateKeyRaw, identity.privateKeyRaw)
    }

    func testCorruptRecordIsRejected() {
        let identity = DeviceIdentity(privateKey: Curve25519.Signing.PrivateKey())
        var record = DeviceIdentityRecord(identity: identity, createdAtMs: 1)
        record.deviceId = String(repeating: "0", count: 64)

        XCTAssertThrowsError(try record.makeIdentity()) { error in
            XCTAssertEqual(error as? DeviceIdentityError, .corruptRecord)
        }
    }

    func testBase64URLRoundTrip() {
        let data = Data((0..<255).map { UInt8($0) })
        let encoded = Base64URL.encode(data)
        XCTAssertEqual(Base64URL.decode(encoded), data)
    }
}

/// Local SHA-256 helper so the test asserts the contract independently of the
/// implementation's own hex formatting.
enum SHA256Hex {
    static func hexString(_ data: Data) -> String {
        SHA256.hash(data: data).map { byte in
            let hex = String(byte, radix: 16)
            return hex.count == 1 ? "0" + hex : hex
        }.joined()
    }
}
