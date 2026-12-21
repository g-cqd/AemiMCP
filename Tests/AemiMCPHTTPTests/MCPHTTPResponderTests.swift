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
            // Reject userinfo/port-smuggling bypasses (CWE-346)
            #expect(MCPHTTPResponder.isAllowedOrigin("http://localhost:80@evil.com", allowlist: allow) == false)
            #expect(MCPHTTPResponder.isAllowedOrigin("http://127.0.0.1:abc", allowlist: allow) == false)
            #expect(MCPHTTPResponder.isAllowedOrigin("http://[::1]:99999", allowlist: allow) == false)
            #expect(MCPHTTPResponder.isAllowedOrigin("http://localhost:0", allowlist: allow) == false)
            #expect(MCPHTTPResponder.isAllowedOrigin("http://localhost:8080/path", allowlist: allow) == false)
        }

        @Test("Rejects DNS-rebinding Host headers on all routes while allowing loopback and allowlisted hosts")
        func hostValidationDefeatsDNSRebinding() async {
            let responder = makeResponder()
            let context = RequestContext()

            #expect(MCPHTTPResponder.isAllowedHost("localhost:3000") == true)
            #expect(MCPHTTPResponder.isAllowedHost("127.0.0.1:8080") == true)
            #expect(MCPHTTPResponder.isAllowedHost("[::1]:9000") == true)
            #expect(MCPHTTPResponder.isAllowedHost("rebind.attacker.example") == false)
            #expect(MCPHTTPResponder.isAllowedHost("localhost:80@attacker.example") == false)
            #expect(
                MCPHTTPResponder.isAllowedHost(
                    "trusted.example.com:443",
                    allowedOrigins: ["https://trusted.example.com"]
                ) == true
            )

            var rebindPost = HTTPRequest(
                method: .post,
                scheme: "http",
                authority: "rebind.attacker.example",
                path: "/mcp"
            )
            _ = rebindPost.headerFields.setValue("rebind.attacker.example", for: .host)
            let postResp = await responder.respond(
                to: rebindPost,
                body: .collected(Array(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8)),
                context: context
            )
            #expect(postResp.head.status == .forbidden)

            var rebindHealth = HTTPRequest(
                method: .get,
                scheme: "http",
                authority: "rebind.attacker.example",
                path: "/healthz"
            )
            _ = rebindHealth.headerFields.setValue("rebind.attacker.example", for: .host)
            let healthResp = await responder.respond(to: rebindHealth, body: .collected([]), context: context)
            #expect(healthResp.head.status == .forbidden)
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
            #expect(initResp.head.headerFields[.cacheControl] == "no-store")
        }

        @Test("Handles OPTIONS CORS preflight, Allow on 405, Origin reflection, and custom /healthz & /readyz")
        func corsPreflightAllow405AndProbes() async throws {
            let server = MCPServer(
                configuration: MCPServerConfiguration(name: "http-mcp", version: "1.0.0"),
                tools: [],
                callTool: { _, _ in .text("ok") }
            )
            let responder = MCPHTTPResponder(
                server: server,
                readinessPath: "/readyz",
                allowedOrigins: ["https://trusted.example.com"],
                allowedHosts: ["mcp"],
                healthHandler: { .json(Array(#"{"status":"healthy"}"#.utf8), status: .ok) },
                readinessHandler: { .json(Array(#"{"ready":true,"pool":4}"#.utf8), status: .ok) }
            )
            let context = RequestContext()

            // Allowed OPTIONS preflight -> 204 + CORS headers + Vary: Origin
            var okPreflight = HTTPRequest(method: .options, scheme: "https", authority: "mcp", path: "/mcp")
            _ = okPreflight.headerFields.setValue("https://trusted.example.com", for: .origin)
            let okPreflightResp = await responder.respond(to: okPreflight, body: .collected([]), context: context)
            #expect(okPreflightResp.head.status == .noContent)
            #expect(okPreflightResp.head.headerFields[.accessControlAllowOrigin] == "https://trusted.example.com")
            #expect(okPreflightResp.head.headerFields[.accessControlAllowMethods] == "POST, OPTIONS")
            #expect(okPreflightResp.head.headerFields[.accessControlExposeHeaders] == "mcp-session-id")
            #expect(okPreflightResp.head.headerFields[.vary] == "Origin")

            // Disallowed OPTIONS preflight -> 403 without ACAO
            var badPreflight = HTTPRequest(method: .options, scheme: "https", authority: "mcp", path: "/mcp")
            _ = badPreflight.headerFields.setValue("https://evil.example.com", for: .origin)
            let badPreflightResp = await responder.respond(to: badPreflight, body: .collected([]), context: context)
            #expect(badPreflightResp.head.status == .forbidden)
            #expect(badPreflightResp.head.headerFields[.accessControlAllowOrigin] == nil)

            // GET /mcp -> 405 + Allow: POST, OPTIONS
            let getMcp = HTTPRequest(method: .get, scheme: "https", authority: "mcp", path: "/mcp")
            let notAllowed = await responder.respond(to: getMcp, body: .collected([]), context: context)
            #expect(notAllowed.head.status == .methodNotAllowed)
            #expect(notAllowed.head.headerFields[.allow] == "POST, OPTIONS")

            // Allowed POST /mcp reflects Origin and Vary: Origin
            var allowedPost = HTTPRequest(method: .post, scheme: "https", authority: "mcp", path: "/mcp")
            _ = allowedPost.headerFields.setValue("https://trusted.example.com", for: .origin)
            let postResp = await responder.respond(
                to: allowedPost,
                body: .collected(Array(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8)),
                context: context
            )
            #expect(postResp.head.status == .ok)
            #expect(postResp.head.headerFields[.accessControlAllowOrigin] == "https://trusted.example.com")
            #expect(postResp.head.headerFields[.vary] == "Origin")

            // Custom /healthz and /readyz handlers
            let health = await responder.respond(
                to: HTTPRequest(method: .get, scheme: "http", authority: "127.0.0.1", path: "/healthz"),
                body: .collected([]),
                context: context
            )
            #expect(health.head.status == .ok)
            #expect(String(decoding: health.body, as: UTF8.self) == #"{"status":"healthy"}"#)

            let ready = await responder.respond(
                to: HTTPRequest(method: .get, scheme: "http", authority: "127.0.0.1", path: "/readyz"),
                body: .collected([]),
                context: context
            )
            #expect(ready.head.status == .ok)
            #expect(String(decoding: ready.body, as: UTF8.self) == #"{"ready":true,"pool":4}"#)
        }
    }
#endif
