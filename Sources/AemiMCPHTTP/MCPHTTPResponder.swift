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
        private let maxBodyBytes: Int

        /// Creates a responder backed by an ``MCPServer``.
        public init(
            server: MCPServer,
            endpointPath: String = "/mcp",
            healthPath: String? = "/healthz",
            readinessPath: String? = nil,
            allowedOrigins: Set<String> = [],
            maxBodyBytes: Int = defaultMaxBodyBytes,
            healthHandler: ProbeHandler? = nil,
            readinessHandler: ProbeHandler? = nil
        ) {
            self.init(
                endpointPath: endpointPath,
                healthPath: healthPath,
                readinessPath: readinessPath,
                allowedOrigins: allowedOrigins,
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
            self.maxBodyBytes = maxBodyBytes
            self.handlePayload = handlePayload
        }

        public func respond(
            to request: HTTPRequest,
            body: RequestBody,
            context: RequestContext
        ) async -> ServerResponse {
            let path = Self.pathOnly(request.path)
            if let healthPath, request.method == .get, path == healthPath {
                if let healthHandler {
                    return Self.withNoStore(await healthHandler())
                }
                return Self.withNoStore(.json(Array(#"{"status":"ok"}"#.utf8), status: .ok))
            }
            if let readinessPath, request.method == .get, path == readinessPath {
                if let readinessHandler {
                    return Self.withNoStore(await readinessHandler())
                }
                return Self.withNoStore(.json(Array(#"{"ready":true}"#.utf8), status: .ok))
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

        private static func withCORSHeaders(
            _ response: ServerResponse,
            origin: String?,
            isPreflight: Bool
        ) -> ServerResponse {
            var copy = response
            if isPreflight {
                _ = copy.head.headerFields.setValue(corsAllowedMethods, for: .accessControlAllowMethods)
                _ = copy.head.headerFields.setValue(corsAllowedHeaders, for: .accessControlAllowHeaders)
                _ = copy.head.headerFields.setValue(corsExposeHeaders, for: .accessControlExposeHeaders)
                _ = copy.head.headerFields.setValue(corsMaxAge, for: .accessControlMaxAge)
                _ = copy.head.headerFields.append("Origin", for: .vary)
                if let origin {
                    _ = copy.head.headerFields.setValue(origin, for: .accessControlAllowOrigin)
                }
            } else if let origin {
                _ = copy.head.headerFields.setValue(origin, for: .accessControlAllowOrigin)
                _ = copy.head.headerFields.setValue(corsExposeHeaders, for: .accessControlExposeHeaders)
                _ = copy.head.headerFields.append("Origin", for: .vary)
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

        /// Validates an inbound HTTP `Origin` header against loopback origins (`localhost`, `127.0.0.1`, `[::1]`)
        /// plus the normalized lowercase `allowlist`.
        public static func isAllowedOrigin(_ origin: String, allowlist: Set<String>) -> Bool {
            let trimmed = origin.lowercased()
            let normalizedAllowlist = Set(allowlist.map { $0.lowercased() })
            if normalizedAllowlist.contains(trimmed) { return true }
            let loopbackPrefixes = [
                "http://localhost", "https://localhost",
                "http://127.0.0.1", "https://127.0.0.1",
                "http://[::1]", "https://[::1]"
            ]
            for prefix in loopbackPrefixes where trimmed == prefix || trimmed.hasPrefix("\(prefix):") {
                return true
            }
            return false
        }
    }
#endif
