internal import AemiJSON
public import AemiJSONEngine
internal import Synchronization

extension MCPConnection {
    /// Lists every tool offered by the server, following pagination up to 50 pages.
    public func listTools() async throws(MCPError) -> [MCPTool] {
        var tools: [MCPTool] = []
        var cursor: String?
        for _ in 0 ..< Self.maximumListPages {
            let reply = try await request(
                "tools/list",
                params: cursor.map(Self.cursorParams),
                timeout: requestTimeout
            )
            reply["tools"]
                .forEachElement { element in
                    if let tool = MCPToolParsing.tool(element) { tools.append(tool) }
                }
            guard let next = reply["nextCursor"].string, !next.isEmpty else { return tools }
            cursor = next
        }
        throw .tooManyPages
    }

    /// Calls `name` with validated `arguments`.
    public func callTool(
        _ name: String,
        arguments: MCPJSONObject = .empty,
        timeout: Duration? = nil,
        onProgress: (@Sendable (MCPProgress) -> Void)? = nil
    ) async throws(MCPError) -> MCPToolResult {
        let token = onProgress == nil ? nil : state.withLock { "\(clientName)-\($0.nextID + 1)" }
        if let token, let onProgress { state.withLock { $0.progress[token] = onProgress } }
        defer { if let token { state.withLock { $0.progress[token] = nil } } }
        let reply = try await request(
            "tools/call",
            params: Self.callParams(name: name, arguments: arguments, token: token),
            timeout: timeout ?? requestTimeout
        )
        return MCPToolParsing.result(reply)
    }

    /// Sends a `ping` request to verify liveness.
    public func ping() async throws(MCPError) {
        _ = try await request("ping", params: nil, timeout: requestTimeout)
    }

    static func cursorParams(_ cursor: String) -> [UInt8] {
        var writer = JSONStreamWriter(options: .rfc8259)
        MCPWire.object(&writer) { MCPWire.put(&$0, "cursor", string: cursor) }
        return writer.finish()
    }

    private static func callParams(name: String, arguments: MCPJSONObject, token: String?) -> [UInt8] {
        var writer = JSONStreamWriter(options: .rfc8259)
        MCPWire.object(&writer) { body in
            MCPWire.put(&body, "name", string: name)
            MCPWire.put(&body, "arguments", raw: arguments.bytes)
            if let token {
                body.key("_meta")
                MCPWire.object(&body) { MCPWire.put(&$0, "progressToken", string: token) }
            }
        }
        return writer.finish()
    }
}
