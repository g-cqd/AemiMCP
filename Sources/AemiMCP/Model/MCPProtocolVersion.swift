/// The Model Context Protocol versions spoken by both server and client.
public enum MCPProtocolVersion {
    /// Newest first. A server answers the version offered when supported, otherwise its newest; a client offers
    /// ``offered`` and accepts any of ``supported``.
    public static let supported: [String] = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    /// The newest version offered by default.
    public static var offered: String { supported[0] }

    /// Negotiates a server's protocol version for a client's requested version.
    public static func negotiate(requested: String?) -> String {
        if let requested, supported.contains(requested) { return requested }
        return offered
    }

    /// Whether `version` defines the HTTP `MCP-Protocol-Version` header (introduced in MCP `2025-06-18`).
    public static func usesProtocolVersionHeader(_ version: String) -> Bool {
        version >= "2025-06-18"
    }
}
