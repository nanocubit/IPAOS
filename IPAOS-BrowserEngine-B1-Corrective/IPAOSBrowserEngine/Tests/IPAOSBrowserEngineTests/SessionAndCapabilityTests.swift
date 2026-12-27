import XCTest
@testable import IPAOSBrowserEngine


final class SessionAndCapabilityTests: XCTestCase {
    func t(_ s: TimeInterval) -> Date { Date(timeIntervalSince1970: s) }

    func testGrantValidityBoundaries() {
        let g = PersonalProfileGrant(taskID: "t", grantedAt: t(100), expiresAt: t(200))
        XCTAssertFalse(g.isValid(at: t(99)))
        XCTAssertTrue(g.isValid(at: t(100)))
        XCTAssertTrue(g.isValid(at: t(199)))
        XCTAssertFalse(g.isValid(at: t(200)))
    }
    func testGrantWithInvertedOrEqualDatesInvalid() {
        XCTAssertFalse(PersonalProfileGrant(taskID: "t", grantedAt: t(100), expiresAt: t(50)).isValid(at: t(75)))
        XCTAssertFalse(PersonalProfileGrant(taskID: "t", grantedAt: t(100), expiresAt: t(100)).isValid(at: t(100)))
    }
    func testPersonalProfileRequiresMatchingTask() {
        let g = PersonalProfileGrant(taskID: "t", grantedAt: t(0), expiresAt: t(100))
        let c = BrowserSessionConfiguration(profile: .personal(BrowserProfileID(), g))
        XCTAssertNoThrow(try c.validate(forTaskID: "t", at: t(50)))
        XCTAssertThrowsError(try c.validate(forTaskID: "other", at: t(50))) {
            XCTAssertEqual($0 as? BrowserConfigurationError, .personalProfileGrantTaskMismatch)
        }
        XCTAssertThrowsError(try c.validate(forTaskID: nil, at: t(50))) {
            XCTAssertEqual($0 as? BrowserConfigurationError, .personalProfileGrantTaskMismatch)
        }
        XCTAssertThrowsError(try c.validate(forTaskID: "t", at: t(150))) {
            XCTAssertEqual($0 as? BrowserConfigurationError, .personalProfileGrantInvalid)
        }
    }
    func testEphemeralAndAgentIgnoreTaskID() {
        XCTAssertNoThrow(try BrowserSessionConfiguration(profile: .ephemeral).validate(forTaskID: nil))
        XCTAssertNoThrow(try BrowserSessionConfiguration(profile: .agent(BrowserProfileID())).validate(forTaskID: "x"))
    }

    func testCapabilityLevelsMapToDistinctErrors() throws {
        let c = BrowserAdapterCapabilities(adapter: .wkWebView, levels: [
            .navigate: .supported, .inspectDOM: .limited, .captureSnapshot: .unverified,
            .executeDOMAction: .unsupported])
        XCTAssertNoThrow(try c.require(.navigate))
        XCTAssertNoThrow(try c.require(.inspectDOM))
        XCTAssertThrowsError(try c.require(.captureSnapshot)) {
            XCTAssertEqual($0 as? BrowserGatewayError, .capabilityNotVerified(.captureSnapshot))
        }
        XCTAssertThrowsError(try c.require(.executeDOMAction)) {
            XCTAssertEqual($0 as? BrowserGatewayError, .unsupportedCapability(.executeDOMAction))
        }
        XCTAssertThrowsError(try c.require(.backgroundPageExecution)) {      // отсутствует = unsupported
            XCTAssertEqual($0 as? BrowserGatewayError, .unsupportedCapability(.backgroundPageExecution))
        }
    }
    #if canImport(WebKit)
    func testWKAdapterDeclaresNothingAsVerified() {
        let c = WKBrowserAdapterInfo.capabilities
        XCTAssertEqual(c.level(for: .executeDOMAction), .unsupported)
        for cap in [BrowserCapability.navigate, .inspectDOM, .captureSnapshot, .backgroundPageExecution] {
            XCTAssertEqual(c.level(for: cap), .unverified, cap.rawValue)
        }
    }
    #endif
}
