internal import Synchronization

#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

/// Client Streamable HTTP MCP transport (POST JSON/SSE + unsolicited GET SSE + `Last-Event-ID` resumption + `DELETE`).
public final class HTTPMCPTransport: MCPTransport {
    struct State {
        var sessionID: String?
        var protocolVersion: String?
        var closed = false
        var tasks: [Int: Task<Void, Never>] = [:]
        var listener: Task<Void, Never>?
        var finishedEarly: Set<Int> = []
        var nextTask = 0
        var challenge: MCPAuthChallenge?
    }

    static let failureCode = -32000
    static let maximumMessageBytes = 64 << 20

    public let incoming: AsyncStream<[UInt8]>
    let sink: AsyncStream<[UInt8]>.Continuation
    let url: URL
    let headers: [(name: String, value: String)]
    let authorization: (any MCPAuthorization)?
    let userAgent: String
    let http: any MCPHTTPClient
    let clock: any Clock<Duration>
    let grace: Duration
    let state = Mutex(State())

    public init(
        url: URL,
        headers: [(name: String, value: String)] = [],
        userAgent: String,
        http: any MCPHTTPClient,
        clock: any Clock<Duration> = ContinuousClock(),
        grace: Duration = .seconds(2),
        authorization: (any MCPAuthorization)? = nil
    ) throws(MCPError) {
        if let refusal = MCPEndpointPolicy.refusal(
            for: url,
            carriesCredential: !headers.isEmpty || authorization != nil
        ) {
            throw .refusedEndpoint(refusal)
        }
        (incoming, sink) = AsyncStream.makeStream(of: [UInt8].self)
        self.url = url
        self.headers = headers
        self.userAgent = userAgent
        self.http = http
        self.clock = clock
        self.grace = grace
        self.authorization = authorization
    }

    public var authorizationChallenge: MCPAuthChallenge? { state.withLock { $0.challenge } }

    public func negotiated(protocolVersion: String) {
        state.withLock { state in
            state.protocolVersion = protocolVersion
            guard state.listener == nil, !state.closed else { return }
            state.listener = Task { [self] in await listen() }
        }
    }

    private func listen() async {
        guard !state.withLock({ $0.closed }) else { return }
        do {
            guard let reply = try await eventStream() else { return }
            try await deliverEvents(reply, requestID: nil)
        } catch {
            return
        }
    }

    public func send(_ message: [UInt8]) async throws {
        let request = Self.requestID(of: message)
        let key: Int? = state.withLock { state in
            guard !state.closed else { return nil }
            state.nextTask += 1
            return state.nextTask
        }
        guard let key else { throw CancellationError() }
        let task = Task { [self] in
            await exchange(message, requestID: request)
            state.withLock { state in
                if state.tasks.removeValue(forKey: key) == nil { state.finishedEarly.insert(key) }
            }
        }
        state.withLock { state in
            if state.finishedEarly.remove(key) == nil { state.tasks[key] = task }
        }
    }

    public func close() async {
        let (tasks, listener, session) = state.withLock { state -> ([Task<Void, Never>], Task<Void, Never>?, String?) in
            guard !state.closed else { return ([], nil, nil) }
            state.closed = true
            defer { state.tasks = [:] }
            return (Array(state.tasks.values), state.listener, state.sessionID)
        }
        for task in tasks { task.cancel() }
        listener?.cancel()
        if let session { await endSession(session) }
        sink.finish()
    }

    static func requestID(of message: [UInt8]) -> Int? {
        guard case .request(let id, _, _) = MCPEnvelope.parse(message) else { return nil }
        return Int(String(decoding: id, as: UTF8.self))
    }
}
