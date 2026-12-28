import Foundation

/// Normalized tuple origin for HTTP(S). Opaque and unsupported origins have no value.
public struct BrowserOrigin: Codable, Hashable, Sendable {
    public let scheme: String
    public let host: String
    public let port: Int

    public init?(url: URL) {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let scheme = components.scheme?.lowercased(),
            let host = components.host?.lowercased(),
            !host.isEmpty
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
        guard (1...65_535).contains(effectivePort) else {
            return nil
        }

        self.scheme = scheme
        self.host = host
        self.port = effectivePort
    }
}
