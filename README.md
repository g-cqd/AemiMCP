# AemiMCP

Model Context Protocol (MCP) server, client, stdio and Streamable HTTP transports, and OAuth 2.1 PKCE discovery for Swift 6, built on `Aemi` and `AemiJSON`.

## Products

- **`AemiMCP`** — Protocol model (`2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05`), server dispatcher (`MCPServer`) and concurrent stdio runner (`MCPStdioServer`), client state machine (`MCPConnection`), child-process stdio transport (`StdioTransport`), Streamable HTTP client transport (`HTTPMCPTransport`), and OAuth 2.1 discovery/PKCE client (`MCPOAuthDiscovery`, `MCPOAuthClient`). Depends only on `aemi`, `AemiJSON`, `swift-collections`, `swift-subprocess`, and `swift-system` (Linux).
- **`AemiMCPHTTP`** (the default `HTTP` trait; a stdio-only consumer depends with `traits: []` and resolves no `g-cqd/HTTP`) — Hardened Streamable HTTP server responder (`MCPHTTPResponder`) on `g-cqd/HTTP` (`POST /mcp`, `GET /healthz`, loopback + allowlist `Origin` check, bounded body collection).

## License

MIT — see `LICENSE`.
