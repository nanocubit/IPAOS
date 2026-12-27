import Foundation
import XCTest
import IPAOSBrowserEngine
@testable import iPAOS

final class BrowserAddressResolverTests: XCTestCase {
    private func searchURL(_ query: String) throws -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "search.example"
        components.path = "/search"
        components.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let url = components.url else {
            throw BrowserAddressResolverError.searchUnavailable
        }
        return url
    }

    func testDomainUsesHTTPS() throws {
        let url = try BrowserAddressResolver.resolve("example.com", searchURL: searchURL)
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "example.com")
    }

    func testDomainWithPort() throws {
        let url = try BrowserAddressResolver.resolve("example.com:8080", searchURL: searchURL)
        XCTAssertEqual(url.scheme, "https")
        XCTAssertEqual(url.host, "example.com")
        XCTAssertEqual(url.port, 8080)
    }

    func testSubdomainWithPortAndPath() throws {
        let url = try BrowserAddressResolver.resolve("api.example.com:8443/path", searchURL: searchURL)
        XCTAssertEqual(url.host, "api.example.com")
        XCTAssertEqual(url.port, 8443)
        XCTAssertEqual(url.path, "/path")
    }

    func testLocalhostWithPort() throws {
        let url = try BrowserAddressResolver.resolve("localhost:3000", searchURL: searchURL)
        XCTAssertEqual(url.host, "localhost")
        XCTAssertEqual(url.port, 3000)
    }

    func testIPv4AddressWithPort() throws {
        let url = try BrowserAddressResolver.resolve("127.0.0.1:8080", searchURL: searchURL)
        XCTAssertEqual(url.host, "127.0.0.1")
        XCTAssertEqual(url.port, 8080)
    }

    func testSearchOperatorIsSearchQuery() throws {
        let url = try BrowserAddressResolver.resolve("site:example.com cats", searchURL: searchURL)
        XCTAssertEqual(url.host, "search.example")
        XCTAssertEqual(
            URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first?.value,
            "site:example.com cats")
    }

    func testColonSearchQueryIsSearchQuery() throws {
        let url = try BrowserAddressResolver.resolve("swift: tutorial", searchURL: searchURL)
        XCTAssertEqual(url.host, "search.example")
    }

    func testExplicitJavaScriptSchemeIsRejected() {
        XCTAssertThrowsError(
            try BrowserAddressResolver.resolve("javascript:alert(1)", searchURL: searchURL))
    }

    func testFileSchemeIsRejected() {
        XCTAssertThrowsError(
            try BrowserAddressResolver.resolve("file:///etc/passwd", searchURL: searchURL))
    }

    func testSearchProviderCannotReturnBlockedURL() {
        XCTAssertThrowsError(
            try BrowserAddressResolver.resolve("cats", searchURL: { _ in
                URL(string: "javascript:alert(1)")!
            }))
    }

    func testInternationalizedDomain() throws {
        let url = try BrowserAddressResolver.resolve("пример.рф", searchURL: searchURL)
        XCTAssertEqual(url.scheme, "https")
        XCTAssertNotNil(url.host)
    }

    func testOutOfRangePortIsRejected() {
        XCTAssertThrowsError(
            try BrowserAddressResolver.resolve("example.com:65536", searchURL: searchURL))
    }
}
