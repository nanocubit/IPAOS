import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Normalized tuple origin for HTTP(S). Opaque and unsupported origins have no value.
public struct BrowserOrigin: Codable, Hashable, Sendable {
    public let scheme: String
    public let host: String
    public let port: Int

    public init?(url: URL) {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let scheme = components.scheme?.lowercased(),
            let rawHost = url.host,
            !rawHost.isEmpty
        else {
            return nil
        }

        let defaultPort: Int
        switch scheme {
        case "http":
            defaultPort = 80
        case "https":
            defaultPort = 443
        default:
            return nil
        }

        let effectivePort = components.port ?? defaultPort
        guard
            (0...65_535).contains(effectivePort),
            let normalizedHost = Self.normalizeHost(rawHost)
        else {
            return nil
        }

        self.scheme = scheme
        self.host = normalizedHost
        self.port = effectivePort
    }

    private static func normalizeHost(_ rawHost: String) -> String? {
        let host = rawHost.lowercased()
        guard !host.isEmpty else {
            return nil
        }

        if host.contains(":") {
            return normalizeIPv6(host)
        }
        if let ipv4 = normalizeIPv4(host) {
            return ipv4
        }
        if endsInNumericLabel(host) {
            return nil
        }

        return host
    }

    private static func normalizeIPv4(_ host: String) -> String? {
        var address = in_addr()
        let parsed = host.withCString {
            inet_pton(AF_INET, $0, &address)
        }
        guard parsed == 1 else {
            return nil
        }

        var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        let rendered = buffer.withUnsafeMutableBufferPointer { pointer in
            inet_ntop(
                AF_INET,
                &address,
                pointer.baseAddress,
                socklen_t(INET_ADDRSTRLEN)
            )
        }
        guard let rendered else {
            return nil
        }

        return String(cString: rendered).lowercased()
    }

    private static func normalizeIPv6(_ host: String) -> String? {
        var address = in6_addr()
        let parsed = host.withCString {
            inet_pton(AF_INET6, $0, &address)
        }
        guard parsed == 1 else {
            return nil
        }

        var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let rendered = buffer.withUnsafeMutableBufferPointer { pointer in
            inet_ntop(
                AF_INET6,
                &address,
                pointer.baseAddress,
                socklen_t(INET6_ADDRSTRLEN)
            )
        }
        guard let rendered else {
            return nil
        }

        return String(cString: rendered).lowercased()
    }

    private static func endsInNumericLabel(_ host: String) -> Bool {
        let withoutTrailingDot = host.hasSuffix(".") ? String(host.dropLast()) : host
        guard let lastLabel = withoutTrailingDot.split(separator: ".").last else {
            return false
        }

        let label = lastLabel.lowercased()
        if label.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) {
            return !label.isEmpty
        }
        if label.hasPrefix("0x") {
            let digits = label.dropFirst(2)
            return !digits.isEmpty && digits.utf8.allSatisfy {
                ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102)
            }
        }
        return false
    }

    private enum CodingKeys: String, CodingKey {
        case scheme
        case host
        case port
    }

    /// Prevent JSON decoding from manufacturing a non-canonical or unsupported origin.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let scheme = try container.decode(String.self, forKey: .scheme)
        let host = try container.decode(String.self, forKey: .host)
        let port = try container.decode(Int.self, forKey: .port)

        var components = URLComponents()
        components.scheme = scheme
        components.host = host.contains(":") ? "[\(host)]" : host
        components.port = port
        guard
            let url = components.url,
            let normalized = BrowserOrigin(url: url),
            normalized.scheme == scheme,
            normalized.host == host,
            normalized.port == port
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .host,
                in: container,
                debugDescription: "BrowserOrigin must contain a canonical HTTP(S) origin."
            )
        }
        self = normalized
    }
}
