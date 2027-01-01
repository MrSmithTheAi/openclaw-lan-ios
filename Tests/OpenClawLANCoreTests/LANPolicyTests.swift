import XCTest
@testable import OpenClawLANCore

final class LANPolicyTests: XCTestCase {
    private func decision(
        host: String,
        addresses: [String] = [],
        port: Int = 18789,
        tls: Bool = true
    ) -> LANPolicy.Decision {
        LANPolicy.evaluate(host: host, resolvedAddresses: addresses, port: port, usesTLS: tls)
    }

    func testPrivateIPv4IsAllowed() {
        for host in ["192.168.1.10", "10.0.0.5", "172.16.4.9", "172.31.255.255"] {
            XCTAssertEqual(decision(host: host), .allow, "\(host) should be allowed")
        }
    }

    func testLoopbackIsAllowed() {
        XCTAssertEqual(decision(host: "127.0.0.1"), .allow)
        XCTAssertEqual(decision(host: "::1"), .allow)
    }

    func testPublicIPv4IsRejected() {
        for host in ["8.8.8.8", "1.1.1.1", "203.0.113.7", "172.32.0.1", "172.15.0.1"] {
            guard case .reject(.publicAddress) = decision(host: host) else {
                return XCTFail("\(host) should be rejected as public")
            }
        }
    }

    func testPublicIPv6IsRejected() {
        guard case .reject(.publicAddress) = decision(host: "2606:4700::1111") else {
            return XCTFail("public IPv6 should be rejected")
        }
    }

    func testPrivateIPv6IsAllowed() {
        XCTAssertEqual(decision(host: "fd00::1"), .allow)
        XCTAssertEqual(decision(host: "fe80::1"), .allow)
    }

    func testHostnameResolvingToPrivateAddressIsAllowed() {
        XCTAssertEqual(decision(host: "gateway.local", addresses: ["192.168.1.2"]), .allow)
    }

    func testHostnameResolvingToPublicAddressIsRejected() {
        guard case .reject(.publicAddress) = decision(host: "example.com", addresses: ["93.184.216.34"]) else {
            return XCTFail("public hostname should be rejected")
        }
    }

    func testHostnameMixingPublicAndPrivateIsRejected() {
        // A DNS answer that mixes local and public addresses is a rebinding shape.
        guard case .reject(.publicAddress) = decision(
            host: "sneaky.local",
            addresses: ["192.168.1.2", "93.184.216.34"]
        ) else {
            return XCTFail("mixed DNS answer should be rejected")
        }
    }

    func testUnresolvableHostnameIsRejected() {
        guard case .reject(.unresolvableHost) = decision(host: "nowhere.local", addresses: []) else {
            return XCTFail("unresolvable host should be rejected")
        }
    }

    func testPlaintextToLanHostIsRejected() {
        guard case .reject(.plaintextNotAllowed) = decision(host: "192.168.1.10", tls: false) else {
            return XCTFail("plaintext LAN connection should be rejected")
        }
    }

    func testPlaintextToLoopbackIsAllowed() {
        XCTAssertEqual(decision(host: "127.0.0.1", tls: false), .allow)
        XCTAssertEqual(decision(host: "::1", tls: false), .allow)
    }

    func testInvalidPortIsRejected() {
        guard case .reject(.invalidPort) = decision(host: "192.168.1.10", port: 0) else {
            return XCTFail("port 0 should be rejected")
        }
        guard case .reject(.invalidPort) = decision(host: "192.168.1.10", port: 70000) else {
            return XCTFail("port 70000 should be rejected")
        }
    }

    func testIPLiteralDetection() {
        XCTAssertTrue(LANPolicy.isIPLiteral("192.168.1.1"))
        XCTAssertTrue(LANPolicy.isIPLiteral("127.0.0.1"))
        XCTAssertTrue(LANPolicy.isIPLiteral("::1"))
        XCTAssertFalse(LANPolicy.isIPLiteral("gateway.local"))
        XCTAssertFalse(LANPolicy.isIPLiteral("999.1.1.1"))
        XCTAssertFalse(LANPolicy.isIPLiteral("1.2.3"))
    }

    func testBracketedIPv6HostIsHandled() {
        XCTAssertEqual(decision(host: "[fd00::1]"), .allow)
    }
}
