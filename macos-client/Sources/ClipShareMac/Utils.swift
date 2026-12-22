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
    /// Разбирает "host:port" (допускаются префиксы ws:// и wss://).
    /// Поддерживает IPv6-адреса в скобках: "[::1]:8080" или "fd00::1%25lo0:8080".
    /// Возвращает (host, port).
    static func parse(_ address: String) -> (host: String, port: Int)? {
        var trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["wss://", "ws://"] where trimmed.hasPrefix(prefix) {
            trimmed = String(trimmed.dropFirst(prefix.count))
            break
        }

        // IPv6 в скобках: [::1]:8080
        if trimmed.hasPrefix("["), let closeBracket = trimmed.firstIndex(of: "]") {
            let host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeBracket])
            let afterBracket = trimmed.index(after: closeBracket)
            guard afterBracket < trimmed.endIndex, trimmed[afterBracket] == ":" else { return nil }
            let portString = String(trimmed[trimmed.index(after: afterBracket)...])
                .trimmingCharacters(in: .whitespaces)
            guard let port = Int(portString), port > 0, port <= 65535 else { return nil }
            return (host, port)
        }

        // Обычный host:port или IPv6 без скобок (последняя часть после ":" — порт)
        guard let lastColon = trimmed.lastIndex(of: ":") else { return nil }
        let host = String(trimmed[trimmed.startIndex..<lastColon])
            .trimmingCharacters(in: .whitespaces)
        let portString = String(trimmed[trimmed.index(after: lastColon)...])
            .trimmingCharacters(in: .whitespaces)
        guard !host.isEmpty, let port = Int(portString), port > 0, port <= 65535 else { return nil }
        return (host, port)
    }
}
