/// Unsolicited notifications and lifecycle events emitted by an ``MCPConnection``.
public enum MCPEvent: Sendable, Equatable {
    /// `notifications/tools/list_changed`.
    case toolsChanged
    /// `notifications/resources/list_changed`.
    case resourcesChanged
    /// `notifications/resources/updated`.
    case resourceUpdated(uri: String)
    /// `notifications/message` log event.
    case log(level: String?, text: String)
    /// A line or payload that was not valid JSON-RPC; the connection remains open.
    case malformed(String)
    /// Terminal event emitted once when the connection closes.
    case closed
}
