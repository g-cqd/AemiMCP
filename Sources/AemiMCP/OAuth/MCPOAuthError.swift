/// Secret-free failure reason produced during OAuth 2.1 discovery, registration, code exchange, or refresh.
public struct MCPOAuthError: Error, Sendable, Equatable, CustomStringConvertible {
    public let reason: String

    public init(_ reason: String) { self.reason = reason }

    public var description: String { reason }
}
