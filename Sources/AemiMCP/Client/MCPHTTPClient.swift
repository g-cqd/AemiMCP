public import Foundation

/// Outbound HTTP request sent by ``HTTPMCPTransport``, ``MCPOAuthDiscovery``, or ``MCPOAuthClient``.
public struct MCPHTTPRequest: Sendable, Equatable {
    public var url: URL
    public var method: String
    /// Ordered header fields.
    public var headers: [(name: String, value: String)]
    public var body: [UInt8]
    /// Whether HTTP redirects may be followed (`false` on credentialed and OAuth endpoints).
    public var allowsRedirects: Bool

    public init(
        url: URL,
        method: String,
        headers: [(name: String, value: String)],
        body: [UInt8],
        allowsRedirects: Bool = true
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
        self.allowsRedirects = allowsRedirects
    }

    public static func == (lhs: MCPHTTPRequest, rhs: MCPHTTPRequest) -> Bool {
        (lhs.url, lhs.method, lhs.body, lhs.allowsRedirects) == (rhs.url, rhs.method, rhs.body, rhs.allowsRedirects)
            && lhs.headers.elementsEqual(rhs.headers) { $0.name == $1.name && $0.value == $1.value }
    }
}

/// Errors raised while reading an ``MCPHTTPResponse``.
public enum MCPHTTPTransportError: Error, Sendable, Equatable {
    case failed(String)
    case bodyTooLarge(limit: Int)
}

/// Streaming inbound HTTP response returned by an ``MCPHTTPClient``.
public struct MCPHTTPResponse: Sendable {
    public let status: Int
    /// Lowercased header map.
    public let headers: [String: String]
    public let body: AsyncThrowingStream<[UInt8], any Error>

    public init(status: Int, headers: [String: String] = [:], body: AsyncThrowingStream<[UInt8], any Error>) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    /// Collects the entire body up to `limit` bytes.
    public func collect(limit: Int = 1 << 20) async throws -> [UInt8] {
        var bytes: [UInt8] = []
        for try await chunk in body {
            bytes += chunk
            guard bytes.count <= limit else { throw MCPHTTPTransportError.bodyTooLarge(limit: limit) }
        }
        return bytes
    }
}

/// Outbound HTTP client seam injected into ``HTTPMCPTransport`` and OAuth discovery/exchange.
public protocol MCPHTTPClient: Sendable {
    func send(_ request: MCPHTTPRequest) async throws -> MCPHTTPResponse
}
