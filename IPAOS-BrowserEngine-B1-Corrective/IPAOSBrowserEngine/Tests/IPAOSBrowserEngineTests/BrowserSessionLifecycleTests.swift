import Foundation
import XCTest
import WebKit
@testable import IPAOSBrowserEngine

final class BrowserSessionLifecycleTests: XCTestCase {
    @MainActor
    func testTabsInSameSessionShareWebsiteDataStore() throws {
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        let first = try WKBrowserAdapter(session: session)
        let second = try WKBrowserAdapter(session: session)

        XCTAssertTrue(first.webView.configuration.websiteDataStore === session.websiteDataStore)
        XCTAssertTrue(second.webView.configuration.websiteDataStore === session.websiteDataStore)
        XCTAssertTrue(first.webView.configuration.websiteDataStore === second.webView.configuration.websiteDataStore)
        first.close()
        second.close()
    }

    @MainActor
    func testIndependentSessionsHaveDifferentStores() throws {
        let firstSession = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        let secondSession = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        XCTAssertFalse(firstSession.websiteDataStore === secondSession.websiteDataStore)

        let firstAdapter = try WKBrowserAdapter(session: firstSession)
        let secondAdapter = try WKBrowserAdapter(session: secondSession)
        XCTAssertFalse(
            firstAdapter.webView.configuration.websiteDataStore
                === secondAdapter.webView.configuration.websiteDataStore)
        firstAdapter.close()
        secondAdapter.close()
    }

    @MainActor
    func testCloseIsIdempotent() throws {
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        let adapter = try WKBrowserAdapter(session: session)
        adapter.close()
        adapter.close()

        XCTAssertEqual(adapter.state, .closed)
        XCTAssertNil(adapter.webView.navigationDelegate)
        XCTAssertNil(adapter.webView.uiDelegate)
    }

    @MainActor
    func testNavigationAfterCloseIsRejected() async throws {
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        let adapter = try WKBrowserAdapter(session: session)
        adapter.close()

        do {
            try await adapter.navigate(
                to: URL(string: "https://example.com")!,
                mode: .user)
            XCTFail("Navigation after close must fail.")
        } catch let error as BrowserAdapterError {
            XCTAssertEqual(error, .adapterClosed)
        }
    }

    @MainActor
    func testCancelNavigationCompletesPendingOperation() async throws {
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        let adapter = try WKBrowserAdapter(session: session)
        adapter.testSuppressFinish = true
        let registered = expectation(description: "Navigation registered")
        adapter.testHookLoadRegistered = { registered.fulfill() }
        let navigationTask = Task { @MainActor in
            try await adapter.loadHTMLString(
                "<!doctype html><html><body><h1>Cancellation test</h1></body></html>",
                mode: .agent)
        }
        await fulfillment(of: [registered], timeout: 15)
        adapter.cancelNavigation()

        do {
            try await navigationTask.value
            XCTFail("Cancelled navigation must not succeed.")
        } catch is CancellationError {
        } catch {
            XCTFail("Unexpected navigation error: \(error)")
        }
        adapter.close()
    }

    @MainActor
    func testCloseCompletesPendingOperation() async throws {
        let session = try BrowserSession(
            configuration: BrowserSessionConfiguration(profile: .ephemeral))
        let adapter = try WKBrowserAdapter(session: session)
        adapter.testSuppressFinish = true
        let registered = expectation(description: "Navigation registered")
        adapter.testHookLoadRegistered = { registered.fulfill() }
        let navigationTask = Task { @MainActor in
            try await adapter.loadHTMLString("<p>Closing tab</p>", mode: .agent)
        }
        await fulfillment(of: [registered], timeout: 15)
        adapter.close()

        do {
            try await navigationTask.value
            XCTFail("Closing the adapter must fail its pending operation.")
        } catch let error as BrowserAdapterError {
            XCTAssertEqual(error, .adapterClosed)
        }
    }
}
