public import AemiJSONCore
internal import OrderedCollections

/// What a `tools/call` invocation returned.
public struct MCPToolResult: Sendable, Equatable {
    /// Content blocks in display order.
    public let content: [MCPContent]
    /// Raw UTF-8 JSON bytes of `structuredContent` when present.
    public let structuredContent: [UInt8]?
    /// `true` when the tool executed and reported a domain/tool error in `content`.
    public let isError: Bool

    /// Creates a tool result.
    public init(content: [MCPContent], structuredContent: [UInt8]? = nil, isError: Bool = false) {
        self.content = content
        self.structuredContent = structuredContent
        self.isError = isError
    }

    /// A successful text result.
    public static func text(_ text: String, isError: Bool = false) -> MCPToolResult {
        MCPToolResult(content: [.text(text)], structuredContent: nil, isError: isError)
    }

    /// A domain/tool error result carrying `message` as text with `isError: true`.
    public static func error(_ message: String) -> MCPToolResult {
        MCPToolResult(content: [.text(message)], structuredContent: nil, isError: true)
    }

    /// An image result with optional accompanying caption text.
    public static func image(base64: String, mimeType: String, text: String? = nil) -> MCPToolResult {
        var blocks: [MCPContent] = [.image(mimeType: mimeType, base64: base64)]
        if let text { blocks.append(.text(text)) }
        return MCPToolResult(content: blocks, structuredContent: nil, isError: false)
    }

    /// Wire representation for a `tools/call` response.
    public var jsonValue: JSONValue {
        var fields: OrderedDictionary<String, JSONValue> = [
            "content": .array(content.map(\.jsonValue)),
            "isError": .bool(isError)
        ]
        if let structuredContent, let parsed = try? AemiJSON.parse(structuredContent) {
            fields["structuredContent"] = JSONValue(parsed.root)
        }
        return .object(fields)
    }
}
