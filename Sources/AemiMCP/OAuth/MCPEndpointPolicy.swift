public import Foundation
internal import HTTPCore

/// Transport policy for MCP OAuth and HTTP endpoints, backed by `HTTPCore.HTTPEndpointPolicy`.
public enum MCPEndpointPolicy {
    /// Returns a human-readable refusal reason (never repeating `url`) when `url` is unsafe, or `nil` when allowed.
    public static func refusal(for url: URL, carriesCredential: Bool) -> String? {
        HTTPEndpointPolicy.refusal(scheme: url.scheme, host: Self.host(of: url), carriesCredential: carriesCredential)
    }

    /// Returns `true` when `host` is `localhost`, `*.localhost`, or a non-globally-reachable RFC 6890 IP literal.
    public static func isInwardAddress(_ host: String) -> Bool {
        HTTPEndpointPolicy.isInwardAddress(host)
    }

    /// Lowercased host component of `url` without brackets.
    public static func host(of url: URL) -> String? {
        guard let raw = url.host else { return nil }
        var h = raw.lowercased()
        if h.hasPrefix("["), h.hasSuffix("]") { h = String(h.dropFirst().dropLast()) }
        return h.isEmpty ? nil : h
    }
}
