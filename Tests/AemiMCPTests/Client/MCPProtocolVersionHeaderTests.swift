import AemiMCP
import Foundation
import Synchronization
import Testing

@Suite
struct MCPProtocolVersionHeaderTests {
    private final class HeaderRecorder: MCPHTTPClient {
        let seen = Mutex<[[(name: String, value: String)]]>([])
        let version: String

        init(version: String) { self.version = version }

        func send(_ request: MCPHTTPRequest) async throws -> MCPHTTPResponse {
            seen.withLock { $0.append(request.headers) }
            let body: String
            let text = String(decoding: request.body, as: UTF8.self)
            if text.contains("\"initialize\"") {
                body =
                    #"{"jsonrpc":"2.0","id":1,"result":{"protocolVersion":"\#(version)","capabilities":{},"serverInfo":{"name":"s","version":"1"}}}"#
            } else if text.contains("notifications/initialized") {
                return MCPHTTPResponse(
                    status: 202,
                    headers: [:],
                    body: AsyncThrowingStream { $0.finish() }
                )
            } else {
                body = #"{"jsonrpc":"2.0","id":2,"result":{"tools":[]}}"#
            }
            return MCPHTTPResponse(
                status: 200,
                headers: ["content-type": "application/json"],
                body: AsyncThrowingStream { cont in
                    cont.yield(Array(body.utf8))
                    cont.finish()
                }
            )
        }
    }

    @Test func `omits MCP-Protocol-Version header when negotiated with 2024-11-05 peer`() async throws {
        let recorder = HeaderRecorder(version: "2024-11-05")
        let url = try #require(URL(string: "https://example.com/mcp"))
        let transport = try HTTPMCPTransport(url: url, userAgent: "test/1", http: recorder)
        let connection = MCPConnection(transport: transport, clientName: "t", clientVersion: "1")
        _ = try await connection.start()
        _ = try await connection.listTools()
        await connection.close()

        let requests = recorder.seen.withLock { $0 }
        #expect(requests.count >= 2)
        for reqHeaders in requests {
            #expect(!reqHeaders.contains { $0.name.lowercased() == "mcp-protocol-version" })
        }
    }

    @Test func `sends MCP-Protocol-Version header when negotiated with 2025-06-18 or 2025-11-25 peer`() async throws {
        let recorder = HeaderRecorder(version: "2025-06-18")
        let url = try #require(URL(string: "https://example.com/mcp"))
        let transport = try HTTPMCPTransport(url: url, userAgent: "test/1", http: recorder)
        let connection = MCPConnection(transport: transport, clientName: "t", clientVersion: "1")
        _ = try await connection.start()
        _ = try await connection.listTools()
        await connection.close()

        let requests = recorder.seen.withLock { $0 }
        let afterInit = requests.dropFirst()
        #expect(!afterInit.isEmpty)
        for reqHeaders in afterInit {
            #expect(reqHeaders.contains { $0.name == "MCP-Protocol-Version" && $0.value == "2025-06-18" })
        }
    }
}
