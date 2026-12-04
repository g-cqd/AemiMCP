#if canImport(FoundationEssentials)
    public import FoundationEssentials
#else
    public import Foundation
#endif

#if canImport(Darwin)
    internal import Darwin
#elseif canImport(Glibc)
    internal import Glibc
#elseif canImport(Musl)
    internal import Musl
#endif

/// Transport policy governing where credentials may travel and which addresses count as inward (RFC 6890).
public enum MCPEndpointPolicy {
    private static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "::1", "[::1]"]

    /// Returns a human-readable refusal reason (never repeating `url`) when `url` is unsafe, or `nil` when allowed.
    public static func refusal(for url: URL, carriesCredential: Bool) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = Self.host(of: url) else {
            return "it is not a URL"
        }
        switch scheme {
            case "https":
                return nil
            case "http" where !carriesCredential || loopbackHosts.contains(host):
                return nil
            case "http":
                return
                    "plain http to another machine would send the credential unencrypted; use https, or http only for localhost"
            default:
                return "it is not an http or https URL"
        }
    }

    /// Lowercased non-percent-encoded host of `url`.
    static func host(of url: URL) -> String? {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.host?.lowercased()
    }

    /// Whether `literal` parses as an IPv4 or IPv6 literal inside an RFC 6890 non-globally-reachable range.
    public static func isInwardAddress(_ literal: String) -> Bool {
        var bare = Substring(literal)
        if bare.hasPrefix("["), bare.hasSuffix("]") { bare = bare.dropFirst().dropLast() }
        if let zone = bare.firstIndex(of: "%") { bare = bare[..<zone] }
        let string = String(bare)
        var v4 = in_addr()
        if unsafe inet_pton(AF_INET, string, &v4) == 1 {
            let octets = withUnsafeBytes(of: v4.s_addr) { unsafe Array($0) }
            return inwardV4(octets)
        }
        var v6 = in6_addr()
        guard unsafe inet_pton(AF_INET6, string, &v6) == 1 else { return false }
        let octets = withUnsafeBytes(of: v6) { unsafe Array($0) }
        return inwardV6(octets)
    }

    private static func inwardV4(_ bytes: [UInt8]) -> Bool {
        let (first, second) = (bytes[0], bytes[1])
        switch first {
            case 0, 10, 127: return true
            case 100: return (64 ... 127).contains(second)
            case 169: return second == 254
            case 172: return (16 ... 31).contains(second)
            case 192: return second == 168 || (second == 0 && (bytes[2] == 0 || bytes[2] == 2))
            case 198: return second == 18 || second == 19 || (second == 51 && bytes[2] == 100)
            case 203: return second == 0 && bytes[2] == 113
            default: return first >= 224
        }
    }

    private static func inwardV6(_ bytes: [UInt8]) -> Bool {
        let zeros = bytes[0 ..< 10].allSatisfy { $0 == 0 }
        if zeros, (bytes[10] == 0xFF && bytes[11] == 0xFF) || (bytes[10] == 0 && bytes[11] == 0) {
            if bytes[10] == 0, bytes[12 ..< 16].allSatisfy({ $0 == 0 }) || bytes[12 ..< 15].allSatisfy({ $0 == 0 }) {
                return true
            }
            return inwardV4(Array(bytes[12 ..< 16]))
        }
        if bytes[0] == 0x00, bytes[1] == 0x64, bytes[2] == 0xFF, bytes[3] == 0x9B,
            bytes[4 ..< 12].allSatisfy({ $0 == 0 })
        {
            return inwardV4(Array(bytes[12 ..< 16]))
        }
        switch bytes[0] {
            case 0xFC, 0xFD: return true
            case 0xFE: return bytes[1] & 0xC0 == 0x80 || bytes[1] & 0xC0 == 0xC0
            case 0xFF: return true
            default: return bytes[0] == 0x20 && bytes[1] == 0x01 && bytes[2] == 0x0D && bytes[3] == 0xB8
        }
    }
}
