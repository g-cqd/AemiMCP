internal import AemiJSONCore
internal import AemiJSONRPC
internal import OrderedCollections

extension MCPServer {
    func runCallTool(_ params: JSON?) async -> Result<JSONValue, JSONRPCError> {
        guard let handler = callToolHandler else {
            return .failure(JSONRPCError(code: JSONRPCError.methodNotFound, message: "No tools registered"))
        }
        switch MCPDispatch.toolCall(params) {
            case .failure(let refusal):
                return refusal.outcome
            case .success(let (name, arguments)):
                do {
                    return .success(try await handler(name, arguments).jsonValue)
                } catch {
                    return MCPDispatch.toolFailure(error)
                }
        }
    }

    func runReadResource(_ params: JSON?) async -> Result<JSONValue, JSONRPCError> {
        guard let uri = params?["uri"].string, !uri.isEmpty else {
            return .failure(JSONRPCError(code: JSONRPCError.invalidParams, message: "resources/read requires 'uri'"))
        }
        guard let handler = readResourceHandler else {
            return .failure(JSONRPCError(code: JSONRPCError.invalidParams, message: "Unsupported resource URI: \(uri)"))
        }
        return await listing("contents", { try await handler(uri) }, \.jsonValue)
    }

    /// `{key: [...]}` from what `handler` lists, `[]` when there is no handler.
    func listing<Item>(
        _ key: String,
        _ handler: (@Sendable () async throws -> [Item])?,
        _ encode: (Item) -> JSONValue
    ) async -> Result<JSONValue, JSONRPCError> {
        guard let handler else { return .success(.object([key: .array([])])) }
        do {
            return .success(.object([key: .array(try await handler().map(encode))]))
        } catch {
            return .failure(MCPDispatch.handlerFailure(error))
        }
    }
}
