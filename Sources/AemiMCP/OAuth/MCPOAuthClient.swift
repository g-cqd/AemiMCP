internal import AemiJSON
public import Foundation

/// OAuth 2.1 public client registration (RFC 7591), authorization URL builder, PKCE code exchange, and refresh.
public struct MCPOAuthClient: Sendable {
    public let plan: MCPOAuthPlan
    public let clientName: String
    let http: any MCPHTTPClient

    public init(plan: MCPOAuthPlan, http: any MCPHTTPClient, clientName: String = "ask") {
        self.plan = plan
        self.http = http
        self.clientName = clientName
    }

    /// Dynamically registers a public client with `redirectURI` (RFC 7591).
    public func register(redirectURI: String) async throws(MCPOAuthError) -> String {
        guard let endpoint = plan.registrationEndpoint else {
            throw MCPOAuthError("the authorization server takes no registration; set mcp.<server>.oauth.clientId")
        }
        var writer = JSONStreamWriter(options: .rfc8259)
        MCPWire.object(&writer) { body in
            MCPWire.put(&body, "client_name", string: clientName)
            body.key("redirect_uris")
            body.beginArray()
            body.string(redirectURI)
            body.endArray()
            body.key("grant_types")
            body.beginArray()
            body.string("authorization_code")
            body.string("refresh_token")
            body.endArray()
            body.key("response_types")
            body.beginArray()
            body.string("code")
            body.endArray()
            MCPWire.put(&body, "token_endpoint_auth_method", string: "none")
            if let scope = plan.scope { MCPWire.put(&body, "scope", string: scope) }
        }
        let root = try await post(endpoint, body: writer.finish(), type: "application/json", accepting: [200, 201])
        guard let id = root["client_id"].string, !id.isEmpty else {
            throw MCPOAuthError("the registration gave no client id")
        }
        return id
    }

    /// Builds the browser authorization URL with PKCE S256 and RFC 8707 `resource`.
    public func authorizationURL(clientID: String, redirectURI: String, pkce: MCPPKCE, state: String)
        throws(MCPOAuthError) -> URL
    {
        var query: [(String, String)] = [
            ("response_type", "code"),
            ("client_id", clientID),
            ("redirect_uri", redirectURI),
            ("code_challenge", pkce.challenge),
            ("code_challenge_method", "S256"),
            ("state", state),
            ("resource", plan.resource)
        ]
        if let scope = plan.scope { query.append(("scope", scope)) }
        let separator = plan.authorizationEndpoint.query == nil ? "?" : "&"
        let text = plan.authorizationEndpoint.absoluteString + separator + MCPFormEncoding.query(query, spaceAs: "%20")
        guard let address = URL(string: text) else { throw MCPOAuthError("the authorization address does not parse") }
        return address
    }

    /// Exchanges an authorization code for access and refresh tokens.
    public func exchange(code: String, clientID: String, redirectURI: String, pkce: MCPPKCE, now: Date = Date())
        async throws(MCPOAuthError) -> MCPOAuthTokens
    {
        try await tokens(
            [
                ("grant_type", "authorization_code"),
                ("code", code),
                ("redirect_uri", redirectURI),
                ("client_id", clientID),
                ("code_verifier", pkce.verifier),
                ("resource", plan.resource)
            ],
            keeping: nil,
            now: now
        )
    }

    /// Refreshes `old` using its refresh token; preserves the previous refresh token when omitted from the reply.
    public func refresh(_ old: MCPOAuthTokens, clientID: String, now: Date = Date()) async throws(MCPOAuthError)
        -> MCPOAuthTokens
    {
        guard let refresh = old.refresh else { throw MCPOAuthError("there is no refresh token: sign in again") }
        return try await tokens(
            [
                ("grant_type", "refresh_token"),
                ("refresh_token", refresh),
                ("client_id", clientID),
                ("resource", plan.resource)
            ],
            keeping: refresh,
            now: now
        )
    }

    /// Refreshes `old` directly against `tokenEndpoint` without repeating metadata discovery.
    public static func refresh(
        _ old: MCPOAuthTokens,
        tokenEndpoint: URL,
        clientID: String,
        resource: String,
        http: any MCPHTTPClient,
        now: Date = Date()
    ) async throws(MCPOAuthError) -> MCPOAuthTokens {
        let plan = MCPOAuthPlan(
            issuer: tokenEndpoint,
            authorizationEndpoint: tokenEndpoint,
            tokenEndpoint: tokenEndpoint,
            registrationEndpoint: nil,
            scope: nil,
            resource: resource
        )
        return try await MCPOAuthClient(plan: plan, http: http).refresh(old, clientID: clientID, now: now)
    }

    private func tokens(_ form: [(String, String)], keeping refresh: String?, now: Date) async throws(MCPOAuthError)
        -> MCPOAuthTokens
    {
        let root = try await post(
            plan.tokenEndpoint,
            body: Array(MCPFormEncoding.query(form).utf8),
            type: "application/x-www-form-urlencoded",
            accepting: [200]
        )
        guard let access = root["access_token"].string, !access.isEmpty else {
            throw MCPOAuthError("the token reply had no access token")
        }
        return MCPOAuthTokens(
            access: access,
            refresh: root["refresh_token"].string ?? refresh,
            expires: root["expires_in"].double.map { now.addingTimeInterval($0) }
        )
    }

    private func post(_ url: URL, body: [UInt8], type: String, accepting: Set<Int>) async throws(MCPOAuthError) -> JSON
    {
        guard MCPEndpointPolicy.refusal(for: url, carriesCredential: true) == nil else {
            throw MCPOAuthError("the authorization endpoint is not secure")
        }
        let request = MCPHTTPRequest(
            url: url,
            method: "POST",
            headers: [("Content-Type", type), ("Accept", "application/json")],
            body: body,
            allowsRedirects: false
        )
        let reply: MCPHTTPResponse
        let bytes: [UInt8]
        do {
            reply = try await http.send(request)
            bytes = try await reply.collect(limit: 1 << 20)
        } catch {
            throw MCPOAuthError("the authorization server could not be reached")
        }
        let root = (try? AemiJSON.parse(bytes))?.root
        guard accepting.contains(reply.status), let root, root.isObject else {
            let code = root?["error"].string.map { ": \($0)" } ?? ""
            throw MCPOAuthError("the authorization server refused (HTTP \(reply.status)\(code))")
        }
        return root
    }
}
