internal import AemiJSONCore
internal import AemiJSONEngine
internal import AemiJSONRPC
internal import OrderedCollections

/// What the async and the synchronous server share: reading a message, the `initialize` result, the tool-call outcome, and
/// writing the reply.
enum MCPDispatch {
    /// A message, sorted into what the server does with it.
    enum Incoming {
        /// Answer at once with these bytes (an unreadable message or a stray response), or say nothing.
        case reply([UInt8]?)
        case request(JSONRPCRequest)
        case notification(JSONRPCNotification)
    }

    /// Sorts one message. Responses are ignored: this server makes no requests, and JSON-RPC never answers a response.
    static func read(_ payload: [UInt8], _ configuration: MCPServerConfiguration) -> Incoming {
        if JSONNesting.depth(of: payload, stoppingAbove: configuration.maximumNesting) > configuration.maximumNesting {
            return refuse("the message is nested deeper than \(configuration.maximumNesting) levels", id: nil)
        }
        let message: JSONRPCMessage
        do {
            message = try JSONRPCMessage(parsing: payload)
        } catch {
            return .reply(try? error.response())
        }
        switch message {
            case .notification(let notification): return .notification(notification)
            case .response: return .reply(nil)
            case .request(let request):
                guard !request.method.isEmpty else { return refuse("method is empty", id: request.id) }
                if configuration.rejectsUnknownMembers, let extra = unknownMember(payload) {
                    return refuse("the only members are jsonrpc, id, method and params, not \(extra)", id: request.id)
                }
                return .request(request)
        }
    }

    private static let requestMembers: Set<String> = ["jsonrpc", "id", "method", "params"]

    /// The first member of the message that a request does not have, if any.
    private static func unknownMember(_ payload: [UInt8]) -> String? {
        guard let root = try? AemiJSON.parse(payload).root else { return nil }
        var extra: String?
        root.forEachMember { key, _ in
            if extra == nil, !requestMembers.contains(key) { extra = key }
        }
        return extra
    }

    private static func refuse(_ reason: String, id: JSONRPCID?) -> Incoming {
        let error = JSONRPCError(code: JSONRPCError.invalidRequest, message: "invalid request: \(reason)")
        return .reply(try? JSONRPC.response(id: id, error: error))
    }

    /// The reply to `request`.
    static func reply(to request: JSONRPCRequest, _ outcome: Result<JSONValue, JSONRPCError>) -> [UInt8]? {
        switch outcome {
            case .success(let value): try? JSONRPC.response(id: request.id, result: value)
            case .failure(let error): try? JSONRPC.response(id: request.id, error: error)
        }
    }

    /// A refusal before the method is looked at, or nil when `request` may be dispatched.
    static func precheck(_ request: JSONRPCRequest) -> JSONRPCError? {
        guard let params = request.params, !params.isObject else { return nil }
        return JSONRPCError(code: JSONRPCError.invalidParams, message: "params must be an object")
    }

    static func methodNotFound(_ method: String) -> Result<JSONValue, JSONRPCError> {
        .failure(JSONRPCError(code: JSONRPCError.methodNotFound, message: "Method not found: \(method)"))
    }

    static func initializeResult(_ configuration: MCPServerConfiguration, _ params: JSON?)
        -> Result<JSONValue, JSONRPCError>
    {
        let requested = params?["protocolVersion"].string
        if configuration.requireProtocolVersion, requested == nil {
            return .failure(
                JSONRPCError(code: JSONRPCError.invalidParams, message: "initialize requires protocolVersion")
            )
        }
        let negotiated =
            requested.flatMap { configuration.protocolVersions.contains($0) ? $0 : nil }
            ?? configuration.protocolVersions[0]
        var capabilities: OrderedDictionary<String, JSONValue> = [:]
        if configuration.supportsTools {
            capabilities["tools"] = .object(["listChanged": .bool(configuration.toolsListChanged)])
        }
        if configuration.supportsResources {
            capabilities["resources"] = .object([
                "subscribe": .bool(configuration.resourcesSubscribe),
                "listChanged": .bool(configuration.resourcesListChanged)
            ])
        }
        var serverInfo: OrderedDictionary<String, JSONValue> = ["name": .string(configuration.name)]
        serverInfo["title"] = configuration.title.map(JSONValue.string)
        serverInfo["version"] = .string(configuration.version)
        var result: OrderedDictionary<String, JSONValue> = [
            "protocolVersion": .string(negotiated),
            "capabilities": .object(capabilities),
            "serverInfo": .object(serverInfo)
        ]
        result["instructions"] = configuration.instructions.map(JSONValue.string)
        return .success(.object(result))
    }

    /// The tool's name and arguments from `tools/call` params, or the outcome that answers a call that cannot be made.
    static func toolCall(_ params: JSON?) -> Result<(String, MCPToolArguments), ToolCallRefusal> {
        guard let name = params?["name"].string, !name.isEmpty else {
            let error = JSONRPCError(code: JSONRPCError.invalidParams, message: "tools/call requires a tool name")
            return .failure(ToolCallRefusal(outcome: .failure(error)))
        }
        do {
            return .success((name, try MCPToolArguments(params?["arguments"])))
        } catch {
            return .failure(ToolCallRefusal(outcome: .success(MCPToolResult.error(error.message).jsonValue)))
        }
    }

    /// Why a tool call was not made, with the outcome that answers it.
    struct ToolCallRefusal: Error {
        let outcome: Result<JSONValue, JSONRPCError>
    }

    /// What a tool's error becomes: a `JSONRPCError` is a protocol error; anything else is a tool result with `isError`.
    static func toolFailure(_ error: any Error) -> Result<JSONValue, JSONRPCError> {
        if let rpc = error as? JSONRPCError { return .failure(rpc) }
        let message = (error as? MCPToolArguments.ValidationError)?.message ?? String(describing: error)
        return .success(MCPToolResult.error(message).jsonValue)
    }

    /// What a listing or read handler's error becomes: a `JSONRPCError` as it is, anything else an internal error.
    static func handlerFailure(_ error: any Error) -> JSONRPCError {
        (error as? JSONRPCError)
            ?? JSONRPCError(code: JSONRPCError.internalError, message: String(describing: error))
    }
}
