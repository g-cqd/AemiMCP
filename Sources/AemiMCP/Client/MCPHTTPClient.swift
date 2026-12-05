@_exported public import HTTPClientSeam

/// Outbound HTTP request for MCP transports, unified on `HTTPClientSeam.StreamingHTTPRequest`.
public typealias MCPHTTPRequest = StreamingHTTPRequest
/// Errors raised while reading an MCP HTTP response, unified on `HTTPClientSeam.StreamingHTTPTransportError`.
public typealias MCPHTTPTransportError = StreamingHTTPTransportError
/// Streaming inbound HTTP response, unified on `HTTPClientSeam.StreamingHTTPResponse`.
public typealias MCPHTTPResponse = StreamingHTTPResponse
/// Outbound HTTP client seam, unified on `HTTPClientSeam.StreamingHTTPTransport`.
public typealias MCPHTTPClient = StreamingHTTPTransport
