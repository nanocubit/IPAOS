#if canImport(WebKit)
import XCTest
@testable import IPAOSBrowserEngine

@MainActor
final class NavigationCompletionTests: XCTestCase {
    private func makeAdapter(timeout: Duration = .seconds(10)) throws -> WKBrowserAdapter {
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        return try WKBrowserAdapter(session: session, loadTimeout: timeout)
    }

    func testUserNavigationCompletesAtCommitWithoutWaitingForFinish() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        adapter.testSuppressCommit = true
        adapter.testSuppressFinish = true
        adapter.testSuppressNavigationFailures = true

        let registered = expectation(description: "Navigation registered")
        adapter.testHookLoadRegistered = { registered.fulfill() }
        let navigationTask = Task {
            try await adapter.loadHTMLString(
                "<button>User navigation</button>",
                mode: .user)
        }
        await fulfillment(of: [registered], timeout: 15)
        let navigation = try XCTUnwrap(adapter.activeNavigationForTesting)

        adapter.testSuppressCommit = false
        adapter.webView(adapter.webView, didCommit: navigation)
        try await navigationTask.value

        XCTAssertEqual(adapter.state, .live)
    }

    func testUserNavigationTimesOutWhenCommitNeverArrives() async throws {
        let adapter = try makeAdapter(timeout: .milliseconds(500))
        defer { adapter.close() }
        adapter.testSuppressCommit = true

        do {
            try await adapter.loadHTMLString(
                "<button>User navigation</button>",
                mode: .user)
            XCTFail("User navigation must time out if didCommit never arrives")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .navigationTimedOut)
        }
    }

    func testFailureAfterUserCommitDoesNotChangeCompletedOperation() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        adapter.testSuppressCommit = true
        adapter.testSuppressFinish = true

        let registered = expectation(description: "Navigation registered")
        adapter.testHookLoadRegistered = { registered.fulfill() }
        let navigationTask = Task {
            try await adapter.loadHTMLString("<p>User navigation</p>", mode: .user)
        }
        await fulfillment(of: [registered], timeout: 15)
        let navigation = try XCTUnwrap(adapter.activeNavigationForTesting)

        adapter.testSuppressCommit = false
        adapter.webView(adapter.webView, didCommit: navigation)
        try await navigationTask.value
        XCTAssertTrue(adapter.activeNavigationForTesting === navigation)
        adapter.webView(
            adapter.webView,
            didFail: navigation,
            withError: NSError(domain: "NavigationCompletionTests", code: 1))

        XCTAssertEqual(adapter.state, .live)
        XCTAssertNil(adapter.activeNavigationForTesting)
    }

    func testAgentNavigationWaitsForFinish() async throws {
        let adapter = try makeAdapter(timeout: .milliseconds(500))
        defer { adapter.close() }
        adapter.testSuppressFinish = true

        do {
            try await adapter.loadHTMLString(
                "<button>Agent navigation</button>",
                mode: .agent)
            XCTFail("Agent navigation must not complete at didCommit")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .navigationTimedOut)
        }
    }

    func testAgentNavigationCanBeSupersededByUserNavigation() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        adapter.testSuppressFinish = true

        let firstRegistered = expectation(description: "Agent navigation registered")
        let secondRegistered = expectation(description: "User navigation registered")
        var registrationCount = 0
        adapter.testHookLoadRegistered = {
            registrationCount += 1
            if registrationCount == 1 {
                firstRegistered.fulfill()
            } else if registrationCount == 2 {
                secondRegistered.fulfill()
            }
        }

        let first = Task {
            try await adapter.loadHTMLString("<p>Agent</p>", mode: .agent)
        }
        await fulfillment(of: [firstRegistered], timeout: 15)
        let second = Task {
            try await adapter.loadHTMLString("<button>User</button>", mode: .user)
        }
        await fulfillment(of: [secondRegistered], timeout: 15)

        do {
            try await first.value
            XCTFail("The previous agent navigation must be superseded")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .navigationSuperseded)
        }

        try await second.value
        XCTAssertEqual(adapter.state, .live)
    }

    func testRecoveryUsesRequestedCompletionMode() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        try await adapter.loadHTMLString("<button>Initial</button>")
        adapter.simulateProcessTerminationForTesting()
        XCTAssertEqual(adapter.state, .processTerminated)

        try await adapter.recoverByReloading(mode: .user)

        XCTAssertEqual(adapter.state, .live)
    }
}
#endif
