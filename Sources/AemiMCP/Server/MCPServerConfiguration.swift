/// Static identity, capabilities, and protocol versions advertised by an ``MCPServer``.
public struct MCPServerConfiguration: Sendable, Equatable {
    /// Programmatic server name reported in `serverInfo.name`.
    public var name: String
    /// Optional human-readable display title reported in `serverInfo.title`.
    public var title: String?
    /// Server version reported in `serverInfo.version`.
    public var version: String
    /// Optional model instructions returned during `initialize`.
    public var instructions: String?
    /// Supported protocol versions in preference order (newest first).
    public var protocolVersions: [String]
    /// Whether `initialize` requires the client to pass a `protocolVersion` string (`false` negotiates default when omitted).
    public var requireProtocolVersion: Bool
    /// Whether the server advertises the `tools` capability.
    public var supportsTools: Bool
    /// Whether the server advertises `tools.listChanged`.
    public var toolsListChanged: Bool
    /// Whether the server advertises the `resources` capability.
    public var supportsResources: Bool
    /// Whether the server advertises `resources.subscribe`.
    public var resourcesSubscribe: Bool
    /// Whether the server advertises `resources.listChanged`.
    public var resourcesListChanged: Bool
    /// The deepest nesting of objects and arrays a message may have; a deeper one is refused (`-32600`) before it is parsed.
    public var maximumNesting: Int
    /// Whether a request with members besides `jsonrpc`, `id`, `method` and `params` is refused (`-32600`).
    public var rejectsUnknownMembers: Bool

    public init(
        name: String,
        title: String? = nil,
        version: String,
        instructions: String? = nil,
        protocolVersions: [String] = MCPProtocolVersion.supported,
        requireProtocolVersion: Bool = false,
        supportsTools: Bool = true,
        toolsListChanged: Bool = false,
        supportsResources: Bool = false,
        resourcesSubscribe: Bool = false,
        resourcesListChanged: Bool = false,
        maximumNesting: Int = 64,
        rejectsUnknownMembers: Bool = false
    ) {
        self.name = name
        self.title = title
        self.version = version
        self.instructions = instructions
        self.protocolVersions = protocolVersions.isEmpty ? MCPProtocolVersion.supported : protocolVersions
        self.requireProtocolVersion = requireProtocolVersion
        self.supportsTools = supportsTools
        self.toolsListChanged = toolsListChanged
        self.supportsResources = supportsResources
        self.resourcesSubscribe = resourcesSubscribe
        self.resourcesListChanged = resourcesListChanged
        self.maximumNesting = maximumNesting
        self.rejectsUnknownMembers = rejectsUnknownMembers
    }
}
