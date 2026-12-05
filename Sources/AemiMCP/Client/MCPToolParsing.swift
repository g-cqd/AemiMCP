internal import AemiJSONCore
internal import AemiJSONEngine

/// Lenient parsers for tools and tool results received from an MCP server.
enum MCPToolParsing {
    private static let anyObject = MCPJSONObject(uncheckedValidObjectBytes: Array(#"{"type":"object"}"#.utf8))

    static func tool(_ element: JSON) -> MCPTool? {
        guard element.isObject, let name = element["name"].string, !name.isEmpty else { return nil }
        let schema =
            element["inputSchema"].isObject
            ? element["inputSchema"].rawBytes.flatMap { try? MCPJSONObject(validating: $0) }
            : nil
        let outputSchema =
            element["outputSchema"].isObject
            ? element["outputSchema"].rawBytes.flatMap { try? MCPJSONObject(validating: $0) }
            : nil
        let hints = element["annotations"]
        return MCPTool(
            name: name,
            title: element["title"].string,
            description: element["description"].string ?? "",
            inputSchema: schema ?? anyObject,
            outputSchema: outputSchema,
            annotations: MCPToolAnnotations(
                readOnly: hints["readOnlyHint"].bool,
                destructive: hints["destructiveHint"].bool,
                idempotent: hints["idempotentHint"].bool,
                openWorld: hints["openWorldHint"].bool
            ),
            hasOutputSchema: element["outputSchema"].isObject
        )
    }

    static func result(_ root: JSON) -> MCPToolResult {
        var blocks: [MCPContent] = []
        root["content"]
            .forEachElement { element in
                if let block = content(element) { blocks.append(block) }
            }
        let structured =
            root["structuredContent"].exists && !root["structuredContent"].isNull
            ? root["structuredContent"].rawBytes
            : nil
        return MCPToolResult(
            content: blocks,
            structuredContent: structured,
            isError: root["isError"].bool ?? false
        )
    }

    private static func content(_ element: JSON) -> MCPContent? {
        guard element.isObject, let type = element["type"].string else { return nil }
        switch type {
            case "text":
                return .text(element["text"].string ?? "")
            case "image":
                return .image(mimeType: element["mimeType"].string ?? "", base64: element["data"].string ?? "")
            case "audio":
                return .audio(mimeType: element["mimeType"].string ?? "", base64: element["data"].string ?? "")
            case "resource_link":
                return .resourceLink(
                    uri: element["uri"].string ?? "",
                    name: element["name"].string,
                    mimeType: element["mimeType"].string
                )
            case "resource":
                let resource = element["resource"]
                return .resource(
                    uri: resource["uri"].string ?? "",
                    mimeType: resource["mimeType"].string,
                    text: resource["text"].string,
                    blob: resource["blob"].string
                )
            default:
                return .unknown(type: type)
        }
    }
}
