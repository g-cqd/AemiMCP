internal import AemiDigest

/// RFC 7636 PKCE S256 code verifier and challenge pair, backed by `AemiDigest` SHA-256 on macOS and Linux.
public struct MCPPKCE: Sendable, Equatable {
    public let verifier: String
    public let challenge: String

    /// Computes the S256 challenge for `verifier`.
    public init(verifier: String) {
        self.verifier = verifier
        self.challenge = Self.base64URLEncode(ContentDigest.sha256(Array(verifier.utf8)))
    }

    /// Generates a fresh pair from 32 cryptographically random bytes.
    public static func generate() -> MCPPKCE {
        var rng = SystemRandomNumberGenerator()
        let bytes = (0 ..< 32).map { _ in UInt8.random(in: .min ... .max, using: &rng) }
        return MCPPKCE(verifier: base64URLEncode(bytes))
    }

    /// Unpadded base64url (RFC 4648 §5).
    static func base64URLEncode(_ bytes: [UInt8]) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)
        var output: [UInt8] = []
        output.reserveCapacity((bytes.count * 4 + 2) / 3)
        var index = 0
        while index < bytes.count {
            let count = Swift.min(3, bytes.count - index)
            var chunk: UInt32 = 0
            for offset in 0 ..< 3 {
                chunk <<= 8
                if offset < count { chunk |= UInt32(bytes[index + offset]) }
            }
            for sextet in 0 ... count {
                output.append(alphabet[Int((chunk >> UInt32(18 - 6 * sextet)) & 0x3F)])
            }
            index += count
        }
        return String(decoding: output, as: UTF8.self)
    }
}

/// URL query / `application/x-www-form-urlencoded` serializer.
enum MCPFormEncoding {
    static func query(_ pairs: [(String, String)], spaceAs space: String = "+") -> String {
        pairs.map { name, value in
            encode(name, spaceAs: space) + "=" + encode(value, spaceAs: space)
        }
        .joined(separator: "&")
    }

    private static func encode(_ value: String, spaceAs space: String) -> String {
        let hex = Array("0123456789ABCDEF".utf8)
        var out = ""
        for byte in value.utf8 {
            switch byte {
                case 0x2A, 0x2D, 0x2E, 0x30 ... 0x39, 0x41 ... 0x5A, 0x5F, 0x61 ... 0x7A:
                    out.append(Character(UnicodeScalar(byte)))
                case 0x20:
                    out += space
                default:
                    out.append("%")
                    out.append(Character(UnicodeScalar(hex[Int(byte >> 4)])))
                    out.append(Character(UnicodeScalar(hex[Int(byte & 0x0F)])))
            }
        }
        return out
    }
}
