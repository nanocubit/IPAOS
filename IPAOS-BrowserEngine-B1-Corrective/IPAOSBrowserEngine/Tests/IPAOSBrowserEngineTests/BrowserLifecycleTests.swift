#if canImport(WebKit)
import XCTest
@testable import IPAOSBrowserEngine

@MainActor
final class BrowserLifecycleTests: XCTestCase {
    private func makeAdapter(timeout: Duration = .seconds(15)) throws -> WKBrowserAdapter {
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        return try WKBrowserAdapter(session: session, loadTimeout: timeout)
    }

    func testNewNavigationSupersedesPreviousNavigation() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        adapter.testSuppressFinish = true

        let firstRegistered = expectation(description: "Первая загрузка зарегистрирована")
        let secondRegistered = expectation(description: "Вторая загрузка зарегистрирована")
        var registrationCount = 0
        adapter.testHookLoadRegistered = {
            registrationCount += 1
            if registrationCount == 1 {
                firstRegistered.fulfill()
            } else if registrationCount == 2 {
                secondRegistered.fulfill()
            }
        }

        let first = Task { try await adapter.loadHTMLString("<p>First</p>") }
        await fulfillment(of: [firstRegistered], timeout: 15)
        adapter.testSuppressFinish = false
        let second = Task { try await adapter.loadHTMLString("<button>Second</button>") }
        await fulfillment(of: [secondRegistered], timeout: 15)

        do {
            try await first.value
            XCTFail("Первая навигация должна быть вытеснена")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .navigationSuperseded)
        }
        try await second.value
        let snapshot = try await adapter.takeSnapshot()
        XCTAssertTrue(snapshot.elements.contains { $0.accessibleName == "Second" })
    }

    func testCancelNavigationAllowsNextNavigation() async throws {
        let adapter = try makeAdapter()
        defer { adapter.close() }
        adapter.testSuppressFinish = true

        let registered = expectation(description: "Загрузка зарегистрирована")
        adapter.testHookLoadRegistered = { registered.fulfill() }
        let first = Task { try await adapter.loadHTMLString("<p>First</p>") }
        await fulfillment(of: [registered], timeout: 15)
        adapter.cancelNavigation()

        do {
            try await first.value
            XCTFail("Загрузка должна быть отменена")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }

        adapter.testSuppressFinish = false
        adapter.testHookLoadRegistered = nil
        try await adapter.loadHTMLString("<button>Next</button>")
        let snapshot = try await adapter.takeSnapshot()
        XCTAssertTrue(snapshot.elements.contains { $0.accessibleName == "Next" })
    }

    func testCloseIsIdempotent() throws {
        let adapter = try makeAdapter()
        adapter.close()
        adapter.close()
        adapter.close()

        XCTAssertEqual(adapter.state, .closed)
        XCTAssertNil(adapter.webView.navigationDelegate)
        XCTAssertNil(adapter.webView.uiDelegate)
    }

    func testNavigationAfterCloseFails() async throws {
        let adapter = try makeAdapter()
        adapter.close()

        do {
            try await adapter.loadHTMLString("<p>Forbidden</p>")
            XCTFail("Закрытый адаптер не должен принимать загрузки")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .adapterClosed)
        }
    }

    func testSnapshotAfterCloseFails() async throws {
        let adapter = try makeAdapter()
        adapter.close()

        do {
            _ = try await adapter.takeSnapshot()
            XCTFail("Закрытый адаптер не должен создавать снимки")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .adapterClosed)
        }
    }

    func testRecoveryAfterCloseFails() async throws {
        let adapter = try makeAdapter()
        adapter.close()

        do {
            try await adapter.recoverByReloading()
            XCTFail("Закрытый адаптер не должен восстанавливаться")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .adapterClosed)
        }
    }

    func testCloseTerminatesPendingNavigation() async throws {
        let adapter = try makeAdapter()
        adapter.testSuppressFinish = true

        let registered = expectation(description: "Загрузка зарегистрирована")
        adapter.testHookLoadRegistered = { registered.fulfill() }
        let task = Task { try await adapter.loadHTMLString("<p>Pending</p>") }
        await fulfillment(of: [registered], timeout: 15)
        adapter.close()

        do {
            try await task.value
            XCTFail("Закрытие должно завершить загрузку")
        } catch {
            XCTAssertEqual(error as? BrowserAdapterError, .adapterClosed)
        }
        XCTAssertEqual(adapter.state, .closed)
        XCTAssertEqual(adapter.retiredNavigationCountForTesting, 0)
    }
}
#endif
