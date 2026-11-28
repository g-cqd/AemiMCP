import AemiJSONCore
import AemiMCP
import Foundation
import OrderedCollections
import Testing

@Suite("MCP Model, Schema, and Argument Parsing")
struct MCPModelAndSchemaTests {
    enum Mode: String, CaseIterable {
        case fast
        case thorough
    }

    @Test("Negotiates supported protocol versions and falls back to newest")
    func protocolNegotiation() {
        #expect(MCPProtocolVersion.negotiate(requested: "2024-11-05") == "2024-11-05")
        #expect(MCPProtocolVersion.negotiate(requested: "2025-11-25") == "2025-11-25")
        #expect(MCPProtocolVersion.negotiate(requested: "1999-01-01") == MCPProtocolVersion.offered)
        #expect(MCPProtocolVersion.negotiate(requested: nil) == MCPProtocolVersion.offered)
    }

    @Test("Validates MCPJSONObject and rejects non-object payloads")
    func jsonObjectValidation() throws {
        let valid = try MCPJSONObject(validating: Array(#"{"a":1}"#.utf8))
        #expect(try Self.wire(valid.jsonValue)["a"].int == 1)
        #expect(MCPJSONObject.empty.bytes == Array("{}".utf8))

        #expect(throws: MCPJSONObject.Invalid.self) {
            _ = try MCPJSONObject(validating: Array("[1,2]".utf8))
        }
        #expect(throws: MCPJSONObject.Invalid.self) {
            _ = try MCPJSONObject(validating: Array("not json".utf8))
        }
    }

    @Test("Tool annotations compute approval defaults per MCP 2025-06-18")
    func annotationsApproval() {
        #expect(MCPToolAnnotations().needsApproval == true)
        #expect(MCPToolAnnotations(readOnly: true).needsApproval == false)
        #expect(MCPToolAnnotations(destructive: false).needsApproval == false)
        #expect(MCPToolAnnotations(readOnly: false, destructive: true).needsApproval == true)
        #expect(MCPToolAnnotations.readOnlyLocal.needsApproval == false)
    }

    /// `value` as it goes on the wire, read back.
    static func wire(_ value: JSONValue) throws -> JSON {
        try AemiJSON.parse(value.encodedBytes()).root
    }

    @Test("Builds strict JSON schemas and encodes MCPTool deterministically")
    func schemaBuilder() throws {
        let schema = MCPSchema.object(
            properties: [
                "query": MCPSchema.string("Search query"),
                "limit": MCPSchema.integer("Max results", minimum: 1, maximum: 100),
                "mode": MCPSchema.string("Search mode", enum: ["fast", "thorough"]),
                "tags": MCPSchema.array(items: MCPSchema.string(), "Tag filter"),
                "exact": MCPSchema.boolean("Exact match")
            ],
            required: ["query"],
            additionalProperties: false
        )
        let tool = MCPTool(
            name: "search",
            title: "Search symbols",
            description: "Searches symbols.",
            schema: schema,
            annotations: .readOnlyLocal
        )
        let wire = try Self.wire(tool.jsonValue)
        #expect(wire["name"].string == "search")
        #expect(wire["title"].string == "Search symbols")
        #expect(wire["inputSchema"]["additionalProperties"].bool == false)
        #expect(wire["inputSchema"]["required"][index: 0].string == "query")
        #expect(wire["inputSchema"]["required"].count == 1)
        #expect(wire["inputSchema"]["properties"]["mode"]["enum"][index: 1].string == "thorough")
        #expect(wire["annotations"]["readOnlyHint"].bool == true)
        let order = try #require(String(bytes: tool.inputSchema.bytes, encoding: .utf8))
        let positions = ["query", "limit", "mode", "tags", "exact"]
            .compactMap { order.range(of: "\"\($0)\"")?.lowerBound }
        #expect(positions.count == 5 && positions == positions.sorted(), "properties keep the order they were given in")
    }

    @Test("Parses typed MCPToolArguments and reports clear validation errors")
    func toolArgumentsValidation() throws {
        let raw =
            try AemiJSON.parse(
                Array(#"{"query":"foo","limit":25,"flag":true,"paths":["a","b"],"mode":"fast"}"#.utf8)
            )
            .root
        let args = try MCPToolArguments(raw)
        #expect(try args.requiredString("query") == "foo")
        #expect(try args.integer("limit", in: 1 ... 100) == 25)
        #expect(try args.bool("flag") == true)
        #expect(try args.strings("paths") == ["a", "b"])
        #expect(try args.values("mode", of: Mode.self) == [.fast])

        #expect(throws: MCPToolArguments.ValidationError.self) {
            _ = try args.integer("limit", in: 1 ... 10)
        }
        #expect(throws: MCPToolArguments.ValidationError.self) {
            _ = try args.requiredString("missing")
        }
    }
}
