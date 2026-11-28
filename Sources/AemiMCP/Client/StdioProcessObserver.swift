/// Observer notified when a child stdio MCP server starts and reaps its session/process group.
public protocol StdioProcessObserver: Sendable {
    /// Called once the child process starts as leader of process group `group`.
    func started(group: Int32)

    /// Called once the child process terminates and has been reaped.
    func ended(group: Int32)
}
