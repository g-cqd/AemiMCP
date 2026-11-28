internal import AemiJSONCore
internal import Synchronization

/// Client state machine for one conversation with one MCP server.
///
/// Matches requests to responses in any arrival order, enforces per-request deadlines using a single connection
/// watchdog task, emits `notifications/cancelled` on timeout or task cancellation, and exposes unsolicited server
/// notifications on ``events``.
public final class MCPConnection: Sendable {
    struct Slot {
        var continuation: CheckedContinuation<Result<JSON, MCPError>, Never>?
        var result: Result<JSON, MCPError>?
        var deadline: Duration?
        var method = ""
    }

    struct State {
        var nextID = 0
        var slots: [Int: Slot] = [:]
        var progress: [String: @Sendable (MCPProgress) -> Void] = [:]
        var begun = false
        var started = false
        var closed = false
        var watchdog: Task<Void, Never>?
        var reader: Task<Void, Never>?
        var watchdogTarget: Duration?
        var outbox: [[UInt8]] = []
        var sending = false
    }

    static let maximumListPages = 50

    let transport: any MCPTransport
    let clientName: String
    let clientVersion: String
    let clock: any Clock<Duration>
    let requestTimeout: Duration
    let startTimeout: Duration
    let state = Mutex(State())
    let elapsed: @Sendable () -> Duration
    let eventSink: AsyncStream<MCPEvent>.Continuation

    /// Unsolicited server events and notifications; terminates with ``MCPEvent/closed``.
    public let events: AsyncStream<MCPEvent>

    public init(
        transport: any MCPTransport,
        clientName: String,
        clientVersion: String,
        clock: any Clock<Duration> = ContinuousClock(),
        requestTimeout: Duration = .seconds(120),
        startTimeout: Duration = .seconds(60)
    ) {
        self.transport = transport
        self.clientName = clientName
        self.clientVersion = clientVersion
        self.clock = clock
        self.requestTimeout = requestTimeout
        self.startTimeout = startTimeout
        elapsed = Self.stopwatch(clock)
        (events, eventSink) = AsyncStream.makeStream(of: MCPEvent.self, bufferingPolicy: .bufferingNewest(256))
    }

    private static func stopwatch(_ clock: some Clock<Duration>) -> @Sendable () -> Duration {
        let start = clock.now
        return { start.duration(to: clock.now) }
    }

    /// A connection dropped without ``close()`` stops its reading and its watchdog, which hold it only weakly.
    deinit {
        let (reader, watchdog) = state.withLock { ($0.reader, $0.watchdog) }
        reader?.cancel()
        watchdog?.cancel()
        eventSink.finish()
    }

    /// Closes the connection idempotently, failing pending requests with ``MCPError/disconnected``.
    public func close() async {
        shutdown()
        await transport.close()
    }

    @discardableResult
    func shutdown() -> Bool {
        let waiting: [Int]? = state.withLock { state in
            guard !state.closed else { return nil }
            state.closed = true
            state.watchdog?.cancel()
            state.watchdog = nil
            state.outbox.removeAll()
            return Array(state.slots.keys)
        }
        guard let waiting else { return false }
        for id in waiting { resolve(id, .failure(.disconnected)) }
        eventSink.yield(.closed)
        eventSink.finish()
        return true
    }

    @discardableResult
    func resolve(_ id: Int, _ result: Result<JSON, MCPError>) -> Bool {
        let delivery = state.withLock { state -> (Bool, CheckedContinuation<Result<JSON, MCPError>, Never>?) in
            guard var slot = state.slots[id], slot.result == nil else { return (false, nil) }
            slot.deadline = nil
            guard let continuation = slot.continuation else {
                slot.result = result
                state.slots[id] = slot
                return (true, nil)
            }
            state.slots[id] = nil
            return (true, continuation)
        }
        delivery.1?.resume(returning: result)
        return delivery.0
    }

    func abandon(_ id: Int, _ result: Result<JSON, MCPError>, because reason: String) {
        guard resolve(id, result) else { return }
        enqueue(
            MCPWire.notification(
                method: "notifications/cancelled",
                params: MCPWire.cancelledParams(id: id, reason: reason)
            )
        )
    }

    func enqueue(_ message: [UInt8]) {
        guard claimSending(message) else { return }
        Task { [self] in await drain(message) }
    }
}
