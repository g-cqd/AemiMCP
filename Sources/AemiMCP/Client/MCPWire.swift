internal import AemiJSON

/// Fast streaming JSON-RPC 2.0 wire writers for the client state machine.
enum MCPWire {
    static func request(id: Int, method: String, params: [UInt8]?) -> [UInt8] {
        message { writer in
            put(&writer, "id", integer: id)
            put(&writer, "method", string: method)
            if let params { put(&writer, "params", raw: params) }
        }
    }

    static func notification(method: String, params: [UInt8]? = nil) -> [UInt8] {
        message { writer in
            put(&writer, "method", string: method)
            if let params { put(&writer, "params", raw: params) }
        }
    }

    static func result(id: [UInt8], _ result: String = "{}") -> [UInt8] {
        message { writer in
            put(&writer, "id", raw: id)
            put(&writer, "result", raw: Array(result.utf8))
        }
    }

    static func failure(id: [UInt8], code: Int, message text: String) -> [UInt8] {
        message { writer in
            put(&writer, "id", raw: id)
            writer.key("error")
            object(&writer) { error in
                put(&error, "code", integer: code)
                put(&error, "message", string: text)
            }
        }
    }

    static func cancelledParams(id: Int, reason: String) -> [UInt8] {
        var writer = JSONStreamWriter(options: .rfc8259)
        object(&writer) { body in
            put(&body, "requestId", integer: id)
            put(&body, "reason", string: reason)
        }
        return writer.finish()
    }

    private static func message(_ fields: (inout JSONStreamWriter) -> Void) -> [UInt8] {
        var writer = JSONStreamWriter(options: .rfc8259)
        object(&writer) { body in
            put(&body, "jsonrpc", string: "2.0")
            fields(&body)
        }
        return writer.finish()
    }

    static func object(_ writer: inout JSONStreamWriter, _ fields: (inout JSONStreamWriter) -> Void) {
        writer.beginObject()
        fields(&writer)
        writer.endObject()
    }

    static func put(_ writer: inout JSONStreamWriter, _ key: String, string: String) {
        writer.key(key)
        writer.string(string)
    }

    static func put(_ writer: inout JSONStreamWriter, _ key: String, integer: Int) {
        writer.key(key)
        writer.integer(integer)
    }

    static func put(_ writer: inout JSONStreamWriter, _ key: String, raw: [UInt8]) {
        writer.key(key)
        writer.raw(raw)
    }
}
