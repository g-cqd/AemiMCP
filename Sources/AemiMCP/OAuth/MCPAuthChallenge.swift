public import Foundation

/// Parsed `WWW-Authenticate: Bearer …` challenge from a `401` or `403` MCP response (RFC 6750 §3, RFC 9728 §5.1).
public struct MCPAuthChallenge: Sendable, Equatable {
    public var resourceMetadata: URL?
    public var scope: String?
    public var error: String?

    public init(resourceMetadata: URL? = nil, scope: String? = nil, error: String? = nil) {
        self.resourceMetadata = resourceMetadata
        self.scope = scope
        self.error = error
    }

    public init?(header: String) {
        let trimmed = header.trimmingCharacters(in: .whitespaces)
        guard trimmed.lowercased().hasPrefix("bearer"), trimmed.count == 6 || trimmed.dropFirst(6).first == " " else {
            return nil
        }
        let parameters = Self.parameters(String(trimmed.dropFirst(6)))
        self.init(
            resourceMetadata: parameters["resource_metadata"].flatMap(URL.init(string:)),
            scope: parameters["scope"],
            error: parameters["error"]
        )
    }

    private static func parameters(_ text: String) -> [String: String] {
        var found: [String: String] = [:]
        var rest = Substring(text)
        while true {
            rest = rest.drop { $0 == " " || $0 == "," }
            guard let equals = rest.firstIndex(of: "=") else { return found }
            let name = rest[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            rest = rest[rest.index(after: equals)...].drop { $0 == " " }
            var value = ""
            if rest.first == "\"" {
                rest = rest.dropFirst()
                while let character = rest.first, character != "\"" {
                    if character == "\\", let escaped = rest.dropFirst().first {
                        value.append(escaped)
                        rest = rest.dropFirst(2)
                    } else {
                        value.append(character)
                        rest = rest.dropFirst()
                    }
                }
                rest = rest.dropFirst()
            } else {
                let end = rest.firstIndex(of: ",") ?? rest.endIndex
                value = rest[..<end].trimmingCharacters(in: .whitespaces)
                rest = rest[end...]
            }
            if !name.isEmpty { found[name] = value }
        }
    }
}
