# AemiMCP

Model Context Protocol (MCP) server, client, stdio and Streamable HTTP transports, and OAuth 2.1 PKCE discovery for Swift 6 — built on [`Aemi`](https://github.com/g-cqd/Aemi), [`AemiJSON`](https://github.com/g-cqd/AemiJSON), and [`AemiHTTP`](https://github.com/g-cqd/AemiHTTP).

## Quick Start

```swift
import AemiMCP

var server = MCPServer(name: "example", version: "1.0.0")
server.registerTool(name: "echo", description: "Echo input text") { arguments in
    .text(String(decoding: arguments.bytes, as: UTF8.self))
}
try await MCPStdioServer(server: server).run()
```

## Products

| Product | What it provides |
| --- | --- |
| `AemiMCP` | Protocol model (`2025-11-25`, `2025-06-18`, `2025-03-26`, `2024-11-05`), `MCPServer` & concurrent `MCPStdioServer`, `MCPConnection` client state machine, `StdioTransport`, `HTTPMCPTransport`, and OAuth 2.1 PKCE discovery (`MCPOAuthDiscovery`, `MCPOAuthClient`). |
| `AemiMCPHTTP` | Hardened Streamable HTTP server responder (`MCPHTTPResponder`) on `AemiHTTP` (`POST /mcp`, `GET /healthz`, loopback + allowlist `Origin` validation, bounded body collection). Enabled by the default `HTTP` trait; stdio-only consumers can pass `traits: []`. |

## Requirements

- Swift 6.4+ (Swift 6 language mode, strict concurrency)
- macOS 15+, iOS 18+, tvOS 18+, watchOS 11+, visionOS 2+, or Linux

## Installation

```swift
dependencies: [
    .package(url: "https://github.com/g-cqd/AemiMCP.git", branch: "main")
]
```

Pin a specific `revision:` for reproducible builds.

## License

MIT — see [`LICENSE`](LICENSE).
