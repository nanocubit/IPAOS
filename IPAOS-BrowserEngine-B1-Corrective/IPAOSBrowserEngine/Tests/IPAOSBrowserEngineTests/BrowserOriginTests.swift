import XCTest
@testable import IPAOSBrowserEngine

final class BrowserOriginTests: XCTestCase {
    func testSchemeAndHostnameAreNormalized() throws {
        let origin = try XCTUnwrap(BrowserOrigin(url: URL(string: "HTTPS://EXAMPLE.COM/path")!))
        XCTAssertEqual(origin.scheme, "https")
        XCTAssertEqual(origin.host, "example.com")
        XCTAssertEqual(origin.port, 443)
    }

    func testExplicitDefaultPortsMatchImplicitPorts() throws {
        let implicitHTTPS = try XCTUnwrap(BrowserOrigin(url: URL(string: "https://example.com")!))
        let explicitHTTPS = try XCTUnwrap(BrowserOrigin(url: URL(string: "https://example.com:443/path")!))
        let implicitHTTP = try XCTUnwrap(BrowserOrigin(url: URL(string: "http://example.com")!))
        let explicitHTTP = try XCTUnwrap(BrowserOrigin(url: URL(string: "http://example.com:80/path")!))

        XCTAssertEqual(implicitHTTPS, explicitHTTPS)
        XCTAssertEqual(implicitHTTP, explicitHTTP)
    }

    func testDifferentSchemesAreDifferentOrigins() throws {
        let http = try XCTUnwrap(BrowserOrigin(url: URL(string: "http://example.com")!))
        let https = try XCTUnwrap(BrowserOrigin(url: URL(string: "https://example.com")!))

        XCTAssertNotEqual(http, https)
    }

    func testNonDefaultPortsRemainDistinct() throws {
        let standard = try XCTUnwrap(BrowserOrigin(url: URL(string: "https://example.com")!))
        let alternate = try XCTUnwrap(BrowserOrigin(url: URL(string: "https://example.com:8443")!))

        XCTAssertNotEqual(standard, alternate)
        XCTAssertEqual(alternate.port, 8443)
    }

    func testAboutBlankHasNoWebOrigin() {
        XCTAssertNil(BrowserOrigin(url: URL(string: "about:blank")!))
    }

    func testUnsupportedAndInvalidOriginsAreRejected() {
        for rawURL in [
            "file:///tmp/file",
            "https:///missing-host",
            "https://example.com:99999"
        ] {
            XCTAssertNil(URL(string: rawURL).flatMap { BrowserOrigin(url: $0) })
        }
    }
}
