#if os(macOS) || os(Linux)
    internal import Subprocess
    internal import Synchronization

    #if canImport(System)
        internal import System
    #else
        internal import SystemPackage
    #endif

    extension StdioTransport {
        final class Shared: Sendable {
            let outcome = Mutex(Outcome())
            let incoming: AsyncStream<[UInt8]>.Continuation
            let observer: (any StdioProcessObserver)?
            let waiting = Mutex<[CheckedContinuation<Void, Never>]>([])

            init(incoming: AsyncStream<[UInt8]>.Continuation, observer: (any StdioProcessObserver)?) {
                self.incoming = incoming
                self.observer = observer
            }

            func launched(_ pid: Int32?) {
                if let pid { observer?.started(group: pid) }
                outcome.withLock {
                    $0.pid = pid
                    $0.launched = pid != nil
                }
                let resumed = waiting.withLock { waiters -> [CheckedContinuation<Void, Never>] in
                    defer { waiters = [] }
                    return waiters
                }
                for continuation in resumed { continuation.resume() }
            }
        }

        static func drive(
            _ launch: StdioLaunch,
            outbound: AsyncStream<[UInt8]>,
            shared: Shared,
            maximumMessageBytes: Int
        ) async {
            defer { shared.incoming.finish() }
            do {
                let result = try await Subprocess.run(
                    configuration(launch),
                    input: .inputWriter,
                    output: .sequence,
                    error: .sequence
                ) { execution in
                    shared.launched(execution.processIdentifier.value)
                    let writer = execution.standardInputWriter
                    let writing = Task {
                        for await message in outbound { _ = try? await writer.write(message) }
                        try? await writer.finish()
                    }
                    let complaints = Task {
                        do {
                            for try await buffer in execution.standardError {
                                let bytes = unsafe buffer.withUnsafeBytes { unsafe Array($0) }
                                shared.outcome.withLock { outcome in
                                    outcome.standardError = Array(
                                        (outcome.standardError + bytes).suffix(standardErrorBytes)
                                    )
                                }
                            }
                        } catch {}
                    }
                    do {
                        try await read(execution.standardOutput, into: shared, limit: maximumMessageBytes)
                    } catch {
                        complaints.cancel()
                        writing.cancel()
                        throw error
                    }
                    await complaints.value
                    writing.cancel()
                    await writing.value
                }
                let exit: Exit =
                    switch result.terminationStatus {
                        case .exited(let code): .exited(Int(code))
                        case .signaled(let signal): .signalled(Int(signal))
                    }
                shared.outcome.withLock { $0.exit = exit }
                if let pid = shared.outcome.withLock({ $0.pid }) { shared.observer?.ended(group: pid) }
            } catch {
                shared.outcome.withLock { $0.failure = String(describing: error) }
                if let pid = shared.outcome.withLock({ $0.pid }) { shared.observer?.ended(group: pid) }
                if shared.outcome.withLock({ $0.launched }) == nil { shared.launched(nil) }
            }
        }

        private static func read(_ output: SubprocessOutputSequence, into shared: Shared, limit: Int) async throws {
            var splitter = LineSplitter(maximumLineBytes: limit)
            for try await buffer in output {
                let bytes = unsafe buffer.withUnsafeBytes { unsafe Array($0) }
                for line in splitter.feed(bytes) { shared.incoming.yield(line) }
                if splitter.overflowed { throw MessageTooLong(limit: limit) }
            }
        }

        private static func configuration(_ launch: StdioLaunch) -> Configuration {
            let environment = StdioLaunch.childEnvironment(inheriting: launch.inheriting, adding: launch.environment)
            var options = PlatformOptions()
            options.createSession = true
            options.teardownSequence = [
                .gracefulShutDown(toProcessGroup: true, allowedDurationToNextStep: .seconds(1)),
                .send(signal: .kill, toProcessGroup: true, allowedDurationToNextStep: .seconds(1))
            ]
            return Configuration(
                executable: launch.executable.contains("/")
                    ? .path(FilePath(launch.executable)) : .name(launch.executable),
                arguments: Arguments(launch.arguments),
                environment: .custom(
                    Dictionary(
                        uniqueKeysWithValues: environment.compactMap { name, value in
                            Environment.Key(rawValue: name).map { ($0, value) }
                        }
                    )
                ),
                workingDirectory: launch.workingDirectory.map { FilePath($0) },
                platformOptions: options
            )
        }
    }

#endif
