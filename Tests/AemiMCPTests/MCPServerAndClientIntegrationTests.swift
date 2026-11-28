import AemiJSONCore
import AemiJSONRPC
import AemiMCP
import OrderedCollections
import Synchronization
import Testing

/// In-memory duplex transport connecting an `MCPConnection` directly to an `MCPServer`.
final class LoopbackMCPTransport: MCPTransport {
    let incoming: AsyncStream<[UInt8]>
    private let sink: AsyncStream<[UInt8]>.Continuation
    private let server: MCPServer
    private let sent = Mutex<[[UInt8]]>([])

    init(server: MCPServer) {
        self.server = server
        (incoming, sink) = AsyncStream.makeStream(of: [UInt8].self)
    }

    func send(_ message: [UInt8]) async throws {
        sent.withLock { $0.append(message) }
        Task { [server, sink] in
            if let reply = await server.handle(message) {
                sink.yield(reply)
            }
        }
    }

    func close() async {
        sink.finish()
    }
}

@Suite("MCP Server, SyncServer, StdioServer, and Client End-to-End")
struct MCPServerAndClientIntegrationTests {
    @Test("Full client-server handshake, tool call, image result, and resource read")
    func endToEndClientAndServer() async throws {
        let echoTool = MCPTool(
            name: "echo",
            title: "Echo",
            description: "Echoes text or returns an image.",
            schema: MCPSchema.object(
                properties: [
                    "text": MCPSchema.string("Input text"),
                    "asImage": MCPSchema.boolean("Return image")
                ],
                required: ["text"]
            ),
            annotations: .readOnlyLocal
        )
        let server = MCPServer(
            configuration: MCPServerConfiguration(
                name: "demo-server",
                title: "Demo Server",
                version: "2.1.0",
                instructions: "Use echo carefully.",
                supportsResources: true
            ),
            tools: [echoTool],
            callTool: { name, args in
                guard name == "echo" else { return .error("unknown tool \(name)") }
                let text = try args.requiredString("text")
                if try args.bool("asImage") == true {
                    return .image(base64: "AAEC", mimeType: "image/png", text: text)
                }
                return .text("echo: \(text)")
            },
            listResources: {
                [MCPResource(uri: "demo://readme", name: "README", mimeType: "text/markdown")]
            },
            listResourceTemplates: {
                [MCPResourceTemplate(uriTemplate: "demo://doc/{id}", name: "doc", mimeType: "text/plain")]
            },
            readResource: { uri in
                if uri == "demo://readme" {
                    return [.text(uri: uri, mimeType: "text/markdown", "# Hello MCP")]
                }
                if uri == "demo://icon.png" {
                    return [.blob(uri: uri, mimeType: "image/png", base64: "iVBORw0KGgo=")]
                }
                throw JSONRPCError(code: JSONRPCError.invalidParams, message: "Unknown URI \(uri)")
            }
        )

        let transport = LoopbackMCPTransport(server: server)
        let client = MCPConnection(transport: transport, clientName: "test-client", clientVersion: "1.0.0")

        let info = try await client.start()
        #expect(info.protocolVersion == MCPProtocolVersion.offered)
        #expect(info.name == "demo-server")
        #expect(info.title == "Demo Server")
        #expect(info.version == "2.1.0")
        #expect(info.instructions == "Use echo carefully.")
        #expect(info.supportsTools == true)
        #expect(info.supportsResources == true)

        try await client.ping()

        let tools = try await client.listTools()
        #expect(tools.count == 1)
        #expect(tools[0].name == "echo")
        #expect(tools[0].annotations.readOnly == true)

        let callArgs = try MCPJSONObject(["text": .string("world")])
        let textOutcome = try await client.callTool("echo", arguments: callArgs)
        #expect(textOutcome.isError == false)
        #expect(textOutcome.content == [.text("echo: world")])

        let imgArgs = try MCPJSONObject(["text": .string("caption"), "asImage": .bool(true)])
        let imgOutcome = try await client.callTool("echo", arguments: imgArgs)
        #expect(imgOutcome.content == [.image(mimeType: "image/png", base64: "AAEC"), .text("caption")])

        let badArgs = try MCPJSONObject([:])
        let badOutcome = try await client.callTool("echo", arguments: badArgs)
        #expect(badOutcome.isError == true)

        let resources = try await client.listResources()
        #expect(resources == [MCPResource(uri: "demo://readme", name: "README", mimeType: "text/markdown")])

        let templates = try await client.listResourceTemplates()
        #expect(templates == [MCPResourceTemplate(uriTemplate: "demo://doc/{id}", name: "doc", mimeType: "text/plain")])

        let readme = try await client.readResource("demo://readme")
        #expect(readme == [.text(uri: "demo://readme", mimeType: "text/markdown", "# Hello MCP")])

        let blob = try await client.readResource("demo://icon.png")
        #expect(blob == [.blob(uri: "demo://icon.png", mimeType: "image/png", base64: "iVBORw0KGgo=")])

        await client.close()
    }

    @Test("Server cancels in-flight task on notifications/cancelled and suppresses late reply")
    func serverCancellationSuppressesReply() async throws {
        let startedGate = AsyncStream.makeStream(of: Void.self)
        let cancelledFlag = Mutex(false)

        let server = MCPServer(
            configuration: MCPServerConfiguration(name: "cancel-srv", version: "1.0"),
            tools: [MCPTool(name: "slow", description: "Slow tool")],
            callTool: { _, _ in
                startedGate.continuation.yield(())
                do {
                    try await Task.sleep(for: .seconds(30))
                    return .text("finished")
                } catch {
                    cancelledFlag.withLock { $0 = true }
                    throw error
                }
            }
        )

        let callTask = Task {
            await server.handle(
                Array(#"{"jsonrpc":"2.0","id":42,"method":"tools/call","params":{"name":"slow"}}"#.utf8)
            )
        }
        var iterator = startedGate.stream.makeAsyncIterator()
        _ = await iterator.next()

        let cancelReply = await server.handle(
            Array(
                #"{"jsonrpc":"2.0","method":"notifications/cancelled","params":{"requestId":42,"reason":"user"}}"#
                    .utf8
            )
        )
        #expect(cancelReply == nil)

        let callReply = await callTask.value
        #expect(callReply == nil)
        #expect(cancelledFlag.withLock { $0 } == true)
    }

    @Test("Rejects JSON-RPC batch arrays, malformed JSON, and oversized stdio lines cleanly")
    func hostileFramingAndBatches() async throws {
        let server = MCPServer(configuration: MCPServerConfiguration(name: "strict", version: "1.0"))

        let batchReply = try #require(
            await server.handle(Array(#"[{"jsonrpc":"2.0","id":1,"method":"ping"}]"#.utf8))
        )
        let batchDoc = try AemiJSON.parse(batchReply).root
        #expect(batchDoc["error"]["code"].int == JSONRPCError.invalidRequest)

        let invalidJSON = try #require(await server.handle(Array("{broken".utf8)))
        let invalidDoc = try AemiJSON.parse(invalidJSON).root
        #expect(invalidDoc["error"]["code"].int == JSONRPCError.parseError)

        final class CollectorSink: JSONRPCSink {
            let frames = Mutex<[[UInt8]]>([])
            func write(_ bytes: [UInt8]) {
                frames.withLock { $0.append(bytes) }
            }
        }
        let sink = CollectorSink()
        let oversized = Array(repeating: UInt8(ascii: "x"), count: 128) + [UInt8(ascii: "\n")]
        let validPing = Array(#"{"jsonrpc":"2.0","id":7,"method":"ping"}"#.utf8) + [UInt8(ascii: "\n")]
        let stream = AsyncStream<[UInt8]> { continuation in
            continuation.yield(oversized)
            continuation.yield(validPing)
            continuation.finish()
        }
        await MCPStdioServer.serve(server, input: stream, output: sink, maximumLineLength: 64)
        let written = sink.frames.withLock { $0 }
        #expect(written.count == 2)
        let first = try AemiJSON.parse(written[0]).root
        #expect(first["error"]["code"].int == JSONRPCError.parseError)
        let second = try AemiJSON.parse(written[1]).root
        #expect(second["id"].int == 7)
        #expect(second["result"].isObject == true)
    }

    @Test("MCPSyncServer handles synchronous requests and optional strict unknown-tool rejection")
    func syncServerDispatch() throws {
        let sync = MCPSyncServer(
            configuration: MCPServerConfiguration(
                name: "sync-srv",
                version: "1.0",
                requireProtocolVersion: true
            ),
            tools: [MCPTool(name: "ping_tool", description: "Pings")],
            rejectUnknownToolAsInvalidParams: true,
            callTool: { _, _ in .text("pong") }
        )

        let missingVer = try #require(
            sync.handle(Array(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}"#.utf8))
        )
        #expect(try AemiJSON.parse(missingVer).root["error"]["code"].int == JSONRPCError.invalidParams)

        let unknownTool = try #require(
            sync.handle(Array(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"nope"}}"#.utf8))
        )
        #expect(try AemiJSON.parse(unknownTool).root["error"]["code"].int == JSONRPCError.invalidParams)

        let okCall = try #require(
            sync.handle(Array(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"ping_tool"}}"#.utf8))
        )
        #expect(try AemiJSON.parse(okCall).root["result"]["content"][index: 0]["text"].string == "pong")
    }

    @Test("MCPSyncServer takes a non-Sendable handler per message, and refuses calls when it has none")
    func syncServerPerMessageHandler() throws {
        let sync = MCPSyncServer(
            configuration: MCPServerConfiguration(name: "bridge", version: "1"),
            tools: [MCPTool(name: "count", description: "Counts calls")]
        )
        var calls = 0
        let call = Array(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"count"}}"#.utf8)
        let reply = try #require(
            sync.handle(call) { _, _ in
                calls += 1
                return .text("\(calls)")
            }
        )
        #expect(calls == 1)
        #expect(try AemiJSON.parse(reply).root["result"]["content"][index: 0]["text"].string == "1")
        let refused = try #require(sync.handle(call))
        #expect(try AemiJSON.parse(refused).root["error"]["code"].int == JSONRPCError.methodNotFound)
    }

    @Test("Responses are ignored, an empty method is refused, and the nesting and member limits hold")
    func envelopeStrictness() async throws {
        let strict = MCPServer(
            configuration: MCPServerConfiguration(
                name: "strict",
                version: "1",
                maximumNesting: 16,
                rejectsUnknownMembers: true
            )
        )
        #expect(await strict.handle(Array(#"{"jsonrpc":"2.0","id":9,"result":{}}"#.utf8)) == nil)
        let code = { (line: String) async throws -> Int? in
            let reply = try #require(await strict.handle(Array(line.utf8)))
            return try AemiJSON.parse(reply).root["error"]["code"].int
        }
        #expect(try await code(#"{"jsonrpc":"2.0","id":1,"method":""}"#) == JSONRPCError.invalidRequest)
        #expect(try await code(#"{"jsonrpc":"2.0","id":1,"method":"ping","extra":1}"#) == JSONRPCError.invalidRequest)
        let nested = { (depth: Int) in
            let arrays = String(repeating: "[", count: depth - 2) + String(repeating: "]", count: depth - 2)
            return #"{"jsonrpc":"2.0","id":1,"method":"ping","params":{"x":"# + arrays + "}}"
        }
        let sixteen = try #require(await strict.handle(Array(nested(16).utf8)))
        #expect(try AemiJSON.parse(sixteen).root["result"].isObject)
        #expect(try await code(nested(17)) == JSONRPCError.invalidRequest)
        let hostile = String(repeating: "[", count: 100_000)
        #expect(
            try await code(#"{"jsonrpc":"2.0","id":1,"method":"ping","params":{"x":"# + hostile + "}}")
                == JSONRPCError.invalidRequest
        )
        let bracketsInAString = #"{"jsonrpc":"2.0","id":2,"method":"ping","params":{"x":"[[[[[[[[[[[[[[[[[[[[\"]]"}}"#
        let answered = try #require(await strict.handle(Array(bracketsInAString.utf8)))
        #expect(try AemiJSON.parse(answered).root["result"].isObject, "brackets inside a string do not count")
        let lenient = MCPServer(configuration: MCPServerConfiguration(name: "lenient", version: "1"))
        let extra = try #require(
            await lenient.handle(Array(#"{"jsonrpc":"2.0","id":1,"method":"ping","extra":1}"#.utf8))
        )
        #expect(try AemiJSON.parse(extra).root["result"].isObject, "unknown members pass unless refused")
    }

    @Test("A connection dropped without close is freed, its reading and watchdog stopped")
    func droppedConnectionIsFreed() async throws {
        let server = MCPServer(configuration: MCPServerConfiguration(name: "drop", version: "1"))
        weak var dropped: MCPConnection?
        do {
            let connection = MCPConnection(
                transport: LoopbackMCPTransport(server: server),
                clientName: "test",
                clientVersion: "1",
                requestTimeout: .seconds(3600)
            )
            _ = try await connection.start()
            try await connection.ping()
            dropped = connection
        }
        for _ in 0 ..< 100 where dropped != nil { await Task.yield() }
        #expect(dropped == nil, "nothing keeps a connection that was never closed")
    }
}
