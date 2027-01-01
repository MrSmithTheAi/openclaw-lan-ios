import Foundation
import Crypto

/// SHA-256 of raw bytes, as lowercase hex.
///
/// Kept in the core so fingerprinting works identically on every platform.
public enum SHA256Hex {
    public static func hexString(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
