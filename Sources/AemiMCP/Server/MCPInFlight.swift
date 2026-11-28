internal import AemiJSONCore
internal import AemiJSONRPC

/// The requests an ``MCPServer`` is running and the ones a client cancelled, kept by an actor: each step is atomic, and
/// ThreadSanitizer models an actor's ordering, which it does not for `Synchronization.Mutex` on Linux.
actor MCPInFlight {
    typealias Running = Task<Result<JSONValue, JSONRPCError>, Never>

    private var cancelled: Set<JSONRPCID> = []
    private var tasks: [JSONRPCID: Running] = [:]

    /// Marks `id` cancelled and returns its task when it is running, for the caller to cancel.
    func cancel(_ id: JSONRPCID) -> Running? {
        cancelled.insert(id)
        return tasks[id]
    }

    /// Whether `id` was cancelled before it arrived; the mark is used up.
    func takeEarlyCancel(_ id: JSONRPCID) -> Bool {
        cancelled.remove(id) != nil
    }

    /// Keeps `task` as `id`'s, unless `id` was cancelled meanwhile: then false, and the caller cancels it.
    func register(_ id: JSONRPCID, _ task: Running) -> Bool {
        guard !cancelled.contains(id) else { return false }
        tasks[id] = task
        return true
    }

    /// Forgets `id`'s task, and says whether its answer is to be dropped because it was cancelled.
    func finish(_ id: JSONRPCID) -> Bool {
        tasks[id] = nil
        return cancelled.remove(id) != nil
    }
}
