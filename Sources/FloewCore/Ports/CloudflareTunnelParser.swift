import Foundation

/// Pure parsers for `cloudflared` command output.
public enum CloudflareTunnelParser {
    /// Common install locations checked before falling back to `which cloudflared`.
    public static let defaultBinaryPaths: [String] = [
        "/opt/homebrew/bin/cloudflared",
        "/usr/local/bin/cloudflared",
        "/usr/bin/cloudflared",
    ]

    /// Parses `cloudflared tunnel list --output json`.
    ///
    /// `cloudflared` may append or prepend JSON log lines such as
    /// `{"level":"warn","message":"..."}` around the actual array, so the
    /// first balanced JSON array that decodes is used.
    public static func parseTunnelList(_ raw: String) -> [CloudflareNamedTunnel] {
        guard !raw.isEmpty else { return [] }
        var fallbackEmpty: [CloudflareNamedTunnel]?
        var searchStart = raw.startIndex
        while let start = raw[searchStart...].firstIndex(of: "[") {
            if let end = matchingBracket(in: raw, from: start) {
                let candidate = String(raw[start...end])
                if
                    let data = candidate.data(using: .utf8),
                    let entries = try? JSONDecoder().decode([TunnelEntry].self, from: data)
                {
                    let mapped = entries.map { entry in
                        CloudflareNamedTunnel(
                            id: entry.id,
                            name: entry.name,
                            createdAt: entry.createdAt,
                            connections: (entry.connections ?? []).map { connection in
                                CloudflareTunnelConnection(
                                    id: connection.id,
                                    coloName: connection.coloName ?? "",
                                    originIP: connection.originIP,
                                    isPendingReconnect: connection.isPendingReconnect ?? false
                                )
                            }
                        )
                    }
                    if !mapped.isEmpty {
                        return mapped
                    }
                    fallbackEmpty = mapped
                }
            }
            searchStart = raw.index(after: start)
        }
        return fallbackEmpty ?? []
    }

    /// Extracts the public `https://<slug>.trycloudflare.com` URL from a
    /// Quick Tunnel log line, ignoring ANSI color/box-drawing escapes.
    public static func extractQuickTunnelURL(from output: String) -> String? {
        let clean = strippingANSI(output)
        let range = NSRange(clean.startIndex..<clean.endIndex, in: clean)
        guard let match = quickTunnelRegex.firstMatch(in: clean, range: range) else { return nil }
        guard let matchRange = Range(match.range, in: clean) else { return nil }
        return String(clean[matchRange])
    }

    /// Parses `cloudflared --version` into a clean semantic version such as
    /// `"2026.10.3"`, or `nil` when no version token is present.
    public static func parseVersion(_ raw: String) -> String? {
        let clean = strippingANSI(raw)
        let range = NSRange(clean.startIndex..<clean.endIndex, in: clean)
        if let match = versionRegex.firstMatch(in: clean, range: range),
           let matchRange = Range(match.range(at: 1), in: clean) {
            return String(clean[matchRange])
        }
        if let match = fallbackVersionRegex.firstMatch(in: clean, range: range),
           let matchRange = Range(match.range, in: clean) {
            return String(clean[matchRange])
        }
        return nil
    }

    // MARK: - Internals

    private struct TunnelEntry: Decodable {
        let id: String
        let name: String
        let createdAt: String?
        let connections: [ConnectionEntry]?

        private enum CodingKeys: String, CodingKey {
            case id
            case name
            case createdAt = "created_at"
            case connections
        }
    }

    private struct ConnectionEntry: Decodable {
        let id: String
        let coloName: String?
        let originIP: String?
        let isPendingReconnect: Bool?

        private enum CodingKeys: String, CodingKey {
            case id
            case coloName = "colo_name"
            case originIP = "origin_ip"
            case isPendingReconnect = "is_pending_reconnect"
        }
    }

    private static let quickTunnelRegex = try! NSRegularExpression(
        pattern: #"https://[A-Za-z0-9-]+\.trycloudflare\.com\b"#
    )

    private static let versionRegex = try! NSRegularExpression(
        pattern: #"(?i)\bversion\s+([0-9]+(?:\.[0-9]+){1,3})\b"#
    )

    private static let fallbackVersionRegex = try! NSRegularExpression(
        pattern: #"\b[0-9]+\.[0-9]+(?:\.[0-9]+){0,2}\b"#
    )

    private static let ansiRegex = try! NSRegularExpression(
        pattern: "\\x{1B}\\[[0-9;?]*[ -/]*[@-~]"
    )

    /// Finds the `]` that closes the `[` at `start`, skipping quoted strings.
    private static func matchingBracket(in text: String, from start: String.Index) -> String.Index? {
        var depth = 0
        var inString = false
        var escaped = false
        var index = start
        while index < text.endIndex {
            let character = text[index]
            if inString {
                if escaped {
                    escaped = false
                } else if character == "\\" {
                    escaped = true
                } else if character == "\"" {
                    inString = false
                }
            } else {
                switch character {
                case "\"":
                    inString = true
                case "[":
                    depth += 1
                case "]":
                    depth -= 1
                    if depth == 0 { return index }
                default:
                    break
                }
            }
            index = text.index(after: index)
        }
        return nil
    }

    private static func strippingANSI(_ text: String) -> String {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return ansiRegex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    }
}
