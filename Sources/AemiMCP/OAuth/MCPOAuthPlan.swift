public import Foundation

/// Discovered OAuth 2.1 endpoints, scope, and RFC 8707 canonical resource URI for an MCP server.
public struct MCPOAuthPlan: Sendable, Equatable {
    public let issuer: URL
    public let authorizationEndpoint: URL
    public let tokenEndpoint: URL
    public let registrationEndpoint: URL?
    public let scope: String?
    public let resource: String

    public init(
        issuer: URL,
        authorizationEndpoint: URL,
        tokenEndpoint: URL,
        registrationEndpoint: URL?,
        scope: String?,
        resource: String
    ) {
        self.issuer = issuer
        self.authorizationEndpoint = authorizationEndpoint
        self.tokenEndpoint = tokenEndpoint
        self.registrationEndpoint = registrationEndpoint
        self.scope = scope
        self.resource = resource
    }
}
