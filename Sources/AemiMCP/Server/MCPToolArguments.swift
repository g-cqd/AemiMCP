public import AemiJSONCore

/// Validated view over the `arguments` JSON object of a `tools/call` invocation.
public struct MCPToolArguments: Sendable {
    /// Error thrown when a caller supplies invalid or out-of-bounds tool arguments.
    public struct ValidationError: Error, Sendable, Equatable, CustomStringConvertible {
        public let message: String

        public init(_ message: String) {
            self.message = message
        }

        public var description: String { message }
    }

    /// Underlying zero-copy `JSON` object (`{}` when `arguments` was omitted).
    public let json: JSON

    /// `{}`, parsed once.
    private static let emptyObject: JSON? = try? AemiJSON.parse(Array("{}".utf8)).root

    /// Wraps a `JSON` value, requiring an object when present.
    public init(_ raw: JSON?) throws(ValidationError) {
        guard let raw, raw.exists else {
            guard let empty = Self.emptyObject else { throw ValidationError("arguments could not be read") }
            self.json = empty
            return
        }
        guard raw.isObject else {
            throw ValidationError("arguments must be an object")
        }
        self.json = raw
    }

    /// The value under `key` read by `read`, nil when absent or null; throws when present with another type.
    private func value<T>(_ key: String, _ kind: String, _ read: (JSON) -> T?) throws(ValidationError) -> T? {
        let member = json[key]
        guard member.exists, !member.isNull else { return nil }
        guard let found = read(member) else { throw ValidationError("'\(key)' must be \(kind)") }
        return found
    }

    /// Optional string parameter.
    public func string(_ key: String) throws(ValidationError) -> String? {
        try value(key, "a string") { $0.string }
    }

    /// Required string parameter, non-empty unless `allowEmpty`.
    public func requiredString(_ key: String, allowEmpty: Bool = false) throws(ValidationError) -> String {
        guard let text = try string(key), allowEmpty || !text.isEmpty else {
            throw ValidationError("'\(key)' is required and must be a non-empty string")
        }
        return text
    }

    /// Optional boolean parameter.
    public func bool(_ key: String) throws(ValidationError) -> Bool? {
        try value(key, "a boolean") { $0.bool }
    }

    /// Optional integer parameter within `range`.
    public func integer(_ key: String, in range: ClosedRange<Int> = Int.min ... Int.max) throws(ValidationError) -> Int?
    {
        try value(key, "an integer in \(range.lowerBound)...\(range.upperBound)") { member in
            member.int.flatMap { range.contains($0) ? $0 : nil }
        }
    }

    /// Optional number parameter.
    public func double(_ key: String) throws(ValidationError) -> Double? {
        try value(key, "a number") { $0.double }
    }

    /// Optional string or array-of-strings parameter normalized to `[String]`, capped at `limit` items.
    public func strings(_ key: String, limit: Int = 256) throws(ValidationError) -> [String] {
        let value = json[key]
        guard value.exists, !value.isNull else { return [] }
        if let single = value.string { return [single] }
        guard value.isArray, value.count <= limit else {
            throw ValidationError("'\(key)' must be a string or an array of at most \(limit) strings")
        }
        var items: [String] = []
        items.reserveCapacity(value.count)
        for element in value.arrayValue {
            guard let text = element.string else {
                throw ValidationError("'\(key)' must contain strings only")
            }
            items.append(text)
        }
        return items
    }

    /// Optional raw-representable enum set parsed from a string or array of strings.
    public func values<Value: RawRepresentable & CaseIterable & Hashable>(
        _ key: String,
        of type: Value.Type
    ) throws(ValidationError) -> Set<Value> where Value.RawValue == String {
        var result: Set<Value> = []
        for raw in try strings(key) {
            guard let parsed = Value(rawValue: raw) else {
                let allowed = Value.allCases.map(\.rawValue).joined(separator: ", ")
                throw ValidationError("'\(key)': '\(raw)' is not one of \(allowed)")
            }
            result.insert(parsed)
        }
        return result
    }
}
