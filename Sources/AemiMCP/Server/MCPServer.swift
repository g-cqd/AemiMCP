public import AemiJSONCore
public import AemiJSONRPC
internal import OrderedCollections
internal import Synchronization

/// Asynchronous Model Context Protocol server dispatcher over JSON-RPC 2.0.
///
/// Handles `initialize`, `notifications/initialized`, `ping`, `notifications/cancelled` (cancelling in-flight request
/// tasks and suppressing their responses), `tools/list`, `tools/call`, `resources/list`, `resources/templates/list`,
/// and `resources/read`. Transport-agnostic: feed raw unframed UTF-8 messages to ``handle(_:)`` from stdio or HTTP.
public final class MCPServer: Sendable {
    public typealias ToolListHandler = @Sendable () async throws -> [MCPTool]
    public typealias ToolCallHandler = @Sendable (String, MCPToolArguments) async throws -> MCPToolResult
    public typealias ResourceListHandler = @Sendable () async throws -> [MCPResource]
    public typealias ResourceTemplatesHandler = @Sendable () async throws -> [MCPResourceTemplate]
    public typealias ResourceReadHandler = @Sendable (String) async throws -> [MCPResourceContents]

    private struct InFlightState {
        var cancelled: Set<JSONRPCID> = []
        var tasks: [JSONRPCID: Task<Result<JSONValue, JSONRPCError>, Never>] = [:]
    }

    /// Server identity and advertised capabilities.
    public let configuration: MCPServerConfiguration
    let listToolsHandler: ToolListHandler?
    let callToolHandler: ToolCallHandler?
    let listResourcesHandler: ResourceListHandler?
    let listTemplatesHandler: ResourceTemplatesHandler?
    let readResourceHandler: ResourceReadHandler?
    private let inFlight = Mutex(InFlightState())

    /// Creates an MCP server with async handlers for tools and optional resources.
    public init(
        configuration: MCPServerConfiguration,
        listTools: ToolListHandler? = nil,
        callTool: ToolCallHandler? = nil,
        listResources: ResourceListHandler? = nil,
        listResourceTemplates: ResourceTemplatesHandler? = nil,
        readResource: ResourceReadHandler? = nil
    ) {
        var adjusted = configuration
        if listResources != nil || listResourceTemplates != nil || readResource != nil {
            adjusted.supportsResources = true
        }
        self.configuration = adjusted
        self.listToolsHandler = listTools
        self.callToolHandler = callTool
        self.listResourcesHandler = listResources
        self.listTemplatesHandler = listResourceTemplates
        self.readResourceHandler = readResource
    }

    /// Convenience initializer for servers with a fixed tool catalog.
    public convenience init(
        configuration: MCPServerConfiguration,
        tools: [MCPTool],
        callTool: @escaping ToolCallHandler,
        listResources: ResourceListHandler? = nil,
        listResourceTemplates: ResourceTemplatesHandler? = nil,
        readResource: ResourceReadHandler? = nil
    ) {
        self.init(
            configuration: configuration,
            listTools: { tools },
            callTool: callTool,
            listResources: listResources,
            listResourceTemplates: listResourceTemplates,
            readResource: readResource
        )
    }

    /// The unframed reply to one raw JSON-RPC 2.0 message, or nil for notifications and cancelled requests.
    public func handle(_ payload: [UInt8]) async -> [UInt8]? {
        switch MCPDispatch.read(payload, configuration) {
            case .reply(let bytes):
                return bytes
            case .notification(let notification):
                handleNotification(notification)
                return nil
            case .request(let request):
                return await handleRequest(request)
        }
    }

    /// Dispatches one parsed ``JSONRPCRequest`` directly.
    public func dispatch(_ request: JSONRPCRequest) async -> Result<JSONValue, JSONRPCError> {
        if let refusal = MCPDispatch.precheck(request) { return .failure(refusal) }
        let tools = configuration.supportsTools
        let resources = configuration.supportsResources
        switch request.method {
            case "initialize": return MCPDispatch.initializeResult(configuration, request.params)
            case "ping": return .success(.object([:]))
            case "tools/list" where tools: return await listing("tools", listToolsHandler, \.jsonValue)
            case "tools/call" where tools: return await runCallTool(request.params)
            case "resources/list" where resources:
                return await listing("resources", listResourcesHandler, \.jsonValue)
            case "resources/templates/list" where resources:
                return await listing("resourceTemplates", listTemplatesHandler, \.jsonValue)
            case "resources/read" where resources: return await runReadResource(request.params)
            default: return MCPDispatch.methodNotFound(request.method)
        }
    }

    // MARK: - Internal lifecycle & cancellation

    private func handleNotification(_ notification: JSONRPCNotification) {
        guard notification.method == "notifications/cancelled",
            let params = notification.params
        else { return }
        let rawID = params["requestId"]
        let cancelledID: JSONRPCID? =
            if let number = rawID.int {
                .number(Int64(number))
            } else if let text = rawID.string {
                .string(text)
            } else {
                nil
            }
        guard let cancelledID else { return }
        let running = inFlight.withLock { state -> Task<Result<JSONValue, JSONRPCError>, Never>? in
            state.cancelled.insert(cancelledID)
            return state.tasks[cancelledID]
        }
        running?.cancel()
    }

    private func handleRequest(_ request: JSONRPCRequest) async -> [UInt8]? {
        let alreadyCancelled = inFlight.withLock { state in
            state.cancelled.remove(request.id) != nil
        }
        if alreadyCancelled { return nil }

        let task = Task { await self.dispatch(request) }
        inFlight.withLock { state in
            if state.cancelled.contains(request.id) {
                task.cancel()
            } else {
                state.tasks[request.id] = task
            }
        }
        let outcome = await task.value
        let suppressed = inFlight.withLock { state -> Bool in
            state.tasks.removeValue(forKey: request.id)
            return state.cancelled.remove(request.id) != nil
        }
        if suppressed { return nil }
        return MCPDispatch.reply(to: request, outcome)
    }
}
