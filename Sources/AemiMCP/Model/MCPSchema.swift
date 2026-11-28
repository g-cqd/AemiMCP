public import AemiJSONCore
internal import OrderedCollections

/// Helpers for building JSON Schema values for `MCPTool` definitions without `[String: Any]` or `JSONSerialization`.
public enum MCPSchema {
    /// Builds an `{"type": "object", ...}` JSON Schema, its properties in the order given.
    public static func object(
        properties: KeyValuePairs<String, JSONValue> = [:],
        required: [String] = [],
        additionalProperties: Bool? = nil,
        description: String? = nil
    ) -> JSONValue {
        var members: OrderedDictionary<String, JSONValue> = [:]
        for (name, schema) in properties { members[name] = schema }
        var fields: OrderedDictionary<String, JSONValue?> = ["properties": .object(members)]
        if !required.isEmpty { fields["required"] = .array(required.map(JSONValue.string)) }
        fields["additionalProperties"] = additionalProperties.map(JSONValue.bool)
        return typed("object", description, fields)
    }

    /// A `string` property schema, optionally constrained to an `enum` list.
    public static func string(_ description: String? = nil, enum values: [String]? = nil) -> JSONValue {
        typed("string", description, ["enum": values.map { .array($0.map(JSONValue.string)) }])
    }

    /// An `integer` property schema with optional inclusive bounds.
    public static func integer(_ description: String? = nil, minimum: Int64? = nil, maximum: Int64? = nil) -> JSONValue
    {
        typed("integer", description, ["minimum": minimum.map(JSONValue.int), "maximum": maximum.map(JSONValue.int)])
    }

    /// A `number` property schema.
    public static func number(_ description: String? = nil) -> JSONValue { typed("number", description) }

    /// A `boolean` property schema.
    public static func boolean(_ description: String? = nil) -> JSONValue { typed("boolean", description) }

    /// An `array` property schema with element `items`.
    public static func array(items: JSONValue, _ description: String? = nil) -> JSONValue {
        typed("array", description, ["items": items])
    }

    /// `{"type": type, ...extra, "description": description}`, leaving out what is nil.
    private static func typed(
        _ type: String,
        _ description: String?,
        _ extra: OrderedDictionary<String, JSONValue?> = [:]
    ) -> JSONValue {
        var fields: OrderedDictionary<String, JSONValue> = ["type": .string(type)]
        for (key, value) in extra { fields[key] = value }
        fields["description"] = description.map(JSONValue.string)
        return .object(fields)
    }
}
