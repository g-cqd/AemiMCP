public import Foundation

/// Access token, optional refresh token, and expiry returned by an OAuth 2.1 token endpoint.
public struct MCPOAuthTokens: Sendable, Equatable, Codable {
    public var access: String
    public var refresh: String?
    public var expires: Date?

    public init(access: String, refresh: String?, expires: Date?) {
        self.access = access
        self.refresh = refresh
        self.expires = expires
    }

    /// Safety renewal margin before expiry (60 seconds).
    public static let margin: TimeInterval = 60

    /// Whether the token expires within ``margin`` of `now`.
    public func isDue(at now: Date) -> Bool {
        guard let expires else { return false }
        return expires.timeIntervalSince(now) < Self.margin
    }
}
