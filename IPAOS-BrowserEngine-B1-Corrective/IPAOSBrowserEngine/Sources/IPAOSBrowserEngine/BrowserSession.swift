import Foundation
import WebKit

public enum BrowserNavigationMode: Sendable, Equatable {
    case user
    case agent
}

/// Owns the shared website data store used by every tab in a browser session.
@MainActor
public final class BrowserSession {
    public let configuration: BrowserSessionConfiguration
    public var sessionID: BrowserSessionID {
        configuration.sessionID
    }

    internal let taskID: String?
    internal let websiteDataStore: WKWebsiteDataStore

    public init(
        configuration: BrowserSessionConfiguration,
        taskID: String? = nil,
        clock: @escaping @MainActor () -> Date = { Date() }
    ) throws {
        let now = clock()
        try configuration.validate(forTaskID: taskID, at: now)
        let dataStore = try configuration.makeDataStore(taskID: taskID, now: now)

        self.configuration = configuration
        self.taskID = taskID
        self.websiteDataStore = dataStore
    }

    internal func validate(at now: Date) throws {
        try configuration.validate(forTaskID: taskID, at: now)
    }

    internal func sharesDataStore(with other: BrowserSession) -> Bool {
        websiteDataStore === other.websiteDataStore
    }
}
