internal import AemiKernels

/// Strict O(*n*) line splitter for client stdio streams using `AemiKernels.firstIndexOfByte`.
///
/// Any line exceeding `maximumLineBytes` permanently marks the stream `overflowed` and halts framing,
/// whether the oversized line arrived in one chunk or across arbitrarily small chunks.
struct LineSplitter: Sendable {
    private var pending: [UInt8] = []
    private let maximumLineBytes: Int
    private(set) var overflowed = false

    init(maximumLineBytes: Int) {
        self.maximumLineBytes = maximumLineBytes
    }

    mutating func feed(_ bytes: [UInt8]) -> [[UInt8]] {
        bytes.withUnsafeBufferPointer { unsafe feed($0) }
    }

    mutating func feed(_ buffer: UnsafeBufferPointer<UInt8>) -> [[UInt8]] {
        guard !overflowed, let base = buffer.baseAddress, !buffer.isEmpty else { return [] }
        var lines: [[UInt8]] = []
        var start = 0
        while start < buffer.count {
            let remaining = buffer.count - start
            let offset = unsafe AemiKernels.firstIndexOfByte(base: base + start, count: remaining, needle: 0x0A)
            guard offset < remaining else { break }
            let newline = start + offset
            guard pending.count + (newline - start) <= maximumLineBytes else {
                overflowed = true
                pending = []
                return lines
            }
            let slice = unsafe UnsafeBufferPointer(rebasing: buffer[start ..< newline])
            if pending.isEmpty {
                unsafe append(slice, to: &lines)
            } else {
                unsafe pending.append(contentsOf: slice)
                pending.withUnsafeBufferPointer { unsafe append($0, to: &lines) }
                pending.removeAll(keepingCapacity: true)
            }
            start = newline + 1
        }
        if start < buffer.count {
            let tail = unsafe UnsafeBufferPointer(rebasing: buffer[start...])
            unsafe pending.append(contentsOf: tail)
        }
        if pending.count > maximumLineBytes {
            overflowed = true
            pending = []
        }
        return lines
    }

    private func append(_ line: UnsafeBufferPointer<UInt8>, to lines: inout [[UInt8]]) {
        var count = line.count
        if count > 0, unsafe line[count - 1] == 0x0D { count -= 1 }
        if count > 0 {
            let trimmed = unsafe UnsafeBufferPointer(rebasing: line[0 ..< count])
            lines.append(unsafe Array(trimmed))
        }
    }
}

struct MessageTooLong: Error, Sendable, CustomStringConvertible {
    let limit: Int
    var description: String { "the server sent a message longer than \(limit) bytes" }
}
