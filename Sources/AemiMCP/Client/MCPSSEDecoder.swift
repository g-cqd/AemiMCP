/// Incremental WHATWG Server-Sent Events decoder with strict per-line and per-event byte ceilings.
public struct MCPSSEEvent: Sendable, Equatable {
    public var name: String
    public var data: [UInt8]

    public init(name: String = "message", data: [UInt8]) {
        self.name = name
        self.data = data
    }
}

public enum MCPSSEError: Error, Sendable, Equatable {
    case eventTooLarge(limit: Int)
}

public struct MCPSSEDecoder: Sendable {
    public struct Limits: Sendable, Equatable {
        public var maximumEventBytes: Int

        public init(maximumEventBytes: Int) { self.maximumEventBytes = maximumEventBytes }

        public static let standard = Limits(maximumEventBytes: 8 << 20)
    }

    public enum Ending: Sendable, Equatable {
        case complete
        case unterminatedEvent
    }

    private let limits: Limits
    public private(set) var lastEventID: String?
    public private(set) var retry: Duration?
    private var carry: [UInt8] = []
    private var name: [UInt8] = []
    private var data: [UInt8] = []
    private var hasData = false
    private var pendingLineFeed = false
    private var atStart = true

    public init(limits: Limits = .standard) { self.limits = limits }

    public mutating func feed(_ chunk: [UInt8], into events: inout [MCPSSEEvent]) throws(MCPSSEError) {
        try feed(chunk[...], into: &events)
    }

    public mutating func feed(_ chunk: ArraySlice<UInt8>, into events: inout [MCPSSEEvent]) throws(MCPSSEError) {
        var start = chunk.startIndex
        var index = chunk.startIndex
        let end = chunk.endIndex
        if pendingLineFeed, index < end {
            pendingLineFeed = false
            if chunk[index] == 0x0A {
                start = index + 1
                index = start
            }
        }
        while index < end {
            let byte = chunk[index]
            if byte == 0x0A || byte == 0x0D {
                try endLine(chunk[start ..< index], into: &events)
                if byte == 0x0D {
                    if index + 1 < end {
                        if chunk[index + 1] == 0x0A { index += 1 }
                    } else {
                        pendingLineFeed = true
                    }
                }
                start = index + 1
            }
            index += 1
        }
        guard start < end else { return }
        guard carry.count + (end - start) + data.count <= limits.maximumEventBytes else {
            throw .eventTooLarge(limit: limits.maximumEventBytes)
        }
        carry.append(contentsOf: chunk[start ..< end])
    }

    public func finish() -> Ending {
        carry.isEmpty && !hasData ? .complete : .unterminatedEvent
    }

    private mutating func endLine(_ tail: ArraySlice<UInt8>, into events: inout [MCPSSEEvent]) throws(MCPSSEError) {
        if carry.isEmpty {
            try process(tail, into: &events)
            return
        }
        carry.append(contentsOf: tail)
        let line = carry
        carry.removeAll(keepingCapacity: true)
        try process(line[...], into: &events)
    }

    private mutating func process(_ raw: ArraySlice<UInt8>, into events: inout [MCPSSEEvent]) throws(MCPSSEError) {
        guard raw.count + data.count <= limits.maximumEventBytes else {
            throw .eventTooLarge(limit: limits.maximumEventBytes)
        }
        var line = raw
        if atStart {
            atStart = false
            let i0 = line.startIndex
            if line.count >= 3, line[i0] == 0xEF, line[i0 + 1] == 0xBB, line[i0 + 2] == 0xBF {
                line = line[(i0 + 3)...]
            }
        }
        if line.isEmpty {
            dispatch(into: &events)
            return
        }
        var colon = line.startIndex
        while colon < line.endIndex, line[colon] != 0x3A { colon += 1 }
        let field = line[line.startIndex ..< colon]
        var valueStart = Swift.min(colon + 1, line.endIndex)
        if valueStart < line.endIndex, line[valueStart] == 0x20 { valueStart += 1 }
        let value = line[valueStart ..< line.endIndex]
        if field.elementsEqual(Self.dataField) {
            data.append(contentsOf: value)
            data.append(0x0A)
            hasData = true
        } else if field.elementsEqual(Self.eventField) {
            name.removeAll(keepingCapacity: true)
            name.append(contentsOf: value)
        } else if field.elementsEqual(Self.idField) {
            remember(id: value)
        } else if field.elementsEqual(Self.retryField) {
            remember(retry: value)
        }
    }

    private mutating func remember(id value: ArraySlice<UInt8>) {
        guard !value.contains(0) else { return }
        lastEventID = String(decoding: value, as: UTF8.self)
    }

    private mutating func remember(retry value: ArraySlice<UInt8>) {
        guard !value.isEmpty, value.count <= 9 else { return }
        var milliseconds = 0
        for byte in value {
            guard byte >= 0x30, byte <= 0x39 else { return }
            milliseconds = milliseconds * 10 + Int(byte - 0x30)
        }
        retry = .milliseconds(milliseconds)
    }

    private mutating func dispatch(into events: inout [MCPSSEEvent]) {
        defer {
            name.removeAll(keepingCapacity: true)
            data.removeAll(keepingCapacity: true)
            hasData = false
        }
        guard hasData else { return }
        data.removeLast()
        events.append(MCPSSEEvent(name: name.isEmpty ? "message" : String(decoding: name, as: UTF8.self), data: data))
    }

    private static let dataField = Array("data".utf8)
    private static let eventField = Array("event".utf8)
    private static let idField = Array("id".utf8)
    private static let retryField = Array("retry".utf8)
}
