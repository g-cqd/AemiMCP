internal import AemiJSONCore

/// Classifies one inbound JSON-RPC 2.0 frame received by an ``MCPConnection``.
enum MCPEnvelope {
    case response(id: Int, outcome: Result<JSON, MCPError>)
    case request(id: [UInt8], method: String, params: [UInt8]?)
    case notification(method: String, params: [UInt8]?)
    case malformed(String)

    static func parse(_ bytes: [UInt8]) -> MCPEnvelope {
        guard
            let document = try? AemiJSON.parse(bytes, options: JSONParseOptions(recordsContainerSpans: true)),
            document.root.isObject
        else { return .malformed(Self.describe(bytes)) }
        let root = document.root
        let id = root["id"].rawBytes
        let params = root["params"].isObject ? root["params"].rawBytes : nil
        if let method = root["method"].string {
            guard let id else { return .notification(method: method, params: params) }
            return .request(id: id, method: method, params: params)
        }
        guard let number = root["id"].int else {
            return .malformed("a message with no method and no id of this client's")
        }
        if root["error"].isObject {
            return .response(
                id: number,
                outcome: .failure(
                    .rpc(code: root["error"]["code"].int ?? 0, message: root["error"]["message"].string ?? "")
                )
            )
        }
        guard root["result"].isObject else {
            return .response(id: number, outcome: .failure(.malformedResponse("the result is not an object")))
        }
        return .response(id: number, outcome: .success(root["result"]))
    }

    private static func describe(_ bytes: [UInt8]) -> String {
        let text = String(decoding: bytes.prefix(60), as: UTF8.self)
        return bytes.count > 60 ? text + "…" : text
    }
}
