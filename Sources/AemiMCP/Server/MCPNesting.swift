/// How deeply a message nests objects and arrays, read from its bytes without parsing them, so a hostile message is
/// refused before any parser recurses or allocates for it.
enum MCPNesting {
    /// The deepest nesting in `bytes`, counting brackets outside strings; the scan stops once it exceeds `limit`.
    /// - Complexity: O(*n*) in the bytes up to where it stops.
    static func depth(of bytes: [UInt8], stoppingAbove limit: Int) -> Int {
        var depth = 0
        var deepest = 0
        var inString = false
        var escaped = false
        for byte in bytes {
            if inString {
                if escaped {
                    escaped = false
                } else if byte == UInt8(ascii: "\\") {
                    escaped = true
                } else if byte == UInt8(ascii: "\"") {
                    inString = false
                }
                continue
            }
            switch byte {
                case UInt8(ascii: "\""): inString = true
                case UInt8(ascii: "{"), UInt8(ascii: "["):
                    depth += 1
                    deepest = Swift.max(deepest, depth)
                    if deepest > limit { return deepest }
                case UInt8(ascii: "}"), UInt8(ascii: "]"): depth -= 1
                default: break
            }
        }
        return deepest
    }
}
