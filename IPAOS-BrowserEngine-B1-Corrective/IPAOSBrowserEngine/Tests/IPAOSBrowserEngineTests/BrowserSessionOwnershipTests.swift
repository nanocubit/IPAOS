#if canImport(WebKit)
import XCTest
@testable import IPAOSBrowserEngine

@MainActor
final class BrowserSessionOwnershipTests: XCTestCase {
    func testAdaptersInSameEphemeralSessionShareDataStore() throws {
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        let first = try WKBrowserAdapter(session: session)
        let second = try WKBrowserAdapter(session: session)

        XCTAssertTrue(first.usesSessionDataStoreForTesting)
        XCTAssertTrue(second.usesSessionDataStoreForTesting)
        XCTAssertTrue(first.webView.configuration.websiteDataStore
            === second.webView.configuration.websiteDataStore)
        first.close()
        second.close()
    }

    func testIndependentEphemeralSessionsHaveDifferentDataStores() throws {
        let firstSession = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        let secondSession = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        let firstAdapter = try WKBrowserAdapter(session: firstSession)
        let secondAdapter = try WKBrowserAdapter(session: secondSession)

        XCTAssertFalse(firstSession.sharesDataStore(with: secondSession))
        XCTAssertFalse(firstAdapter.webView.configuration.websiteDataStore
            === secondAdapter.webView.configuration.websiteDataStore)
        firstAdapter.close()
        secondAdapter.close()
    }

    func testPersonalSessionRejectsWrongTaskID() throws {
        let grant = PersonalProfileGrant(
            taskID: "task-A",
            grantedAt: Date(timeIntervalSince1970: 100),
            expiresAt: Date(timeIntervalSince1970: 200))
        let configuration = BrowserSessionConfiguration(
            profile: .personal(BrowserProfileID(), grant))

        XCTAssertThrowsError(try BrowserSession(
            configuration: configuration,
            taskID: "task-B",
            clock: { Date(timeIntervalSince1970: 150) })) {
                XCTAssertEqual(
                    $0 as? BrowserConfigurationError,
                    .personalProfileGrantTaskMismatch)
            }
    }

    func testSessionValidationDetectsExpiredGrant() throws {
        let grant = PersonalProfileGrant(
            taskID: "task-A",
            grantedAt: Date(timeIntervalSince1970: 100),
            expiresAt: Date(timeIntervalSince1970: 200))
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(
                profile: .personal(BrowserProfileID(), grant)),
            taskID: "task-A",
            clock: { Date(timeIntervalSince1970: 150) })

        XCTAssertNoThrow(try session.validate(at: Date(timeIntervalSince1970: 199)))
        XCTAssertThrowsError(try session.validate(at: Date(timeIntervalSince1970: 200))) {
            XCTAssertEqual(
                $0 as? BrowserConfigurationError,
                .personalProfileGrantInvalid)
        }
    }
}
#endif
