import XCTest
@testable import IPAOSBrowserEngine

final class BrowserOriginTests: XCTestCase {
    private func origin(_ value: String) -> BrowserOrigin? {
        guard let url = URL(string: value) else {
            return nil
        }
        return BrowserOrigin(url: url)
    }

    func testSchemeHostCaseAndDefaultPortNormalize() {
        XCTAssertEqual(
            origin("HTTPS://EXAMPLE.COM:443/path"),
            origin("https://example.com/")
        )
        XCTAssertEqual(
            origin("HTTP://EXAMPLE.COM:80/"),
            origin("http://example.com/")
        )
    }

    func testIDNAndPunycodeNormalizeToSameHost() {
        XCTAssertEqual(
            origin("https://bücher.example/"),
            origin("https://xn--bcher-kva.example/")
        )
        XCTAssertEqual(
            origin("https://bücher.example/")?.host,
            "xn--bcher-kva.example"
        )
    }

    func testIPv6TextualFormsNormalize() {
        XCTAssertEqual(
            origin("https://[2001:0DB8:0:0::1]/"),
            origin("https://[2001:db8::1]:443/")
        )
        XCTAssertEqual(
            origin("https://[2001:db8::1]/")?.host,
            "2001:db8::1"
        )
    }

    func testIPv4IsCanonicalizedAndAmbiguousNumericFormsFailClosed() {
        XCTAssertEqual(
            origin("http://127.0.0.1/"),
            origin("http://127.0.0.1:80/")
        )
        XCTAssertNil(origin("https://127.1/"))
        XCTAssertNil(origin("https://0x7f.1/"))
        XCTAssertNil(origin("https://0177.0.0.1/"))
    }

    func testSchemeAndNonDefaultPortRemainDistinct() {
        XCTAssertNotEqual(
            origin("http://example.com/"),
            origin("https://example.com/")
        )
        XCTAssertNotEqual(
            origin("https://example.com/"),
            origin("https://example.com:8443/")
        )
    }

    func testPortZeroIsRepresentableAndOutOfRangePortIsRejected() {
        XCTAssertEqual(
            origin("https://example.com:0/")?.port,
            0
        )
        XCTAssertNil(origin("https://example.com:65536/"))
    }

    func testOpaqueAndUnsupportedSchemesHaveNoOrigin() {
        XCTAssertNil(origin("about:blank"))
        XCTAssertNil(origin("file:///tmp/a"))
        XCTAssertNil(origin("javascript:alert(1)"))
    }

    func testCodableRoundTripPreservesCanonicalOrigin() throws {
        let value = try XCTUnwrap(origin("https://bücher.example:443/path"))
        let data = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(BrowserOrigin.self, from: data), value)
    }

    func testCodableRejectsForgedNonHTTPOrNonCanonicalOrigin() {
        let invalid = [
            #"{"scheme":"file","host":"example.com","port":80}"#,
            #"{"scheme":"HTTPS","host":"EXAMPLE.COM","port":443}"#,
            #"{"scheme":"https","host":"example.com","port":65536}"#
        ]
        for json in invalid {
            XCTAssertThrowsError(
                try JSONDecoder().decode(BrowserOrigin.self, from: Data(json.utf8))
            )
        }
    }
}
