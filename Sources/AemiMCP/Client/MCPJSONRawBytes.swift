internal import AemiJSONCore

extension JSON {
    /// Copies the raw UTF-8 slice backing this JSON value when container spans were recorded.
    var rawBytes: [UInt8]? {
        unsafe withRawJSONBytes { unsafe Array($0) }
    }
}
