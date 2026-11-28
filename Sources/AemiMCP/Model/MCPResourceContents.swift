public import AemiJSONCore
internal import OrderedCollections

/// One part returned by `resources/read`: UTF-8 text or base64-encoded binary data.
public struct MCPResourceContents: Sendable, Equatable {
    public enum Body: Sendable, Equatable {
        case text(String)
        case blob(base64: String)
    }

    public let uri: String
    public let mimeType: String?
    public let body: Body

    public init(uri: String, mimeType: String? = nil, body: Body) {
        self.uri = uri
        self.mimeType = mimeType
        self.body = body
    }

    /// Convenience constructor for UTF-8 text resource contents.
    public static func text(uri: String, mimeType: String? = nil, _ text: String) -> MCPResourceContents {
        MCPResourceContents(uri: uri, mimeType: mimeType, body: .text(text))
    }

    /// Convenience constructor for base64 binary resource contents.
    public static func blob(uri: String, mimeType: String? = nil, base64: String) -> MCPResourceContents {
        MCPResourceContents(uri: uri, mimeType: mimeType, body: .blob(base64: base64))
    }

    /// Wire representation inside `contents`.
    public var jsonValue: JSONValue {
        var fields: OrderedDictionary<String, JSONValue> = ["uri": .string(uri)]
        fields["mimeType"] = mimeType.map(JSONValue.string)
        switch body {
            case .text(let text): fields["text"] = .string(text)
            case .blob(let base64): fields["blob"] = .string(base64)
        }
        return .object(fields)
    }
}
