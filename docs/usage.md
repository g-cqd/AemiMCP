# Using AemiMCP

## Server over stdio

```swift
import AemiMCP

let server = MCPServer(
    configuration: MCPServerConfiguration(name: "my-server", version: "1.0.0", instructions: "What this server is for."),
    tools: [
        MCPTool(
            name: "echo",
            description: "Echoes its text.",
            schema: MCPSchema.object(properties: ["text": MCPSchema.string("The text")], required: ["text"]),
            annotations: .readOnlyLocal
        )
    ],
    callTool: { name, arguments in
        .text(try arguments.requiredString("text"))
    }
)
await MCPStdioServer.serve(server)
```

`MCPServer` negotiates the protocol version, answers `initialize`, `ping`, `tools/list`, `tools/call`, and, when resource
handlers are given, `resources/list`, `resources/templates/list` and `resources/read`. A `notifications/cancelled` cancels the
request's task and suppresses its reply. Batches, non-object `params` and lines over the limit are refused with JSON-RPC errors.

`MCPSyncServer` is the same dispatch for synchronous bridges (a blocking socket or pipe); it serves tools only.

A tool's thrown `MCPToolArguments.ValidationError` or other error becomes a tool result with `isError: true`; a thrown
`JSONRPCError` becomes a protocol error.

## Server over Streamable HTTP

Build with `AEMIMCP_HTTP=1` (or depend on the `AemiMCPHTTP` product) and mount `MCPHTTPResponder(server:)` on a `g-cqd/HTTP`
server. It answers `POST /mcp` and `GET /healthz`, refuses a browser `Origin` that is neither loopback nor allowlisted
(`403`), refuses a body over `maxBodyBytes` (`413`, 1 MiB by default), and answers a notification with `202`.

## Client

```swift
let transport = StdioTransport(StdioLaunch(executable: "my-server", arguments: [], inheriting: ProcessInfo.processInfo.environment))
let connection = MCPConnection(transport: transport, clientName: "my-client", clientVersion: "1.0")
let info = try await connection.start()
let tools = try await connection.listTools()
let result = try await connection.callTool("echo", arguments: try MCPJSONObject(["text": .string("hi")]))
await connection.close()
```

`StdioTransport` gives the child only `PATH`, `HOME`, `USER`, `LOGNAME`, `SHELL`, `TERM`, `TMPDIR`, `LANG`, `LANGUAGE` and
`LC_*` from the inherited environment, plus what the launch names, and runs it in a session of its own so closing reaches
its descendants.

`HTTPMCPTransport` speaks Streamable HTTP through an injected `MCPHTTPClient`: JSON and event-stream replies, the server's
GET stream, `Last-Event-ID` resumption, `Mcp-Session-Id`, `MCP-Protocol-Version`, `DELETE` on close, and one renewal through
`MCPAuthorization` on `401` or `403 insufficient_scope`. It refuses to send a credential over plain HTTP to another machine.

## OAuth 2.1

`MCPOAuthDiscovery.discover(server:challenge:http:)` reads RFC 9728 protected resource metadata and RFC 8414 / OpenID
Connect authorization server metadata. It refuses metadata for another resource, another issuer, no PKCE `S256`, an
endpoint over plain HTTP off this machine, and an authorization server on a private or loopback address unless the MCP
server itself is on one. `MCPOAuthClient` registers a public client (RFC 7591), builds the authorization URL with PKCE and
the RFC 8707 `resource`, exchanges the code, and refreshes tokens.
