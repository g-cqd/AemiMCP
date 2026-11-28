public import AemiJSONCore

/// An RFC 6570 URI template advertised by `resources/templates/list`.
public struct MCPResourceTemplate: Sendable, Equatable {
    public let uriTemplate: String
    public let name: String
    public let description: String?
    public let mimeType: String?

    /// Wire representation for `resources/templates/list`.
    public var jsonValue: JSONValue {
        MCPJSONFields.object(
            ["uriTemplate": .string(uriTemplate), "name": .string(name)],
            strings: ["description": description, "mimeType": mimeType]
        )
    }

    public init(uriTemplate: String, name: String, description: String? = nil, mimeType: String? = nil) {
        self.uriTemplate = uriTemplate
        self.name = name
        self.description = description
        self.mimeType = mimeType
    }
}
