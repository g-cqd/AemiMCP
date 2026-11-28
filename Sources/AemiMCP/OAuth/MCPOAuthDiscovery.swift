internal import AemiJSONCore
public import Foundation

/// OAuth 2.1 metadata discovery for MCP servers (RFC 9728 Protected Resource Metadata + RFC 8414 / OIDC).
public enum MCPOAuthDiscovery {
    public static func protectedResourceLocations(for server: URL, challenge: MCPAuthChallenge?) -> [URL] {
        if let named = challenge?.resourceMetadata { return [named] }
        let path = trimmedPath(server)
        let base = origin(server) + "/.well-known/oauth-protected-resource"
        return (path.isEmpty ? [base] : [base + path, base]).compactMap(URL.init(string:))
    }

    public static func authorizationServerLocations(issuer: URL) -> [URL] {
        let path = trimmedPath(issuer)
        let root = origin(issuer)
        let found =
            path.isEmpty
            ? [root + "/.well-known/oauth-authorization-server", root + "/.well-known/openid-configuration"]
            : [
                root + "/.well-known/oauth-authorization-server" + path,
                root + "/.well-known/openid-configuration" + path,
                root + path + "/.well-known/openid-configuration"
            ]
        return found.compactMap(URL.init(string:))
    }

    /// Canonical server URI (RFC 8707 §2): lowercase scheme and host, optional port, path without trailing slash.
    public static func canonical(_ url: URL) -> String { origin(url) + trimmedPath(url) }

    public static func discover(server: URL, challenge: MCPAuthChallenge?, http: any MCPHTTPClient)
        async throws(MCPOAuthError) -> MCPOAuthPlan
    {
        let resource = canonical(server)
        var issuer: URL?
        var scopes: [String] = []
        let named = challenge?.resourceMetadata.flatMap { mayAsk($0, for: server) ? $0 : nil }
        let locations =
            named.map { [$0] }
            ?? protectedResourceLocations(for: server, challenge: MCPAuthChallenge(scope: challenge?.scope))
        for location in locations {
            guard let root = await json(at: location, http: http) else { continue }
            if let namedResource = root["resource"].string {
                guard let url = URL(string: namedResource), canonical(url) == resource else {
                    throw MCPOAuthError("the server's metadata is for another resource")
                }
            }
            root["authorization_servers"]
                .forEachElement { if issuer == nil, let text = $0.string { issuer = URL(string: text) } }
            root["scopes_supported"].forEachElement { if let scope = $0.string { scopes.append(scope) } }
            break
        }
        guard let asked = issuer ?? URL(string: origin(server)) else {
            throw MCPOAuthError("the server's address has no origin to ask")
        }
        guard mayAsk(asked, for: server) else {
            throw MCPOAuthError(
                "the server names an authorization server that will not be asked: it must be https, and not a private address"
            )
        }
        let plan = try await authorizationServer(asked, http: http)
        return MCPOAuthPlan(
            issuer: asked,
            authorizationEndpoint: plan.authorize,
            tokenEndpoint: plan.token,
            registrationEndpoint: plan.register,
            scope: challenge?.scope ?? (scopes.isEmpty ? nil : scopes.joined(separator: " ")),
            resource: resource
        )
    }

    private static func authorizationServer(_ issuer: URL, http: any MCPHTTPClient) async throws(MCPOAuthError)
        -> (authorize: URL, token: URL, register: URL?)
    {
        for location in authorizationServerLocations(issuer: issuer) {
            guard let root = await json(at: location, http: http) else { continue }
            guard let named = root["issuer"].string.flatMap(URL.init(string:)), canonical(named) == canonical(issuer)
            else {
                throw MCPOAuthError("the authorization server's metadata names another issuer")
            }
            var methods: [String] = []
            root["code_challenge_methods_supported"]
                .forEachElement { if let method = $0.string { methods.append(method) } }
            guard methods.contains("S256") else {
                throw MCPOAuthError("the authorization server does not offer PKCE with S256")
            }
            guard let authorize = try endpoint(root["authorization_endpoint"]),
                let token = try endpoint(root["token_endpoint"])
            else {
                throw MCPOAuthError("the authorization server's metadata has no authorization or token endpoint")
            }
            return (authorize, token, try endpoint(root["registration_endpoint"]))
        }
        throw MCPOAuthError("no authorization server metadata was found for \(canonical(issuer))")
    }

    private static func endpoint(_ value: JSON) throws(MCPOAuthError) -> URL? {
        guard let text = value.string, let url = URL(string: text) else { return nil }
        if let refusal = MCPEndpointPolicy.refusal(for: url, carriesCredential: true) {
            throw MCPOAuthError("an endpoint: \(refusal)")
        }
        return url
    }

    /// Blocks SSRF to inward addresses unless `server` itself is inward.
    public static func mayAsk(_ url: URL, for server: URL) -> Bool {
        let inward = { (host: String) in host == "localhost" || MCPEndpointPolicy.isInwardAddress(host) }
        guard let host = MCPEndpointPolicy.host(of: url), let scheme = url.scheme?.lowercased() else {
            return false
        }
        let serverInward = inward(MCPEndpointPolicy.host(of: server) ?? "")
        if inward(host) { return serverInward }
        return scheme == "https" || (scheme == "http" && serverInward)
    }

    static func json(at url: URL, http: any MCPHTTPClient) async -> JSON? {
        let request = MCPHTTPRequest(
            url: url,
            method: "GET",
            headers: [("Accept", "application/json")],
            body: [],
            allowsRedirects: false
        )
        guard let reply = try? await http.send(request), reply.status == 200,
            let body = try? await reply.collect(limit: 1 << 20),
            let document = try? AemiJSON.parse(body), document.root.isObject
        else { return nil }
        return document.root
    }

    private static func origin(_ url: URL) -> String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let scheme = components?.scheme?.lowercased() ?? "https"
        let host = formatHost(components?.host?.lowercased() ?? "")
        let port = components?.port.map { ":\($0)" } ?? ""
        return scheme + "://" + host + port
    }

    private static func formatHost(_ host: String) -> String {
        host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
    }

    private static func trimmedPath(_ url: URL) -> String {
        var path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath ?? ""
        while path.hasSuffix("/") { path.removeLast() }
        return path
    }
}
