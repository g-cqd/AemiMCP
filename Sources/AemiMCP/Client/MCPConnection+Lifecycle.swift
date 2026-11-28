internal import AemiJSON
internal import Synchronization

extension MCPConnection {
    /// Performs the `initialize` / `notifications/initialized` handshake and returns the server's metadata.
    public func start() async throws(MCPError) -> MCPServerInfo {
        try state.withLock { state throws(MCPError) in
            guard !state.begun else { throw .alreadyStarted }
            state.begun = true
        }
        launchLoops()
        let root = try await request(
            "initialize",
            params: initializeParams(),
            timeout: startTimeout,
            beforeStart: true
        )
        guard let version = root["protocolVersion"].string else {
            await close()
            throw .malformedResponse("the answer to initialize has no protocolVersion")
        }
        guard MCPProtocolVersion.supported.contains(version) else {
            await close()
            throw .unsupportedVersion(version)
        }
        transport.negotiated(protocolVersion: version)
        do {
            try await transport.send(MCPWire.notification(method: "notifications/initialized"))
        } catch {
            await close()
            throw .disconnected
        }
        state.withLock { $0.started = true }
        let tools = root["capabilities"]["tools"]
        return MCPServerInfo(
            protocolVersion: version,
            name: root["serverInfo"]["name"].string ?? "",
            title: root["serverInfo"]["title"].string,
            version: root["serverInfo"]["version"].string ?? "",
            instructions: root["instructions"].string,
            supportsTools: tools.isObject,
            toolsMayChange: tools["listChanged"].bool ?? false,
            supportsResources: root["capabilities"]["resources"].isObject,
            resourcesSubscribable: root["capabilities"]["resources"]["subscribe"].bool ?? false
        )
    }

    private func initializeParams() -> [UInt8] {
        var writer = JSONStreamWriter(options: .rfc8259)
        MCPWire.object(&writer) { body in
            MCPWire.put(&body, "protocolVersion", string: MCPProtocolVersion.offered)
            MCPWire.put(&body, "capabilities", raw: Array("{}".utf8))
            body.key("clientInfo")
            MCPWire.object(&body) { info in
                MCPWire.put(&info, "name", string: clientName)
                MCPWire.put(&info, "version", string: clientVersion)
            }
        }
        return writer.finish()
    }
}
