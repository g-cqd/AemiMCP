public import AemiJSONCore
internal import OrderedCollections

/// One content block inside an `MCPToolResult`.
public enum MCPContent: Sendable, Equatable {
    case text(String)
    case image(mimeType: String, base64: String)
    case audio(mimeType: String, base64: String)
    /// A link to a server resource the client can read separately.
    case resourceLink(uri: String, name: String?, mimeType: String?)
    /// An embedded resource inside the tool result (`text` for UTF-8 text, `blob` for base64 binary).
    case resource(uri: String, mimeType: String?, text: String?, blob: String? = nil)
    /// A block with an unrecognized `type`.
    case unknown(type: String)

    /// Wire representation of this content block.
    public var jsonValue: JSONValue {
        switch self {
            case .text(let text):
                return .object(["type": .string("text"), "text": .string(text)])
            case .image(let mimeType, let base64):
                return .object([
                    "type": .string("image"),
                    "data": .string(base64),
                    "mimeType": .string(mimeType)
                ])
            case .audio(let mimeType, let base64):
                return .object([
                    "type": .string("audio"),
                    "data": .string(base64),
                    "mimeType": .string(mimeType)
                ])
            case .resourceLink(let uri, let name, let mimeType):
                return MCPJSONFields.object(
                    ["type": .string("resource_link"), "uri": .string(uri)],
                    strings: ["name": name, "mimeType": mimeType]
                )
            case .resource(let uri, let mimeType, let text, let blob):
                let inner = MCPJSONFields.object(
                    ["uri": .string(uri)],
                    strings: ["mimeType": mimeType, "text": text, "blob": blob]
                )
                return .object(["type": .string("resource"), "resource": inner])
            case .unknown(let type):
                return .object(["type": .string(type)])
        }
    }
}
