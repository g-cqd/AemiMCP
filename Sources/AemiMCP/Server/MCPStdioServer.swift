public import AemiJSONRPC
internal import AemiRuntime
internal import Synchronization

#if canImport(System)
    internal import System
#else
    internal import SystemPackage
#endif

/// Line-delimited JSON-RPC 2.0 server runner over standard input and output.
///
/// Reads standard input in 64 KiB blocks off the cooperative thread pool (`FileDescriptorChunks` + `BlockingOffloadPool`),
/// splits lines in O(*n*) via `LineFraming`, dispatches up to `maxConcurrentRequests` in parallel so `notifications/cancelled`
/// can reach an in-flight call immediately, and serializes framed newline-terminated writes to the sink.
public enum MCPStdioServer {
    /// Default maximum single-line payload size (8 MiB).
    public static let defaultMaximumLineLength = LineFraming.defaultMaximumLineLength
    /// Default maximum requests executed concurrently.
    public static let defaultMaxConcurrentRequests = 8

    /// Thread-safe byte sink writing whole newline-framed messages to a POSIX file descriptor.
    public final class DescriptorSink: JSONRPCSink, Sendable {
        private let lock = Mutex(())
        private let descriptor: FileDescriptor

        public init(descriptor: Int32 = 1) {
            self.descriptor = FileDescriptor(rawValue: descriptor)
        }

        public func write(_ bytes: [UInt8]) throws {
            try lock.withLock { _ in
                _ = try descriptor.writeAll(bytes)
            }
        }
    }

    /// Serves `server` over raw POSIX file descriptors (`0` stdin, `1` stdout by default) until EOF.
    public static func serve(
        _ server: MCPServer,
        inputDescriptor: Int32 = 0,
        outputDescriptor: Int32 = 1,
        maximumLineLength: Int = defaultMaximumLineLength,
        maxConcurrentRequests: Int = defaultMaxConcurrentRequests
    ) async {
        let pool = BlockingOffloadPool(width: 1)
        let chunks = FileDescriptorChunks(descriptor: inputDescriptor, pool: pool)
        let sink = DescriptorSink(descriptor: outputDescriptor)
        await serve(
            server,
            input: chunks,
            output: sink,
            maximumLineLength: maximumLineLength,
            maxConcurrentRequests: maxConcurrentRequests
        )
        pool.shutdown()
    }

    /// Serves `server` over an arbitrary async byte-chunk sequence and serialized `JSONRPCSink`.
    public static func serve<Input: AsyncSequence & Sendable>(
        _ server: MCPServer,
        input: Input,
        output: any JSONRPCSink,
        maximumLineLength: Int = defaultMaximumLineLength,
        maxConcurrentRequests: Int = defaultMaxConcurrentRequests
    ) async where Input.Element == [UInt8] {
        let concurrency = Swift.max(1, maxConcurrentRequests)
        await withTaskGroup(of: Void.self) { group in
            var active = 0
            var framing = LineFraming(maximumLineLength: maximumLineLength)
            do {
                for try await chunk in input {
                    for line in framing.append(chunk) {
                        switch line {
                            case .tooLong:
                                let error = JSONRPCError(
                                    code: JSONRPCError.parseError,
                                    message: "parse error: line exceeds \(maximumLineLength) bytes"
                                )
                                if let reply = try? JSONRPC.response(id: nil, error: error) {
                                    try? await output.write(LineFraming.frame(reply))
                                }
                            case .message(let payload):
                                if active >= concurrency {
                                    _ = await group.next()
                                    active -= 1
                                }
                                active += 1
                                group.addTask {
                                    guard let reply = await server.handle(payload) else { return }
                                    try? await output.write(LineFraming.frame(reply))
                                }
                        }
                    }
                }
            } catch {
                // Input stream closed or failed; drain remaining admitted requests below.
            }
            while await group.next() != nil {}
        }
    }
}
