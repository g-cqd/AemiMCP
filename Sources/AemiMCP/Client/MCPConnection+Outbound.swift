internal import Synchronization

extension MCPConnection {
    func send(_ message: [UInt8]) async {
        guard claimSending(message) else { return }
        await drain(message)
    }

    func claimSending(_ message: [UInt8]) -> Bool {
        state.withLock { state in
            guard !state.closed else { return false }
            guard !state.sending else {
                state.outbox.append(message)
                return false
            }
            state.sending = true
            return true
        }
    }

    func drain(_ first: [UInt8]) async {
        var next: [UInt8]? = first
        while let message = next {
            do {
                try await transport.send(message)
            } catch {
                shutdown()
                await transport.close()
                return
            }
            next = state.withLock { state in
                guard !state.closed, !state.outbox.isEmpty else {
                    state.sending = false
                    return nil
                }
                return state.outbox.removeFirst()
            }
        }
    }
}
