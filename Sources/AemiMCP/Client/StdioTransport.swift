#if os(macOS) || os(Linux)
    internal import Subprocess
    internal import Synchronization

    #if canImport(System)
        internal import System
    #else
        internal import SystemPackage
    #endif

    /// Client MCP transport speaking newline-delimited JSON-RPC 2.0 to a child process over stdin/stdout.
    ///
    /// Places the child in its own session/process group so closing tears down the entire descendant tree
    /// (EOF first, then graceful group signal after `grace`, then `SIGKILL`).
    public final class StdioTransport: MCPTransport {
        public enum Exit: Sendable, Equatable {
            case exited(Int)
            case signalled(Int)
        }

        static let standardErrorBytes = 4096

        struct Outcome {
            var pid: Int32?
            var launched: Bool?
            var exit: Exit?
            var failure: String?
            var standardError: [UInt8] = []
        }

        public let incoming: AsyncStream<[UInt8]>
        private let outboundSink: AsyncStream<[UInt8]>.Continuation
        private let shared: Shared
        private let run: Task<Void, Never>
        private let clock: any Clock<Duration>
        private let grace: Duration
        private let maximumMessageBytes: Int

        public init(
            _ launch: StdioLaunch,
            clock: any Clock<Duration> = ContinuousClock(),
            grace: Duration = .seconds(2),
            maximumMessageBytes: Int = 64 << 20,
            observer: (any StdioProcessObserver)? = nil
        ) {
            self.maximumMessageBytes = maximumMessageBytes
            self.clock = clock
            self.grace = grace
            let (incoming, incomingSink) = AsyncStream.makeStream(of: [UInt8].self)
            let (outbound, outboundSink) = AsyncStream.makeStream(of: [UInt8].self)
            self.incoming = incoming
            self.outboundSink = outboundSink
            let shared = Shared(incoming: incomingSink, observer: observer)
            self.shared = shared
            run = Task {
                await Self.drive(launch, outbound: outbound, shared: shared, maximumMessageBytes: maximumMessageBytes)
            }
        }

        /// Suspends until the child process has either started (returning its PID) or failed to launch (`nil`).
        public func waitUntilRunning() async -> Int32? {
            await withCheckedContinuation { continuation in
                let known = shared.waiting.withLock { waiters -> Bool in
                    if shared.outcome.withLock({ $0.launched != nil }) { return true }
                    waiters.append(continuation)
                    return false
                }
                if known { continuation.resume() }
            }
            return shared.outcome.withLock { $0.pid }
        }

        /// Exit status once the child process terminates.
        public var exit: Exit? { shared.outcome.withLock { $0.exit } }

        /// Launch or framing error message, when the transport failed.
        public var failure: String? { shared.outcome.withLock { $0.failure } }

        public var diagnostic: String? {
            if let failure { return failure }
            let lastLine = standardErrorTail.split(whereSeparator: \.isNewline).last.map(String.init)
            return lastLine.flatMap { $0.isEmpty ? nil : $0 }
        }

        /// Trailing 4 KiB captured from the child's standard error.
        public var standardErrorTail: String {
            shared.outcome.withLock { String(decoding: $0.standardError, as: UTF8.self) }
        }

        public func send(_ message: [UInt8]) async throws {
            if case .terminated = outboundSink.yield(message + [0x0A]) { throw CancellationError() }
        }

        public func close() async {
            outboundSink.finish()
            let stopper = Task { [run, clock, grace] in
                guard (try? await clock.sleep(for: grace)) != nil else { return }
                run.cancel()
            }
            await run.value
            stopper.cancel()
        }
    }

#endif
