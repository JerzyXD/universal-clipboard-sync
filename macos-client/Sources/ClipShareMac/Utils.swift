import Foundation
import CryptoKit

enum Hashing {
    /// SHA-256 от UTF-8 строки, hex (lowercase) — как в JVM-версии (MessageDigest).
    static func sha256Hex(_ string: String) -> String {
        let digest = SHA256.hash(data: Data(string.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}

enum AddressParser {
    /// Разбирает "host:port" (допускается префикс ws://). Возвращает (host, port).
    static func parse(_ address: String) -> (host: String, port: Int)? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "ws://", with: "")
        let parts = trimmed.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              let port = Int(parts[1].trimmingCharacters(in: .whitespaces)),
              !parts[0].trimmingCharacters(in: .whitespaces).isEmpty
        else { return nil }
        return (String(parts[0]), port)
    }
}
