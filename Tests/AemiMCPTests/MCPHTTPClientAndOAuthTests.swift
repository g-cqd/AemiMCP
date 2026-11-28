import AemiJSONCore
import AemiMCP
import Foundation
import Synchronization
import Testing

final class MockHTTPClient: MCPHTTPClient {
    typealias Handler = @Sendable (MCPHTTPRequest) async throws -> MCPHTTPResponse
    private let handler: Handler
    let recorded = Mutex<[MCPHTTPRequest]>([])

    init(_ handler: @escaping Handler) {
        self.handler = handler
    }

    func send(_ request: MCPHTTPRequest) async throws -> MCPHTTPResponse {
        recorded.withLock { $0.append(request) }
        return try await handler(request)
    }

    static func response(status: Int, headers: [String: String] = [:], body: String) -> MCPHTTPResponse {
        MCPHTTPResponse(
            status: status,
            headers: headers,
            body: AsyncThrowingStream { continuation in
                if !body.isEmpty { continuation.yield(Array(body.utf8)) }
                continuation.finish()
            }
        )
    }
}

final class MockAuth: MCPAuthorization {
    let token = Mutex<String?>("Bearer stale")
    let refreshed = Mutex(false)

    func header() async -> String? { token.withLock { $0 } }

    func refused(_ challenge: MCPAuthChallenge?) async -> Bool {
        let already = refreshed.withLock { flag -> Bool in
            defer { flag = true }
            return flag
        }
        guard !already else { return false }
        token.withLock { $0 = "Bearer fresh" }
        return true
    }
}

@Suite("Streamable HTTP Client Transport, Endpoint Policy, PKCE, and OAuth 2.1 Discovery")
struct MCPHTTPClientAndOAuthTests {
    @Test("Endpoint policy refuses cleartext credentials off-loopback and blocks RFC 6890 inward addresses")
    func endpointAndInwardPolicy() throws {
        let remoteHTTP = try #require(URL(string: "http://example.com/mcp"))
        let localHTTP = try #require(URL(string: "http://127.0.0.1:8080/mcp"))
        let remoteHTTPS = try #require(URL(string: "https://example.com/mcp"))

        #expect(MCPEndpointPolicy.refusal(for: remoteHTTP, carriesCredential: true) != nil)
        #expect(MCPEndpointPolicy.refusal(for: remoteHTTP, carriesCredential: false) == nil)
        #expect(MCPEndpointPolicy.refusal(for: localHTTP, carriesCredential: true) == nil)
        #expect(MCPEndpointPolicy.refusal(for: remoteHTTPS, carriesCredential: true) == nil)

        #expect(MCPEndpointPolicy.isInwardAddress("127.0.0.1") == true)
        #expect(MCPEndpointPolicy.isInwardAddress("10.0.0.5") == true)
        #expect(MCPEndpointPolicy.isInwardAddress("169.254.169.254") == true)
        #expect(MCPEndpointPolicy.isInwardAddress("[::1]") == true)
        #expect(MCPEndpointPolicy.isInwardAddress("[fe80::1]") == true)
        #expect(MCPEndpointPolicy.isInwardAddress("93.184.216.34") == false)
    }

    @Test("PKCE S256 matches RFC 7636 Appendix B test vector")
    func pkceVector() {
        let verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
        let pkce = MCPPKCE(verifier: verifier)
        #expect(pkce.challenge == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test("Parses WWW-Authenticate Bearer challenges with quoted values")
    func authChallengeParsing() throws {
        let header =
            #"Bearer resource_metadata="https://mcp.example.com/.well-known/oauth-protected-resource", scope="tools:read tools:call", error="insufficient_scope""#
        let parsed = try #require(MCPAuthChallenge(header: header))
        #expect(
            parsed.resourceMetadata?.absoluteString
                == "https://mcp.example.com/.well-known/oauth-protected-resource"
        )
        #expect(parsed.scope == "tools:read tools:call")
        #expect(parsed.error == "insufficient_scope")
    }

    @Test("OAuth 2.1 discovery resolves protected-resource + AS metadata and blocks SSRF to inward issuers")
    func oauthDiscoveryAndExchange() async throws {
        let serverURL = try #require(URL(string: "https://mcp.example.com/v1/mcp/"))

        let client = MockHTTPClient { req in
            switch req.url.absoluteString {
                case "https://mcp.example.com/.well-known/oauth-protected-resource/v1/mcp":
                    return MockHTTPClient.response(
                        status: 200,
                        headers: ["content-type": "application/json"],
                        body:
                            #"{"resource":"https://mcp.example.com/v1/mcp","authorization_servers":["https://auth.example.com"],"scopes_supported":["mcp:tools"]}"#
                    )
                case "https://auth.example.com/.well-known/oauth-authorization-server":
                    return MockHTTPClient.response(
                        status: 200,
                        headers: ["content-type": "application/json"],
                        body:
                            #"{"issuer":"https://auth.example.com","authorization_endpoint":"https://auth.example.com/authorize","token_endpoint":"https://auth.example.com/token","registration_endpoint":"https://auth.example.com/register","code_challenge_methods_supported":["S256"]}"#
                    )
                case "https://auth.example.com/register":
                    return MockHTTPClient.response(
                        status: 201,
                        headers: ["content-type": "application/json"],
                        body: #"{"client_id":"dyn-client-1"}"#
                    )
                case "https://auth.example.com/token":
                    return MockHTTPClient.response(
                        status: 200,
                        headers: ["content-type": "application/json"],
                        body: #"{"access_token":"tok-123","refresh_token":"ref-456","expires_in":3600}"#
                    )
                default:
                    return MockHTTPClient.response(status: 404, body: "")
            }
        }

        let plan = try await MCPOAuthDiscovery.discover(server: serverURL, challenge: nil, http: client)
        #expect(plan.resource == "https://mcp.example.com/v1/mcp")
        #expect(plan.scope == "mcp:tools")
        #expect(plan.tokenEndpoint.absoluteString == "https://auth.example.com/token")

        let oauth = MCPOAuthClient(plan: plan, http: client)
        let clientID = try await oauth.register(redirectURI: "http://127.0.0.1:51234/callback")
        #expect(clientID == "dyn-client-1")

        let pkce = MCPPKCE.generate()
        let authURL = try oauth.authorizationURL(
            clientID: clientID,
            redirectURI: "http://127.0.0.1:51234/callback",
            pkce: pkce,
            state: "st-99"
        )
        #expect(authURL.absoluteString.contains("code_challenge_method=S256"))
        #expect(authURL.absoluteString.contains("resource=https%3A%2F%2Fmcp.example.com%2Fv1%2Fmcp"))

        let tokens = try await oauth.exchange(
            code: "auth-code",
            clientID: clientID,
            redirectURI: "http://127.0.0.1:51234/callback",
            pkce: pkce,
            now: Date(timeIntervalSince1970: 1_000)
        )
        #expect(tokens.access == "tok-123")
        #expect(tokens.refresh == "ref-456")

        let ssrfServer = try #require(URL(string: "https://evil.example.com/mcp"))
        let inwardAS = try #require(URL(string: "https://169.254.169.254/latest/meta-data"))
        #expect(MCPOAuthDiscovery.mayAsk(inwardAS, for: ssrfServer) == false)
    }

    @Test("HTTPMCPTransport negotiates session ID, refreshes 401 token once, parses SSE, and sends DELETE on close")
    func streamableHTTPTransportFlow() async throws {
        let auth = MockAuth()
        let endpoint = try #require(URL(string: "https://mcp.example.com/mcp"))

        let http = MockHTTPClient { req in
            if req.method == "DELETE" {
                return MockHTTPClient.response(status: 204, body: "")
            }
            if req.method == "GET" {
                return MockHTTPClient.response(status: 405, body: "")
            }
            let authHeader = req.headers.first { $0.name.lowercased() == "authorization" }?.value
            if authHeader == "Bearer stale" {
                return MockHTTPClient.response(
                    status: 401,
                    headers: ["www-authenticate": #"Bearer scope="mcp:tools""#],
                    body: ""
                )
            }
            let doc = (try? AemiJSON.parse(req.body))?.root
            let method = doc?["method"].string ?? ""
            let id = doc?["id"].int ?? 0
            switch method {
                case "initialize":
                    let body =
                        "{\"jsonrpc\":\"2.0\",\"id\":\(id),\"result\":{\"protocolVersion\":\"2025-11-25\",\"capabilities\":{\"tools\":{\"listChanged\":false}},\"serverInfo\":{\"name\":\"http-srv\",\"version\":\"1.0\"}}}"
                    return MockHTTPClient.response(
                        status: 200,
                        headers: [
                            "content-type": "application/json",
                            "mcp-session-id": "sess-abc"
                        ],
                        body: body
                    )
                case "notifications/initialized":
                    return MockHTTPClient.response(status: 202, body: "")
                case "ping":
                    let sse = "event: message\ndata: {\"jsonrpc\":\"2.0\",\"id\":\(id),\"result\":{}}\n\n"
                    return MockHTTPClient.response(
                        status: 200,
                        headers: ["content-type": "text/event-stream"],
                        body: sse
                    )
                default:
                    return MockHTTPClient.response(status: 404, body: "")
            }
        }

        let transport = try HTTPMCPTransport(
            url: endpoint,
            userAgent: "AemiMCPTests/1.0",
            http: http,
            authorization: auth
        )
        let connection = MCPConnection(transport: transport, clientName: "tester", clientVersion: "1.0")
        let info = try await connection.start()
        #expect(info.name == "http-srv")

        try await connection.ping()
        await connection.close()

        let requests = http.recorded.withLock { $0 }
        let sawDelete = requests.contains { req in
            req.method == "DELETE"
                && req.headers.contains { $0.name == "Mcp-Session-Id" && $0.value == "sess-abc" }
        }
        #expect(sawDelete == true)
    }

    @Test("StdioTransport scrubs ambient secrets and communicates with a child process")
    func stdioChildProcessRoundtrip() async throws {
        let env = StdioLaunch.childEnvironment(
            inheriting: ["PATH": "/usr/bin:/bin", "ANTHROPIC_API_KEY": "sk-secret", "LC_ALL": "C"],
            adding: ["EXPLICIT_VAR": "1"]
        )
        #expect(env["ANTHROPIC_API_KEY"] == nil)
        #expect(env["PATH"] == "/usr/bin:/bin")
        #expect(env["LC_ALL"] == "C")
        #expect(env["EXPLICIT_VAR"] == "1")

        let script =
            "while IFS= read -r line; do "
            + "case \"$line\" in "
            + "*'\"initialize\"'*) printf '{\"jsonrpc\":\"2.0\",\"id\":1,\"result\":{\"protocolVersion\":\"2025-11-25\",\"capabilities\":{\"tools\":{}},\"serverInfo\":{\"name\":\"sh-mcp\",\"version\":\"0.1\"}}}\\n' ;; "
            + "*'\"ping\"'*) printf '{\"jsonrpc\":\"2.0\",\"id\":2,\"result\":{}}\\n' ;; "
            + "esac; done"
        let transport = StdioTransport(
            StdioLaunch(
                executable: "/bin/sh",
                arguments: ["-c", script],
                inheriting: ["PATH": "/usr/bin:/bin"]
            )
        )
        let pid = await transport.waitUntilRunning()
        #expect(pid != nil)

        let connection = MCPConnection(transport: transport, clientName: "tester", clientVersion: "1.0")
        let info = try await connection.start()
        #expect(info.name == "sh-mcp")
        try await connection.ping()
        await connection.close()
    }
}
