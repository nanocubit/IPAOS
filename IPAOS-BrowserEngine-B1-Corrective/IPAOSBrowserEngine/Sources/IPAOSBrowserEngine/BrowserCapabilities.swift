import Foundation

public enum BrowserAdapterKind: String, Codable, Sendable {
    case wkWebView, safariWebExtension, externalSystemBrowser
}

public enum BrowserCapability: String, Codable, CaseIterable, Sendable {
    case navigate, inspectDOM, captureSnapshot, executeDOMAction, backgroundPageExecution
    // Доступ к личному профилю — разрешение задачи (PersonalProfileGrant), а не свойство адаптера.
}

public enum CapabilityLevel: String, Codable, Sendable {
    case supported, limited, unverified, unsupported
}

public enum BrowserGatewayError: Error, Equatable, Sendable {
    case unsupportedCapability(BrowserCapability)
    case capabilityNotVerified(BrowserCapability)
    case adapterUnavailable(BrowserAdapterKind)
}

public struct BrowserAdapterCapabilities: Sendable {
    public let adapter: BrowserAdapterKind
    private let levels: [BrowserCapability: CapabilityLevel]

    public init(adapter: BrowserAdapterKind, levels: [BrowserCapability: CapabilityLevel]) {
        self.adapter = adapter; self.levels = levels
    }

    public func level(for capability: BrowserCapability) -> CapabilityLevel {
        levels[capability] ?? .unsupported
    }

    /// supported и limited допускаются; unverified и unsupported дают разные типизированные ошибки.
    public func require(_ capability: BrowserCapability) throws {
        switch level(for: capability) {
        case .supported, .limited: return
        case .unverified: throw BrowserGatewayError.capabilityNotVerified(capability)
        case .unsupported: throw BrowserGatewayError.unsupportedCapability(capability)
        }
    }
}
