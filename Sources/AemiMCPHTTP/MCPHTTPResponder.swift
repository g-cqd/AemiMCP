#if HTTP
    public import AemiHTTP
    public import AemiMCP

    /// Hardened Streamable HTTP server responder for an MCP endpoint (`POST /mcp`, `OPTIONS /mcp`) running on `g-cqd/AemiHTTP`.
    ///
    /// Enforces:
    /// - Default-deny `Origin` validation (loopback origins plus explicit `allowedOrigins` allowlist; rejects cross-site
    ///   browser requests with `403 Forbidden` to defeat DNS rebinding and CSRF).
    /// - CORS preflight handling (`OPTIONS /mcp` → `204 No Content` with `Vary: Origin` and `Access-Control-*` headers,
    ///   or `403 Forbidden` on disallowed `Origin`) and RFC 9110 §15.5.6 `Allow: POST, OPTIONS` on `405`.
    /// - Strict request body ceiling (`1 MiB` by default, returning `413 Content Too Large` when exceeded).
    /// - Single-object JSON-RPC 2.0 dispatch (`202 Accepted` for notifications, `200 OK` `application/json` for responses)
    ///   with `Cache-Control: no-store`.
    /// - Optional `GET /healthz` and `GET /readyz` probes with pluggable handlers.
    public struct MCPHTTPResponder: HTTPResponder, Sendable {
        /// Default maximum accepted HTTP request body size (1 MiB).
        public static let defaultMaxBodyBytes = 1_048_576

        /// Pluggable probe handler returning a complete ``ServerResponse`` for `/healthz` or `/readyz`.
        public typealias ProbeHandler = @Sendable () async -> ServerResponse

        private static let corsAllowedMethods = "POST, OPTIONS"
        private static let corsAllowedHeaders =
            "content-type, mcp-session-id, mcp-protocol-version, last-event-id"
        private static let corsExposeHeaders = "mcp-session-id"
        private static let corsMaxAge = "86400"

        private let handlePayload: @Sendable ([UInt8]) async -> [UInt8]?
        private let endpointPath: String
        private let healthPath: String?
        private let readinessPath: String?
        private let healthHandler: ProbeHandler?
        private let readinessHandler: ProbeHandler?
        private let allowedOrigins: Set<String>
        private let allowedHosts: Set<String>
        private let maxBodyBytes: Int

        // @dolly:disable exact-clone -- the two public initializers take the same options with the same defaults; the
        // server one forwards to the payload one, and Swift has no way to share a parameter list
        /// Creates a responder backed by an ``MCPServer``.
        public init(
            server: MCPServer,
            endpointPath: String = "/mcp",
            healthPath: String? = "/healthz",
            readinessPath: String? = nil,
            allowedOrigins: Set<String> = [],
            allowedHosts: Set<String> = [],
            maxBodyBytes: Int = defaultMaxBodyBytes,
            healthHandler: ProbeHandler? = nil,
            readinessHandler: ProbeHandler? = nil
        ) {
            self.init(
                endpointPath: endpointPath,
                healthPath: healthPath,
                readinessPath: readinessPath,
                allowedOrigins: allowedOrigins,
                allowedHosts: allowedHosts,
                maxBodyBytes: maxBodyBytes,
                healthHandler: healthHandler,
                readinessHandler: readinessHandler,
                handlePayload: { await server.handle($0) }
            )
        }

        /// Creates a responder backed by a custom raw JSON-RPC payload handler.
        public init(
            endpointPath: String = "/mcp",
            healthPath: String? = "/healthz",
            readinessPath: String? = nil,
            allowedOrigins: Set<String> = [],
            allowedHosts: Set<String> = [],
            maxBodyBytes: Int = defaultMaxBodyBytes,
            healthHandler: ProbeHandler? = nil,
            readinessHandler: ProbeHandler? = nil,
            handlePayload: @escaping @Sendable ([UInt8]) async -> [UInt8]?
        ) {
            self.endpointPath = endpointPath
            self.healthPath = healthPath
            self.readinessPath = readinessPath
            self.healthHandler = healthHandler
            self.readinessHandler = readinessHandler
            self.allowedOrigins = Set(allowedOrigins.map { $0.lowercased() })
            self.allowedHosts = Set(allowedHosts.map { $0.lowercased() })
            self.maxBodyBytes = maxBodyBytes
            self.handlePayload = handlePayload
        }
        // @dolly:enable exact-clone

        public func respond(
            to request: HTTPRequest,
            body: RequestBody,
            context: RequestContext
        ) async -> ServerResponse {
            // Defend against DNS rebinding on every route (MCP Streamable HTTP / CVE-2025-66416):
            // validate Host / :authority against loopback plus explicit allowlist before dispatching.
            let authority = request.headerFields[.host] ?? request.authority
            if let authority, !authority.isEmpty,
                !Self.isAllowedHost(authority, allowlist: allowedHosts, allowedOrigins: allowedOrigins)
            {
                return Self.withNoStore(.text("Host not allowed.", status: .forbidden))
            }
            let path = Self.pathOnly(request.path)
            if let healthPath, request.method == .get, path == healthPath {
                return await Self.probe(healthHandler, otherwise: #"{"status":"ok"}"#)
            }
            if let readinessPath, request.method == .get, path == readinessPath {
                return await Self.probe(readinessHandler, otherwise: #"{"ready":true}"#)
            }
            guard path == endpointPath else {
                return Self.withNoStore(.status(.notFound))
            }
            let origin = request.headerFields[.origin]
            if request.method == .options {
                return preflightResponse(origin: origin)
            }
            guard request.method == .post else {
                var head = HTTPResponse(status: .methodNotAllowed)
                _ = head.headerFields.setValue(Self.corsAllowedMethods, for: .allow)
                return Self.withNoStore(ServerResponse(head))
            }
            if let origin, !Self.isAllowedOrigin(origin, allowlist: allowedOrigins) {
                return Self.withNoStore(.text("Origin not allowed.", status: .forbidden))
            }
            guard let payload = await body.collect(maximum: maxBodyBytes) else {
                return Self.withNoStore(
                    .text("Request body exceeds \(maxBodyBytes) bytes.", status: .contentTooLarge)
                )
            }
            let base: ServerResponse =
                if let reply = await handlePayload(payload) {
                    .json(reply, status: .ok)
                } else {
                    .status(.accepted)
                }
            return Self.withCORSHeaders(Self.withNoStore(base), origin: origin, isPreflight: false)
        }

        private func preflightResponse(origin: String?) -> ServerResponse {
            if let origin, !Self.isAllowedOrigin(origin, allowlist: allowedOrigins) {
                return Self.withCORSHeaders(
                    Self.withNoStore(.text("Origin not allowed.", status: .forbidden)),
                    origin: nil,
                    isPreflight: true
                )
            }
            return Self.withCORSHeaders(
                Self.withNoStore(.status(.noContent)),
                origin: origin,
                isPreflight: true
            )
        }

        /// A probe's own response, or `otherwise` as a 200 JSON body; never cached either way.
        private static func probe(_ handler: ProbeHandler?, otherwise body: String) async -> ServerResponse {
            if let handler {
                return withNoStore(await handler())
            }
            return withNoStore(.json(Array(body.utf8), status: .ok))
        }

        /// A preflight always gets the allowed methods, headers and max age, and `Vary: Origin`; any response with an
        /// `origin` gets it echoed, the exposed headers, and `Vary: Origin`.
        private static func withCORSHeaders(
            _ response: ServerResponse,
            origin: String?,
            isPreflight: Bool
        ) -> ServerResponse {
            var copy = response
            if isPreflight {
                _ = copy.head.headerFields.setValue(corsAllowedMethods, for: .accessControlAllowMethods)
                _ = copy.head.headerFields.setValue(corsAllowedHeaders, for: .accessControlAllowHeaders)
                _ = copy.head.headerFields.setValue(corsMaxAge, for: .accessControlMaxAge)
            }
            guard isPreflight || origin != nil else { return copy }
            _ = copy.head.headerFields.setValue(corsExposeHeaders, for: .accessControlExposeHeaders)
            _ = copy.head.headerFields.append("Origin", for: .vary)
            if let origin {
                _ = copy.head.headerFields.setValue(origin, for: .accessControlAllowOrigin)
            }
            return copy
        }

        private static func withNoStore(_ response: ServerResponse) -> ServerResponse {
            var copy = response
            if !copy.head.headerFields.contains(.cacheControl) {
                _ = copy.head.headerFields.setValue("no-store", for: .cacheControl)
            }
            return copy
        }

        private static func pathOnly(_ target: String) -> Substring {
            target.prefix { $0 != "?" && $0 != "#" }
        }

        /// Validates an inbound HTTP `Origin` header against loopback origins (`localhost`, `127.0.0.1`, `[::1]`
        /// with an optional valid numeric port `1...65535`) plus the normalized lowercase `allowlist`.
        public static func isAllowedOrigin(_ origin: String, allowlist: Set<String>) -> Bool {
            let trimmed = origin.lowercased()
            let normalizedAllowlist = Set(allowlist.map { $0.lowercased() })
            if normalizedAllowlist.contains(trimmed) { return true }
            let authority: Substring
            if trimmed.hasPrefix("http://") {
                authority = trimmed.dropFirst(7)
            } else if trimmed.hasPrefix("https://") {
                authority = trimmed.dropFirst(8)
            } else {
                return false
            }
            return isLoopbackAuthority(authority)
        }

        /// Validates an inbound HTTP `Host` header / HTTP/2 `:authority` against loopback hosts (`localhost`,
        /// `127.0.0.1`, `[::1]` with an optional valid numeric port) plus explicit `allowlist` hosts (or the host
        /// portion of any explicitly allowlisted `Origin`). Rejects DNS-rebinding authorities.
        public static func isAllowedHost(
            _ host: String,
            allowlist: Set<String> = [],
            allowedOrigins: Set<String> = []
        ) -> Bool {
            let trimmed = host.lowercased()
            guard !trimmed.isEmpty else { return false }
            if isLoopbackAuthority(trimmed[...]) { return true }
            for entry in allowlist where entry.lowercased() == trimmed { return true }
            let bareHost = stripValidPort(from: trimmed[...])
            if let bareHost {
                for entry in allowlist where entry.lowercased() == bareHost { return true }
                for origin in allowedOrigins {
                    let lower = origin.lowercased()
                    let originAuthority: Substring? =
                        if lower.hasPrefix("http://") {
                            lower.dropFirst(7)
                        } else if lower.hasPrefix("https://") {
                            lower.dropFirst(8)
                        } else {
                            nil
                        }
                    if let originAuthority,
                        originAuthority == trimmed || stripValidPort(from: originAuthority) == bareHost
                    {
                        return true
                    }
                }
            }
            return false
        }

        private static func isLoopbackAuthority(_ authority: Substring) -> Bool {
            guard let host = stripValidPort(from: authority) else { return false }
            return host == "localhost" || host == "127.0.0.1" || host == "[::1]"
        }

        /// Splits `host[:port]`, returning the bare host when the authority contains no userinfo/path/query
        /// and any port suffix is a valid decimal integer in `1...65535`.
        private static func stripValidPort(from authority: Substring) -> Substring? {
            guard !authority.isEmpty else { return nil }
            for ch in authority where ch == "/" || ch == "?" || ch == "#" || ch == "@" || ch == "\\" || ch.isWhitespace
            {
                return nil
            }
            if authority.hasPrefix("[") {
                guard let close = authority.firstIndex(of: "]") else { return nil }
                let host = authority[...close]
                let after = authority.index(after: close)
                if after == authority.endIndex { return host }
                guard authority[after] == ":" else { return nil }
                let portText = authority[authority.index(after: after)...]
                return isValidPort(portText) ? host : nil
            }
            if let colon = authority.firstIndex(of: ":") {
                let host = authority[..<colon]
                let portText = authority[authority.index(after: colon)...]
                guard !host.isEmpty, isValidPort(portText) else { return nil }
                return host
            }
            return authority
        }

        private static func isValidPort(_ portText: Substring) -> Bool {
            guard !portText.isEmpty, portText.count <= 5, portText.allSatisfy(\.isASCII),
                portText.allSatisfy(\.isNumber)
            else { return false }
            guard let value = Int(portText), (1 ... 65_535).contains(value) else { return false }
            return true
        }
    }
#endif
