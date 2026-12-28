import XCTest
@testable import IPAOSBrowserEngine

final class NavigationPolicyTests: XCTestCase {
    func testAllowsHTTP() {
        XCTAssertEqual(
            BrowserNavigationPolicy.evaluateAction(url: URL(string: "http://example.com")),
            .allow)
    }

    func testAllowsHTTPS() {
        XCTAssertEqual(
            BrowserNavigationPolicy.evaluateAction(url: URL(string: "https://example.com/path")),
            .allow)
    }

    func testAllowsAboutBlank() {
        XCTAssertEqual(
            BrowserNavigationPolicy.evaluateAction(url: URL(string: "about:blank")),
            .allow)
    }

    func testRejectsMissingURL() {
        XCTAssertEqual(BrowserNavigationPolicy.evaluateAction(url: nil), .cancel(.missingURL))
    }

    func testRejectsUnsupportedActionSchemes() {
        for rawURL in [
            "file:///etc/passwd",
            "javascript:alert(1)",
            "data:text/html,test",
            "blob:https://example.com/id",
            "tel:+15551234567"
        ] {
            XCTAssertEqual(
                BrowserNavigationPolicy.evaluateAction(url: URL(string: rawURL)),
                .cancel(.unsupportedURL),
                "Expected \(rawURL) to be rejected")
        }
    }

    func testAllowsValidResponseWithSupportedMIMEType() {
        XCTAssertEqual(
            BrowserNavigationPolicy.evaluateResponse(
                url: URL(string: "https://example.com"),
                canShowMIMEType: true),
            .allow)
    }

    func testRejectsResponseWithUnsupportedMIMEType() {
        XCTAssertEqual(
            BrowserNavigationPolicy.evaluateResponse(
                url: URL(string: "https://example.com/file.bin"),
                canShowMIMEType: false),
            .cancel(.unsupportedMIMEType))
    }

    func testRejectsResponseWithUnsupportedScheme() {
        XCTAssertEqual(
            BrowserNavigationPolicy.evaluateResponse(
                url: URL(string: "file:///tmp/document"),
                canShowMIMEType: true),
            .cancel(.unsupportedURL))
    }

    func testRejectsMissingResponseURL() {
        XCTAssertEqual(
            BrowserNavigationPolicy.evaluateResponse(url: nil, canShowMIMEType: true),
            .cancel(.missingURL))
    }

    func testUnsupportedURLTakesPrecedenceOverMIMEType() {
        XCTAssertEqual(
            BrowserNavigationPolicy.evaluateResponse(
                url: URL(string: "file:///tmp/document"),
                canShowMIMEType: false),
            .cancel(.unsupportedURL))
    }
}
