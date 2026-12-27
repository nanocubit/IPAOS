import XCTest
@testable import IPAOSBrowserEngine


final class IdentityTests: XCTestCase {
    private func json<T: Encodable>(_ v: T) throws -> String {
        String(decoding: try JSONEncoder().encode(v), as: UTF8.self)
    }

    func testGoldenEncodingIsBareValue() throws {
        let u = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        XCTAssertEqual(try json(BrowserProfileID(rawValue: u)), "\"00000000-0000-0000-0000-000000000001\"")
        XCTAssertEqual(try json(BrowserSessionID(rawValue: u)), "\"00000000-0000-0000-0000-000000000001\"")
        XCTAssertEqual(try json(BrowserTabID(rawValue: u)), "\"00000000-0000-0000-0000-000000000001\"")
        XCTAssertEqual(try json(SnapshotID(rawValue: u)), "\"00000000-0000-0000-0000-000000000001\"")
        XCTAssertEqual(try json(DocumentEpoch(rawValue: 7)), "7")
        XCTAssertEqual(try json(DocumentNonce(rawValue: "ab")), "\"ab\"")
        XCTAssertEqual(try json(ElementLocalID(rawValue: "n1")), "\"n1\"")
        XCTAssertEqual(try json(FrameID.main), "\"main\"")
    }

    func testRoundTrips() throws {
        let epoch = DocumentEpoch(rawValue: 42)
        XCTAssertEqual(try JSONDecoder().decode(DocumentEpoch.self, from: JSONEncoder().encode(epoch)), epoch)
        let tab = BrowserTabID()
        XCTAssertEqual(try JSONDecoder().decode(BrowserTabID.self, from: JSONEncoder().encode(tab)), tab)
    }

    func testEpochSuccessorAndOverflow() {
        XCTAssertEqual(DocumentEpoch(rawValue: 9).successor()?.rawValue, 10)
        XCTAssertEqual(DocumentEpoch(rawValue: UInt64.max - 1).successor()?.rawValue, UInt64.max)
        XCTAssertNil(DocumentEpoch(rawValue: UInt64.max).successor())
    }

    func testElementIDFormat() {
        for good in ["n1", "A-b_9", String(repeating: "x", count: 64)] {
            XCTAssertTrue(ElementLocalID.isWellFormed(good), good)
        }
        for bad in ["", "a b", "n1\"", "п1", "n.1", String(repeating: "x", count: 65)] {
            XCTAssertFalse(ElementLocalID.isWellFormed(bad), bad)
        }
    }

    func testUnknownRoleDecodesToUnknown() throws {
        let r = try JSONDecoder().decode(BrowserElementRole.self, from: Data("\"treegrid\"".utf8))
        XCTAssertEqual(r, .unknown)
        XCTAssertEqual(try JSONDecoder().decode(BrowserElementRole.self, from: Data("\"button\"".utf8)), .button)
    }

    func testURLPolicy() {
        XCTAssertTrue(BrowserURLPolicy.isAllowed(URL(string: "https://example.com/a")))
        XCTAssertTrue(BrowserURLPolicy.isAllowed(URL(string: "http://example.com")))
        XCTAssertTrue(BrowserURLPolicy.isAllowed(URL(string: "about:blank")))
        for bad in ["javascript:alert(1)", "file:///etc/passwd", "tel:123", "itms-apps://x",
                    "https:///nohost", "data:text/html,x", "blob:https://e.com/x", "about:srcdoc", "/relative"] {
            XCTAssertFalse(BrowserURLPolicy.isAllowed(URL(string: bad)), bad)
        }
        XCTAssertFalse(BrowserURLPolicy.isAllowed(nil))
    }
}
