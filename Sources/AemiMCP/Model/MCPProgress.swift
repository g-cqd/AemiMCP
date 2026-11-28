/// Progress reported by `notifications/progress` for an in-flight tool call.
public struct MCPProgress: Sendable, Equatable {
    public let progress: Double
    public let total: Double?
    public let message: String?

    public init(progress: Double, total: Double? = nil, message: String? = nil) {
        self.progress = progress
        self.total = total
        self.message = message
    }
}
