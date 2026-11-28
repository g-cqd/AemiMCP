/// What a server reported about itself during the `initialize` handshake.
public struct MCPServerInfo: Sendable, Equatable {
    /// Negotiated protocol version spoken by both peers.
    public let protocolVersion: String
    /// Server programmatic name.
    public let name: String
    /// Optional human-readable title.
    public let title: String?
    /// Server version string.
    public let version: String
    /// Optional model instructions supplied by the server (untrusted text).
    public let instructions: String?
    /// Whether the server advertises the `tools` capability.
    public let supportsTools: Bool
    /// Whether the server emits `notifications/tools/list_changed`.
    public let toolsMayChange: Bool
    /// Whether the server advertises the `resources` capability.
    public let supportsResources: Bool
    /// Whether the server supports `resources/subscribe`.
    public let resourcesSubscribable: Bool

    public init(
        protocolVersion: String,
        name: String,
        title: String? = nil,
        version: String,
        instructions: String? = nil,
        supportsTools: Bool,
        toolsMayChange: Bool,
        supportsResources: Bool = false,
        resourcesSubscribable: Bool = false
    ) {
        self.protocolVersion = protocolVersion
        self.name = name
        self.title = title
        self.version = version
        self.instructions = instructions
        self.supportsTools = supportsTools
        self.toolsMayChange = toolsMayChange
        self.supportsResources = supportsResources
        self.resourcesSubscribable = resourcesSubscribable
    }
}
