public import AemiJSONCore

/// A server's hints about what a tool does.
///
/// Hints are advisory when received from an untrusted server: by the MCP 2025-06-18 specification, `readOnlyHint`
/// defaults to `false` and `destructiveHint` defaults to `true`.
public struct MCPToolAnnotations: Sendable, Equatable {
    /// The tool does not modify its environment.
    public var readOnly: Bool?
    /// The tool may perform destructive updates.
    public var destructive: Bool?
    /// Calling the tool repeatedly with the same arguments has no additional effect.
    public var idempotent: Bool?
    /// The tool may interact with an open world of external entities.
    public var openWorld: Bool?

    /// Creates tool annotations; omitted hints remain unspecified.
    public init(
        readOnly: Bool? = nil,
        destructive: Bool? = nil,
        idempotent: Bool? = nil,
        openWorld: Bool? = nil
    ) {
        self.readOnly = readOnly
        self.destructive = destructive
        self.idempotent = idempotent
        self.openWorld = openWorld
    }

    /// Read-only, closed-world tool preset common to local inspection servers.
    public static let readOnlyLocal = MCPToolAnnotations(
        readOnly: true,
        destructive: false,
        idempotent: true,
        openWorld: false
    )

    /// Whether a call needs explicit human approval unless trusted: `true` unless `readOnly == true` or `destructive == false`.
    public var needsApproval: Bool {
        readOnly != true && destructive != false
    }

    /// Whether every hint is nil.
    public var isEmpty: Bool {
        readOnly == nil && destructive == nil && idempotent == nil && openWorld == nil
    }

    /// Wire representation under `annotations`.
    public var jsonValue: JSONValue {
        MCPJSONFields.object(
            [:],
            bools: [
                "readOnlyHint": readOnly, "destructiveHint": destructive, "idempotentHint": idempotent,
                "openWorldHint": openWorld
            ]
        )
    }
}
