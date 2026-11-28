public import AemiJSONCore
public import AemiJSONRPC
internal import OrderedCollections

/// Synchronous single-message MCP server for request/response bridges over blocking sockets or pipes. Tools only.
public struct MCPSyncServer: Sendable {
    public typealias ToolCallHandler = @Sendable (String, MCPToolArguments) throws -> MCPToolResult

    /// Server identity and capabilities.
    public let configuration: MCPServerConfiguration
    /// Static tools advertised by `tools/list`.
    public let tools: [MCPTool]
    /// Whether `tools/call` answers an unknown tool name with `-32602` instead of an `isError: true` tool result.
    public let rejectUnknownToolAsInvalidParams: Bool
    private let toolNames: Set<String>
    private let callTool: ToolCallHandler

    public init(
        configuration: MCPServerConfiguration,
        tools: [MCPTool],
        rejectUnknownToolAsInvalidParams: Bool = false,
        callTool: @escaping ToolCallHandler
    ) {
        var adjusted = configuration
        adjusted.supportsResources = false
        self.configuration = adjusted
        self.tools = tools
        self.rejectUnknownToolAsInvalidParams = rejectUnknownToolAsInvalidParams
        self.toolNames = Set(tools.map(\.name))
        self.callTool = callTool
    }

    /// The unframed reply to one raw JSON-RPC 2.0 message, or nil for a notification.
    public func handle(_ payload: [UInt8]) -> [UInt8]? {
        switch MCPDispatch.read(payload) {
            case .reply(let bytes): bytes
            case .notification: nil
            case .request(let request): MCPDispatch.reply(to: request, dispatch(request))
        }
    }

    /// Dispatches one parsed request.
    public func dispatch(_ request: JSONRPCRequest) -> Result<JSONValue, JSONRPCError> {
        if let refusal = MCPDispatch.precheck(request) { return .failure(refusal) }
        switch request.method {
            case "initialize": return MCPDispatch.initializeResult(configuration, request.params)
            case "ping": return .success(.object([:]))
            case "tools/list": return .success(.object(["tools": .array(tools.map(\.jsonValue))]))
            case "tools/call": return runCallTool(request.params)
            default: return MCPDispatch.methodNotFound(request.method)
        }
    }

    private func runCallTool(_ params: JSON?) -> Result<JSONValue, JSONRPCError> {
        switch MCPDispatch.toolCall(params) {
            case .failure(let refusal):
                return refusal.outcome
            case .success(let (name, arguments)):
                if rejectUnknownToolAsInvalidParams, !toolNames.contains(name) {
                    return .failure(JSONRPCError(code: JSONRPCError.invalidParams, message: "unknown tool"))
                }
                do {
                    return .success(try callTool(name, arguments).jsonValue)
                } catch {
                    return MCPDispatch.toolFailure(error)
                }
        }
    }
}
