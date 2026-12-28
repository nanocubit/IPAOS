#if canImport(WebKit)
import XCTest
@testable import IPAOSBrowserEngine

@MainActor
final class ProcessRecoveryTests: XCTestCase {
    private func makeAdapter(timeout: Duration = .seconds(3)) throws -> WKBrowserAdapter {
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        return try WKBrowserAdapter(session: session, loadTimeout: timeout)
    }

    func testTerminationInvalidatesDocumentEpoch() throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        let previousEpoch = adapter.documentEpoch

        adapter.simulateProcessTerminationForTesting()

        XCTAssertEqual(adapter.state, .processTerminated)
        XCTAssertNotEqual(adapter.documentEpoch, previousEpoch)
        XCTAssertNil(adapter.currentContext)
    }

    func testTerminationIsIdempotent() throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        adapter.simulateProcessTerminationForTesting()
        let terminatedEpoch = adapter.documentEpoch

        adapter.simulateProcessTerminationForTesting()
        adapter.simulateProcessTerminationForTesting()

        XCTAssertEqual(adapter.state, .processTerminated)
        XCTAssertEqual(adapter.documentEpoch, terminatedEpoch)
    }

    func testNavigationCannotBypassRecovery() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        adapter.simulateProcessTerminationForTesting()

        do {
            try await adapter.loadHTMLString("<p>Forbidden</p>")
            XCTFail("Ordinary navigation must not bypass recovery")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .processTerminated)
        }
        XCTAssertEqual(adapter.state, .processTerminated)
    }

    func testReloadCannotBypassRecovery() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        try await adapter.loadHTMLString("<p>Initial</p>")
        adapter.simulateProcessTerminationForTesting()

        do {
            try await adapter.reload()
            XCTFail("Ordinary reload must not bypass recovery")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .processTerminated)
        }
        XCTAssertEqual(adapter.state, .processTerminated)
    }

    func testPendingNavigationFailsOnTermination() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        adapter.testSuppressFinish = true

        let registered = expectation(description: "Navigation registered")
        adapter.testHookLoadRegistered = { registered.fulfill() }
        let task = Task { try await adapter.loadHTMLString("<p>Pending</p>") }
        await fulfillment(of: [registered], timeout: 15)
        adapter.simulateProcessTerminationForTesting()

        do {
            try await task.value
            XCTFail("Pending navigation must fail after process termination")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .processTerminated)
        }
        XCTAssertEqual(adapter.state, .processTerminated)
    }

    func testOperationsAreRejectedDuringRecovery() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        try await adapter.loadHTMLString("<p>Before recovery</p>")
        adapter.simulateProcessTerminationForTesting()
        adapter.testSuppressFinish = true

        let registered = expectation(description: "Recovery navigation registered")
        adapter.testHookLoadRegistered = { registered.fulfill() }
        let recovery = Task { try await adapter.recoverByReloading(mode: .agent) }
        await fulfillment(of: [registered], timeout: 15)

        do {
            _ = try await adapter.takeSnapshot()
            XCTFail("Snapshots must be rejected during recovery")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .recoveryInProgress)
        }
        recovery.cancel()
        do {
            try await recovery.value
            XCTFail("Cancelled recovery must fail")
        } catch is CancellationError {
        }
        XCTAssertEqual(adapter.state, .processTerminated)
    }

    func testRecoverySucceedsAndReturnsToLive() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        try await adapter.loadHTMLString("<html><body><p>Before recovery</p></body></html>")
        adapter.simulateProcessTerminationForTesting()
        XCTAssertEqual(adapter.state, .processTerminated)

        try await adapter.recoverByReloading(mode: .agent)

        XCTAssertEqual(adapter.state, .live)
        _ = try await adapter.takeSnapshot()
        XCTAssertEqual(adapter.state, .live)
    }

    func testRecoveryTimeoutDoesNotReturnToLive() async throws {
        let adapter = try makeAdapter(timeout: .milliseconds(500))
        defer { adapter.close() }
        try await adapter.loadHTMLString("<p>Before</p>")
        adapter.simulateProcessTerminationForTesting()
        adapter.testSuppressFinish = true
        adapter.testSuppressNavigationFailures = true

        do {
            try await adapter.recoverByReloading(mode: .agent)
            XCTFail("Recovery must time out without didFinish")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .navigationTimedOut)
        }
        XCTAssertEqual(adapter.state, .processTerminated)
    }

    func testExpiredGrantPreventsRecovery() async throws {
        let clock = MutableClock()
        let grant = PersonalProfileGrant(
            taskID: "recovery-task",
            grantedAt: Date(timeIntervalSince1970: 0),
            expiresAt: Date(timeIntervalSince1970: 100))
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(
                profile: .personal(BrowserProfileID(), grant)),
            taskID: "recovery-task",
            clock: { clock.now })
        let adapter = try WKBrowserAdapter(
            session: session,
            clock: { clock.now })
        defer { adapter.close() }
        adapter.simulateProcessTerminationForTesting()
        clock.now = Date(timeIntervalSince1970: 200)

        do {
            try await adapter.recoverByReloading()
            XCTFail("Recovery must reject an expired grant")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .grantInvalid)
        }
        XCTAssertEqual(adapter.state, .grantInvalid)
    }

    func testCommitFollowedByTerminationDoesNotCompleteRecovery() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        try await adapter.loadHTMLString("<p>Before</p>")
        adapter.simulateProcessTerminationForTesting()
        adapter.testSuppressCommit = true

        let registered = expectation(description: "Recovery navigation registered")
        adapter.testHookLoadRegistered = { registered.fulfill() }
        let recovery = Task { try await adapter.recoverByReloading(mode: .user) }
        await fulfillment(of: [registered], timeout: 15)
        let navigation = try XCTUnwrap(adapter.activeNavigationForTesting)

        adapter.testSuppressCommit = false
        adapter.webView(adapter.webView, didCommit: navigation)
        adapter.simulateProcessTerminationForTesting()

        do {
            try await recovery.value
            XCTFail("Termination after commit must invalidate recovery")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .processTerminated)
        }
        XCTAssertEqual(adapter.state, .processTerminated)
    }

    func testRecoveryKeepsTheSameSessionDataStore() throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        let sessionID = adapter.session.sessionID

        adapter.simulateProcessTerminationForTesting()

        XCTAssertEqual(adapter.session.sessionID, sessionID)
        XCTAssertTrue(adapter.usesSessionDataStoreForTesting)
    }

    func testRecoveryAfterCloseFails() async throws {
        let adapter = try makeAdapter()
        adapter.simulateProcessTerminationForTesting()
        adapter.close()

        do {
            try await adapter.recoverByReloading()
            XCTFail("Closed adapter cannot recover")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .adapterClosed)
        }
        XCTAssertEqual(adapter.state, .closed)
    }
}
#endif
