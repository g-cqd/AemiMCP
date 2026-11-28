internal import AemiJSONCore

/// Lenient parsers for resources, URI templates, and resource contents received from an MCP server.
enum MCPResourceParsing {
    /// What a resource and a template both carry.
    private struct Described {
        /// The identifier: the URI or the URI template.
        let id: String
        /// The name, the identifier when there is none.
        let name: String
        let about: String?
        let type: String?
    }

    /// The identifier under `key` (nil when missing or empty), the name, the description and the MIME type.
    private static func described(_ element: JSON, key: String) -> Described? {
        guard element.isObject, let id = element[key].string, !id.isEmpty else { return nil }
        return Described(
            id: id,
            name: element["name"].string ?? id,
            about: element["description"].string,
            type: element["mimeType"].string
        )
    }

    static func resource(_ element: JSON) -> MCPResource? {
        described(element, key: "uri")
            .map { info in
                MCPResource(
                    uri: info.id,
                    name: info.name,
                    title: element["title"].string,
                    description: info.about,
                    mimeType: info.type
                )
            }
    }

    static func template(_ element: JSON) -> MCPResourceTemplate? {
        described(element, key: "uriTemplate")
            .map {
                MCPResourceTemplate(uriTemplate: $0.id, name: $0.name, description: $0.about, mimeType: $0.type)
            }
    }

    static func contents(_ element: JSON) -> MCPResourceContents? {
        guard element.isObject, let uri = element["uri"].string else { return nil }
        let body: MCPResourceContents.Body
        if let text = element["text"].string {
            body = .text(text)
        } else if let blob = element["blob"].string {
            body = .blob(base64: blob)
        } else {
            return nil
        }
        return MCPResourceContents(uri: uri, mimeType: element["mimeType"].string, body: body)
    }
}
