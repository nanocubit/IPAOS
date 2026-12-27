import Foundation
import IPAOSBrowserEngine

enum BrowserAddressResolverError: LocalizedError {
    case emptyAddress
    case unsupportedScheme
    case invalidHost
    case invalidPort
    case searchUnavailable
    case searchProviderReturnedBlockedURL

    var errorDescription: String? {
        switch self {
        case .emptyAddress:
            return "Введите адрес сайта или поисковый запрос."
        case .unsupportedScheme:
            return "Поддерживаются только HTTP- и HTTPS-адреса."
        case .invalidHost:
            return "Не удалось распознать адрес сайта."
        case .invalidPort:
            return "Порт в адресе указан некорректно."
        case .searchUnavailable:
            return "Поисковая система не настроена."
        case .searchProviderReturnedBlockedURL:
            return "Поисковая система вернула недопустимый адрес."
        }
    }
}

enum BrowserAddressResolver {
    static func resolve(
        _ input: String,
        searchURL: (String) throws -> URL
    ) throws -> URL {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            throw BrowserAddressResolverError.emptyAddress
        }

        if value == "about:blank" {
            guard let url = URL(string: value), BrowserURLPolicy.isAllowed(url) else {
                throw BrowserAddressResolverError.unsupportedScheme
            }
            return url
        }

        if value.range(
            of: #"^[A-Za-z][A-Za-z0-9+.-]*://"#,
            options: .regularExpression
        ) != nil {
            guard let url = URL(string: value), BrowserURLPolicy.isAllowed(url) else {
                throw BrowserAddressResolverError.unsupportedScheme
            }
            return url
        }

        if value.rangeOfCharacter(from: .whitespacesAndNewlines) != nil {
            return try validatedSearchURL(value, searchURL: searchURL)
        }

        var components = URLComponents(string: "https://\(value)")
        guard let host = components?.host, !host.isEmpty else {
            if hasExplicitUnsupportedScheme(value) {
                throw BrowserAddressResolverError.unsupportedScheme
            }
            return try validatedSearchURL(value, searchURL: searchURL)
        }

        if let port = components?.port, !(1...65535).contains(port) {
            throw BrowserAddressResolverError.invalidPort
        }

        let normalizedHost = host.lowercased()
        let looksLikeHost = normalizedHost.contains(".")
            || normalizedHost == "localhost"
            || normalizedHost.contains(":")
        guard looksLikeHost else {
            if hasExplicitUnsupportedScheme(value) {
                throw BrowserAddressResolverError.unsupportedScheme
            }
            return try validatedSearchURL(value, searchURL: searchURL)
        }

        components?.scheme = "https"
        guard let url = components?.url, BrowserURLPolicy.isAllowed(url) else {
            throw BrowserAddressResolverError.invalidHost
        }
        return url
    }

    private static func hasExplicitUnsupportedScheme(_ value: String) -> Bool {
        value.range(
            of: #"^[A-Za-z][A-Za-z0-9+.-]*:"#,
            options: .regularExpression
        ) != nil
    }

    private static func validatedSearchURL(
        _ query: String,
        searchURL: (String) throws -> URL
    ) throws -> URL {
        let url: URL
        do {
            url = try searchURL(query)
        } catch {
            throw BrowserAddressResolverError.searchUnavailable
        }
        guard BrowserURLPolicy.isAllowed(url) else {
            throw BrowserAddressResolverError.searchProviderReturnedBlockedURL
        }
        return url
    }
}
