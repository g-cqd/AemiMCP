public import AemiJSONEngine
internal import OrderedCollections

/// A tool offered by an MCP server.
public struct MCPTool: Sendable, Equatable {
    /// Programmatic identifier of the tool.
    public let name: String
    /// Optional human-readable display title.
    public let title: String?
    /// Description read by language models and users.
    public let description: String
    /// JSON Schema object describing the tool's `arguments`.
    public let inputSchema: MCPJSONObject
    /// Optional JSON Schema object describing the tool's `structuredContent`.
    public let outputSchema: MCPJSONObject?
    /// Behavioral hints.
    public let annotations: MCPToolAnnotations
    /// Whether the server advertised an `outputSchema` for this tool.
    public let hasOutputSchema: Bool

    /// Creates a tool with raw validated JSON schema objects.
    public init(
        name: String,
        title: String? = nil,
        description: String,
        inputSchema: MCPJSONObject = .empty,
        outputSchema: MCPJSONObject? = nil,
        annotations: MCPToolAnnotations = .init(),
        hasOutputSchema: Bool? = nil
    ) {
        self.name = name
        self.title = title
        self.description = description
        self.inputSchema = inputSchema
        self.outputSchema = outputSchema
        self.annotations = annotations
        self.hasOutputSchema = hasOutputSchema ?? (outputSchema != nil)
    }

    /// Creates a tool from a `JSONValue` object schema (such as `MCPSchema.object(...)`).
    public init(
        name: String,
        title: String? = nil,
        description: String,
        schema: JSONValue,
        outputSchema: JSONValue? = nil,
        annotations: MCPToolAnnotations = .init()
    ) {
        let encodedInput = (try? MCPJSONObject(encoding: schema)) ?? .empty
        let encodedOutput = outputSchema.flatMap { try? MCPJSONObject(encoding: $0) }
        self.init(
            name: name,
            title: title,
            description: description,
            inputSchema: encodedInput,
            outputSchema: encodedOutput,
            annotations: annotations,
            hasOutputSchema: encodedOutput != nil
        )
    }

    /// Encodes the tool for a `tools/list` response.
    public var jsonValue: JSONValue {
        var fields: OrderedDictionary<String, JSONValue> = [
            "name": .string(name)
        ]
        fields["title"] = title.map(JSONValue.string)
        fields["description"] = .string(description)
        fields["inputSchema"] = inputSchema.jsonValue
        if let outputSchema { fields["outputSchema"] = outputSchema.jsonValue }
        if !annotations.isEmpty { fields["annotations"] = annotations.jsonValue }
        return .object(fields)
    }
}
