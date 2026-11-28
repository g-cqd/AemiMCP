#if HTTP
    import AemiHTTP
    import AemiJSONCore
    import AemiMCP
    import AemiMCPHTTP
    import Testing

    @Suite("MCPHTTPResponder Streamable HTTP Hardening")
    struct MCPHTTPResponderTests {
        private func makeResponder() -> MCPHTTPResponder {
            let server = MCPServer(
                configuration: MCPServerConfiguration(name: "http-mcp", version: "1.0.0"),
                tools: [MCPTool(name: "hello", description: "Greets", annotations: .readOnlyLocal)],
                callTool: { _, _ in .text("hi") }
            )
            return MCPHTTPResponder(
                server: server,
                allowedOrigins: ["https://trusted.example.com"],
                maxBodyBytes: 512
            )
        }

        @Test("Allows loopback and allowlisted Origins; rejects cross-site Origins")
        func originValidation() {
            let allow: Set<String> = ["https://trusted.example.com"]
            #expect(MCPHTTPResponder.isAllowedOrigin("http://localhost:3000", allowlist: allow) == true)
            #expect(MCPHTTPResponder.isAllowedOrigin("http://127.0.0.1:8080", allowlist: allow) == true)
            #expect(MCPHTTPResponder.isAllowedOrigin("http://[::1]:9000", allowlist: allow) == true)
            #expect(MCPHTTPResponder.isAllowedOrigin("https://TRUSTED.example.com", allowlist: allow) == true)
            #expect(MCPHTTPResponder.isAllowedOrigin("https://evil.example.com", allowlist: allow) == false)
            #expect(MCPHTTPResponder.isAllowedOrigin("http://localhost.evil.com", allowlist: allow) == false)
        }

        @Test("Serves /healthz, dispatches POST /mcp, returns 202 for notifications, and enforces 403 / 413")
        func responderEndpointsAndCaps() async throws {
            let responder = makeResponder()
            let context = RequestContext()

            let healthReq = HTTPRequest(method: .get, scheme: "http", authority: "127.0.0.1", path: "/healthz")
            let healthResp = await responder.respond(to: healthReq, body: .collected([]), context: context)
            #expect(healthResp.head.status == .ok)

            var crossSite = HTTPRequest(method: .post, scheme: "http", authority: "127.0.0.1", path: "/mcp")
            _ = crossSite.headerFields.setValue("https://attacker.example", for: .origin)
            let forbidden = await responder.respond(
                to: crossSite,
                body: .collected(Array(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8)),
                context: context
            )
            #expect(forbidden.head.status == .forbidden)

            let postReq = HTTPRequest(method: .post, scheme: "http", authority: "127.0.0.1", path: "/mcp")
            let huge = Array(repeating: UInt8(ascii: " "), count: 1024)
            let tooLarge = await responder.respond(to: postReq, body: .collected(huge), context: context)
            #expect(tooLarge.head.status == .contentTooLarge)

            let notifResp = await responder.respond(
                to: postReq,
                body: .collected(Array(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)),
                context: context
            )
            #expect(notifResp.head.status == .accepted)

            let initResp = await responder.respond(
                to: postReq,
                body: .collected(
                    Array(
                        #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#
                            .utf8
                    )
                ),
                context: context
            )
            #expect(initResp.head.status == .ok)
        }
    }
#endif
