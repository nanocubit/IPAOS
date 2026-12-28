import Foundation

public enum BrowserNavigationBlockReason: Equatable, Sendable {
    case missingURL
    case unsupportedURL
    case unsupportedMIMEType
}

public struct BrowserNavigationBlockEvent: Equatable, Sendable {
    public let url: URL?
    public let reason: BrowserNavigationBlockReason

    public init(url: URL?, reason: BrowserNavigationBlockReason) {
        self.url = url
        self.reason = reason
    }
}

enum BrowserNavigationDecision: Equatable, Sendable {
    case allow
    case cancel(BrowserNavigationBlockReason)
}

enum BrowserNavigationPolicy {
    static func evaluateAction(url: URL?) -> BrowserNavigationDecision {
        guard let url else {
            return .cancel(.missingURL)
        }
        guard BrowserURLPolicy.isAllowed(url) else {
            return .cancel(.unsupportedURL)
        }
        return .allow
    }

    static func evaluateResponse(
        url: URL?,
        canShowMIMEType: Bool
    ) -> BrowserNavigationDecision {
        guard let url else {
            return .cancel(.missingURL)
        }
        guard BrowserURLPolicy.isAllowed(url) else {
            return .cancel(.unsupportedURL)
        }
        guard canShowMIMEType else {
            return .cancel(.unsupportedMIMEType)
        }
        return .allow
    }
}
