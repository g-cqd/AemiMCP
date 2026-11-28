/// Credential provider supplying `Authorization` headers and handling `401`/`403` token refresh on ``HTTPMCPTransport``.
public protocol MCPAuthorization: Sendable {
    /// Returns `Bearer <token>`, or `nil` when unauthenticated.
    func header() async -> String?
    /// Invoked when the server refuses with `401` or `403 insufficient_scope`; returns `true` when refreshed and ready to retry.
    func refused(_ challenge: MCPAuthChallenge?) async -> Bool
}
