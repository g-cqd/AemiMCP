internal import AemiJSONCore
internal import Synchronization

extension MCPConnection {
    /// Reads the server's messages until the transport ends or the connection is dropped: the task holds the connection
    /// weakly, and the connection's `deinit` cancels it, so a connection never closed is still freed.
    func launchLoops() {
        let reader = Task { [weak self, transport] in
            for await line in transport.incoming {
                guard let self else { return }
                handle(line)
            }
            self?.shutdown()
        }
        state.withLock { $0.reader = reader }
    }

    func handle(_ line: [UInt8]) {
        switch MCPEnvelope.parse(line) {
            case .response(let id, let outcome): resolve(id, outcome)
            case .request(let id, let method, _): answer(method, id: id)
            case .notification(let method, let params): notice(method, params)
            case .malformed(let what): eventSink.yield(.malformed(what))
        }
    }

    private func answer(_ method: String, id: [UInt8]) {
        if method == "ping" {
            enqueue(MCPWire.result(id: id))
        } else {
            enqueue(MCPWire.failure(id: id, code: -32601, message: "Method not found"))
        }
    }

    private func notice(_ method: String, _ params: [UInt8]?) {
        let root = params.flatMap {
            try? AemiJSON.parse($0, options: JSONParseOptions(recordsContainerSpans: true)).root
        }
        switch method {
            case "notifications/tools/list_changed":
                eventSink.yield(.toolsChanged)
            case "notifications/resources/list_changed":
                eventSink.yield(.resourcesChanged)
            case "notifications/resources/updated":
                guard let uri = root?["uri"].string, !uri.isEmpty else { return }
                eventSink.yield(.resourceUpdated(uri: uri))
            case "notifications/message":
                guard let root else { return }
                let data = root["data"]
                let text = data.string ?? data.rawBytes.map { String(decoding: $0, as: UTF8.self) } ?? ""
                eventSink.yield(.log(level: root["level"].string, text: text))
            case "notifications/progress":
                guard let root, let token = Self.token(root["progressToken"]) else { return }
                let handler = state.withLock { $0.progress[token] }
                handler?(
                    MCPProgress(
                        progress: root["progress"].double ?? 0,
                        total: root["total"].double,
                        message: root["message"].string
                    )
                )
            default:
                break
        }
    }

    private static func token(_ value: JSON) -> String? {
        value.string ?? value.int.map(String.init)
    }
}
