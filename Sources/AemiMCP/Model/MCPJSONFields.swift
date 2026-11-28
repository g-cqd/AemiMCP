internal import AemiJSONCore
internal import OrderedCollections

/// Builds the wire objects of the model types: the members always present, then the optional ones that are.
enum MCPJSONFields {
    static func object(
        _ present: KeyValuePairs<String, JSONValue>,
        strings: KeyValuePairs<String, String?> = [:],
        bools: KeyValuePairs<String, Bool?> = [:]
    ) -> JSONValue {
        var fields: OrderedDictionary<String, JSONValue> = [:]
        for (key, value) in present { fields[key] = value }
        for (key, value) in strings { fields[key] = value.map(JSONValue.string) }
        for (key, value) in bools { fields[key] = value.map(JSONValue.bool) }
        return .object(fields)
    }
}
