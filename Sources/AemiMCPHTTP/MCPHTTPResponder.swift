#if HTTP
    public import AemiHTTP
    public import AemiMCP

    /// Hardened Streamable HTTP server responder for an MCP endpoint (`POST /mcp`) running on `g-cqd/HTTP`.
    ///
    /// Enforces:
    /// - Default-deny `Origin` validation (loopback origins plus explicit `allowedOrigins` allowlist; rejects cross-site
    ///   browser requests with `403 Forbidden` to defeat DNS rebinding and CSRF).
    /// - Strict request body ceiling (`1 MiB` by default, returning `413 Content Too Large` when exceeded).
    /// - Single-object JSON-RPC 2.0 dispatch (`202 Accepted` for notifications, `200 OK` `application/json` for responses).
    /// - Optional `GET /healthz` probe returning `200 OK` `{"status":"ok"}`.
    public struct MCPHTTPResponder: HTTPResponder, Sendable {
        /// Default maximum accepted HTTP request body size (1 MiB).
        public static let defaultMaxBodyBytes = 1_048_576

        private let handlePayload: @Sendable ([UInt8]) async -> [UInt8]?
        private let endpointPath: String
        private let healthPath: String?
        private let allowedOrigins: Set<String>
        private let maxBodyBytes: Int

        /// Creates a responder backed by an ``MCPServer``.
        public init(
            server: MCPServer,
            endpointPath: String = "/mcp",
            healthPath: String? = "/healthz",
            allowedOrigins: Set<String> = [],
            maxBodyBytes: Int = defaultMaxBodyBytes
        ) {
            self.init(
                endpointPath: endpointPath,
                healthPath: healthPath,
                allowedOrigins: allowedOrigins,
                maxBodyBytes: maxBodyBytes,
                handlePayload: { await server.handle($0) }
            )
        }

        /// Creates a responder backed by a custom raw JSON-RPC payload handler.
        public init(
            endpointPath: String = "/mcp",
            healthPath: String? = "/healthz",
            allowedOrigins: Set<String> = [],
            maxBodyBytes: Int = defaultMaxBodyBytes,
            handlePayload: @escaping @Sendable ([UInt8]) async -> [UInt8]?
        ) {
            self.endpointPath = endpointPath
            self.healthPath = healthPath
            self.allowedOrigins = Set(allowedOrigins.map { $0.lowercased() })
            self.maxBodyBytes = maxBodyBytes
            self.handlePayload = handlePayload
        }

        public func respond(
            to request: HTTPRequest,
            body: RequestBody,
            context: RequestContext
        ) async -> ServerResponse {
            let path = request.path
            if let healthPath, request.method == .get, path == healthPath {
                return .json(Array(#"{"status":"ok"}"#.utf8), status: .ok)
            }
            guard path == endpointPath else {
                return .status(.notFound)
            }
            guard request.method == .post else {
                return .status(.methodNotAllowed)
            }
            if let origin = request.headerFields[.origin], !Self.isAllowedOrigin(origin, allowlist: allowedOrigins) {
                return .text("Origin not allowed.", status: .forbidden)
            }
            guard let payload = await body.collect(maximum: maxBodyBytes) else {
                return .text("Request body exceeds \(maxBodyBytes) bytes.", status: .contentTooLarge)
            }
            guard let reply = await handlePayload(payload) else {
                return .status(.accepted)
            }
            return .json(reply, status: .ok)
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
