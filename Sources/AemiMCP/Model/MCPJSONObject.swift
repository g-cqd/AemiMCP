public import AemiJSONCore
public import OrderedCollections

/// The UTF-8 bytes of one JSON object, validated once so schemas and tool arguments can be spliced into
/// outbound JSON-RPC messages without re-parsing or re-allocating trees.
public struct MCPJSONObject: Sendable, Equatable {
    /// The bytes were not one JSON object.
    public struct Invalid: Error, Sendable, Equatable {
        public init() {}
    }

    /// The object's UTF-8 bytes, exactly as validated or encoded.
    public let bytes: [UInt8]

    /// `{}`.
    public static let empty = MCPJSONObject(unchecked: Array("{}".utf8))

    /// Wraps `bytes` known to form one JSON object by construction.
    init(unchecked bytes: [UInt8]) {
        self.bytes = bytes
    }

    /// Validates `bytes` as one JSON object.
    /// - Throws: ``Invalid`` when `bytes` do not parse as a JSON object.
    public init(validating bytes: [UInt8]) throws(Invalid) {
        guard (try? AemiJSON.parse(bytes))?.root.isObject == true else { throw Invalid() }
        self.bytes = bytes
    }

    /// Encodes an ordered JSON object map into validated UTF-8 bytes.
    public init(_ members: OrderedDictionary<String, JSONValue>) throws(Invalid) {
        guard let bytes = try? JSONValue.object(members).encodedBytes() else { throw Invalid() }
        self.bytes = bytes
    }

    /// Encodes a `JSONValue` that is an `.object` into validated UTF-8 bytes.
    public init(encoding value: JSONValue) throws(Invalid) {
        guard case .object = value, let bytes = try? value.encodedBytes() else { throw Invalid() }
        self.bytes = bytes
    }

    /// Parses this object's bytes as a `JSONValue`.
    public var jsonValue: JSONValue {
        guard let document = try? AemiJSON.parse(bytes) else { return .object([:]) }
        return JSONValue(document.root)
    }
}
