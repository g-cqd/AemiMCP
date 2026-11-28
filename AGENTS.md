# Working in `AemiMCP`

Model Context Protocol (MCP) server, client, stdio/Streamable HTTP transports, and OAuth 2.1 PKCE discovery in Swift 6 (`g-cqd/AemiMCP`).

## Engineering principles

- **Verify claims with executable checks.** Every behaviour change and bug fix requires a test; performance claims require measured before/after data.
- **Strictness.** Swift 6 language mode, strict concurrency, strict memory safety, and warnings as errors. No force-unwraps or force-casts in shipped code.
- **Bounded work and security.** Bound untrusted frames, lines, HTTP bodies, SSE events, and pagination loops before allocating; scrub child environments; enforce loopback/HTTPS and inward-address SSRF policies on credentialed and OAuth endpoints; enforce Origin checks on HTTP responders.
- **Factual documentation.** Keep `README.md`, `docs/`, and `Package.swift` factual and aligned with the code—no roadmaps or diary logs.

## Commands

```sh
AEMIMCP_HTTP=1 swift test
env -u AEMIMCP_HTTP swift build --target AemiMCP
swift format lint --strict --recursive Sources Tests Package.swift
```
