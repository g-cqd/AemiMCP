/// Launch configuration for a child-process stdio MCP server.
public struct StdioLaunch: Sendable, Equatable {
    /// Executable path or name looked up on the child's `PATH`.
    public var executable: String
    /// Command-line arguments passed to the child.
    public var arguments: [String]
    /// Explicit environment variables overlaid onto the scrubbed base environment.
    public var environment: [String: String]
    /// Working directory for the child process, or `nil` to inherit the host's.
    public var workingDirectory: String?
    /// Host environment from which the minimal allowlist is extracted.
    public var inheriting: [String: String]

    public init(
        executable: String,
        arguments: [String],
        environment: [String: String] = [:],
        workingDirectory: String? = nil,
        inheriting: [String: String]
    ) {
        self.executable = executable
        self.arguments = arguments
        self.environment = environment
        self.workingDirectory = workingDirectory
        self.inheriting = inheriting
    }

    /// Scrubs `inheriting` down to baseline runtime variables (`PATH`, `HOME`, `USER`, `LOGNAME`, `SHELL`,
    /// `TERM`, `TMPDIR`, `LANG`, `LANGUAGE`, `LC_*`) and overlays `adding`, preventing ambient host secrets
    /// from leaking into third-party MCP servers.
    public static func childEnvironment(inheriting: [String: String], adding: [String: String]) -> [String: String] {
        var environment = inheriting.filter { name, _ in
            Self.passed.contains(name) || name.hasPrefix("LC_")
        }
        for (name, value) in adding { environment[name] = value }
        return environment
    }

    private static let passed: Set<String> = [
        "PATH", "HOME", "USER", "LOGNAME", "SHELL", "TERM", "TMPDIR", "LANG", "LANGUAGE"
    ]
}
