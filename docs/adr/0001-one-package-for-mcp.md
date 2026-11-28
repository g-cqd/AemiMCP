# ADR 0001: One package for MCP server, client and transports

## Status

Accepted.

## Context

Six packages of the family spoke the Model Context Protocol with code of their own: swift-search, litmus, apple-docs, VMRunner
and sunset as servers, ask as a client with OAuth. Their behaviour diverged (protocol versions, cancellation, validation), and
two built JSON with `JSONSerialization` and `[String: Any]`.

## Decision

1. `AemiMCP` holds the protocol model, the server dispatch (async and synchronous), the stdio server runner, the client
   connection, the stdio and Streamable HTTP client transports, and OAuth 2.1 discovery and client. It depends on `aemi`,
   `AemiJSON`, `swift-collections`, `swift-subprocess` and `swift-system`, and on no HTTP implementation: HTTP requests go
   through the `MCPHTTPClient` protocol the host conforms to.
2. `AemiMCPHTTP` holds the Streamable HTTP server responder on `g-cqd/HTTP`. It is declared only when `AEMIMCP_HTTP` is set
   in the environment, so a stdio-only consumer resolves no HTTP stack; CI sets it.
3. SHA-256 for PKCE comes from `AemiDigest`, so the package builds on Linux and Apple platforms alike.

## Consequences

Consumers keep only their tools and resources. A protocol change lands once. A consumer needing the HTTP responder builds
with `AEMIMCP_HTTP=1`.
