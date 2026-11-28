public import AemiJSONCore

/// One concrete resource listed by an MCP server.
public struct MCPResource: Sendable, Equatable {
    public let uri: String
    public let name: String
    public let title: String?
    public let description: String?
    public let mimeType: String?

    public init(
        uri: String,
        name: String,
        title: String? = nil,
        description: String? = nil,
        mimeType: String? = nil
    ) {
        self.uri = uri
        self.name = name
        self.title = title
        self.description = description
        self.mimeType = mimeType
    }

    /// Wire representation for `resources/list`.
    public var jsonValue: JSONValue {
        MCPJSONFields.object(
            ["uri": .string(uri), "name": .string(name)],
            strings: ["title": title, "description": description, "mimeType": mimeType]
        )
    }
}
