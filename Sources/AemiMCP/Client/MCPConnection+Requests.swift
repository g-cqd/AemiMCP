internal import AemiJSONCore
internal import Synchronization

extension MCPConnection {
    func request(
        _ method: String,
        params: [UInt8]?,
        timeout: Duration,
        beforeStart: Bool = false
    ) async throws(MCPError) -> JSON {
        guard !Task.isCancelled else { throw .cancelled }
        let id = try register(method, beforeStart: beforeStart, timeout: timeout)
        await send(MCPWire.request(id: id, method: method, params: params))
        let outcome: Result<JSON, MCPError> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let ready = state.withLock { state -> Result<JSON, MCPError>? in
                    guard var slot = state.slots[id] else { return .failure(.disconnected) }
                    if let result = slot.result {
                        state.slots[id] = nil
                        return result
                    }
                    slot.continuation = continuation
                    state.slots[id] = slot
                    return nil
                }
                if let ready { continuation.resume(returning: ready) }
            }
        } onCancel: {
            abandon(id, .failure(.cancelled), because: "the caller no longer needs the answer")
        }
        return try outcome.get()
    }

    private func register(_ method: String, beforeStart: Bool, timeout: Duration) throws(MCPError) -> Int {
        let deadline = elapsed() + timeout
        let (id, rearm) = try state.withLock { state throws(MCPError) -> (Int, Bool) in
            guard !state.closed else { throw .disconnected }
            guard state.started || beforeStart else { throw .notStarted }
            state.nextID += 1
            state.slots[state.nextID] = Slot(deadline: deadline, method: method)
            guard state.watchdogTarget.map({ deadline < $0 }) ?? true else { return (state.nextID, false) }
            state.watchdog?.cancel()
            state.watchdog = nil
            state.watchdogTarget = deadline
            return (state.nextID, true)
        }
        if rearm { startWatchdog(until: deadline) }
        return id
    }
}
