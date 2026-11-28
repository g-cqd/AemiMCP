/// Why a client request to an MCP server did not produce a result.
public enum MCPError: Error, Sendable, Equatable {
    /// The server answered `initialize` with a protocol version outside ``MCPProtocolVersion/supported``.
    case unsupportedVersion(String)
    /// The server answered with a JSON-RPC error object.
    case rpc(code: Int, message: String)
    /// The server's message was missing required fields or had the wrong shape.
    case malformedResponse(String)
    /// The request exceeded its timeout and `notifications/cancelled` was queued.
    case timedOut(method: String)
    /// The caller's task was cancelled and `notifications/cancelled` was queued.
    case cancelled
    /// The transport ended or the connection was closed.
    case disconnected
    /// A request was made before ``MCPConnection/start()`` completed.
    case notStarted
    /// ``MCPConnection/start()`` was called more than once.
    case alreadyStarted
    /// An HTTP or OAuth endpoint violated transport security policy (reason never echoes credentials).
    case refusedEndpoint(String)
    /// Paginated listing exceeded the page cap without terminating.
    case tooManyPages
}
