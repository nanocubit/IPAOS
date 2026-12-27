import Foundation
#if canImport(WebKit)
import WebKit
#endif

public struct PersonalProfileGrant: Sendable, Equatable {
    public let taskID: String
    public let grantedAt: Date
    public let expiresAt: Date
    public init(taskID: String, grantedAt: Date, expiresAt: Date) {
        self.taskID = taskID; self.grantedAt = grantedAt; self.expiresAt = expiresAt
    }
    public func isValid(at now: Date) -> Bool { grantedAt < expiresAt && grantedAt <= now && now < expiresAt }
}

public enum BrowserProfileKind: Sendable {
    case ephemeral
    case agent(BrowserProfileID)
    /// Профиль iPAOS с личными входами пользователя (это не профиль Safari). Только с явным разрешением на задачу.
    case personal(BrowserProfileID, PersonalProfileGrant)
}

public enum BrowserConfigurationError: Error, Equatable, Sendable {
    case personalProfileGrantInvalid
    case personalProfileGrantTaskMismatch
}

/// Профиль обязателен и не имеет значения по умолчанию.
public struct BrowserSessionConfiguration: Sendable {
    public let sessionID: BrowserSessionID
    public let profile: BrowserProfileKind
    public init(sessionID: BrowserSessionID = BrowserSessionID(), profile: BrowserProfileKind) {
        self.sessionID = sessionID; self.profile = profile
    }

    /// Вызывается при создании и перед каждой привилегированной операцией.
    public func validate(forTaskID taskID: String?, at now: Date = Date()) throws {
        if case .personal(_, let grant) = profile {
            guard grant.isValid(at: now) else { throw BrowserConfigurationError.personalProfileGrantInvalid }
            guard let taskID, grant.taskID == taskID else {
                throw BrowserConfigurationError.personalProfileGrantTaskMismatch
            }
        }
    }
}

#if canImport(WebKit)
extension BrowserSessionConfiguration {
    @MainActor
    func makeDataStore(taskID: String?, now: Date = Date()) throws -> WKWebsiteDataStore {
        try validate(forTaskID: taskID, at: now)
        switch profile {
        case .ephemeral: return WKWebsiteDataStore.nonPersistent()
        case .agent(let id), .personal(let id, _): return WKWebsiteDataStore(forIdentifier: id.rawValue)
        }
    }
}
#endif
