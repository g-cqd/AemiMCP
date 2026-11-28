/// Transport moving complete unframed JSON-RPC 2.0 messages between an ``MCPConnection`` and a server.
public protocol MCPTransport: Sendable {
    /// Stream of complete JSON-RPC 2.0 messages sent by the server; finishes when the server disconnects or closes.
    var incoming: AsyncStream<[UInt8]> { get }

    /// Sends one complete JSON-RPC 2.0 message without framing.
    func send(_ message: [UInt8]) async throws

    /// Called once after `initialize` succeeds with the agreed protocol version.
    func negotiated(protocolVersion: String)

    /// Short diagnostic explaining why a transport failed or exited, when available.
    var diagnostic: String? { get }

    /// Challenge returned when an HTTP server refused for lack of authorization (`401` or `403 insufficient_scope`).
    var authorizationChallenge: MCPAuthChallenge? { get }

    /// Closes the transport idempotently.
    func close() async
}

extension MCPTransport {
    public func negotiated(protocolVersion: String) {}
    public var diagnostic: String? { nil }
    public var authorizationChallenge: MCPAuthChallenge? { nil }
}
