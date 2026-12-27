import XCTest
@testable import IPAOSBrowserEngine


final class ModelInvariantTests: XCTestCase {
    func el(_ id: String = "n1", href: String? = nil, name: String = "X") -> BrowserElement {
        BrowserElement(id: ElementLocalID(rawValue: id), role: .link, accessibleName: name, href: href,
                       isEnabled: true, isVisibleByStyle: true, isEditable: false)
    }
    func snap(_ e: [BrowserElement], url: String = "https://e.com", nonce: String = "n") throws -> BrowserSnapshot {
        try BrowserSnapshot(tabID: BrowserTabID(), documentEpoch: DocumentEpoch(rawValue: 1),
                            documentNonce: DocumentNonce(rawValue: nonce), url: URL(string: url)!,
                            title: "", elements: e, truncated: false)
    }
    func roundTripWithReplace(_ s: BrowserSnapshot, _ old: String, _ new: String) throws -> BrowserSnapshot {
        let text = String(decoding: try JSONEncoder().encode(s), as: UTF8.self).replacingOccurrences(of: old, with: new)
        return try JSONDecoder().decode(BrowserSnapshot.self, from: Data(text.utf8))
    }
    func roundTripWithURL(_ s: BrowserSnapshot, _ url: String) throws -> BrowserSnapshot {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(s)) as? [String: Any])
        _ = try XCTUnwrap(object["url"] as? String)
        object["url"] = url
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(BrowserSnapshot.self, from: data)
    }

    func testSnapshotRoundTrip() throws {
        let s = try snap([el("n1"), el("n2")])
        let back = try JSONDecoder().decode(BrowserSnapshot.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back.elements, s.elements)
        XCTAssertEqual(back.documentNonce, s.documentNonce)
    }

    func testReferenceRequiresFullElementEquality() throws {
        let s = try snap([el("n1", href: "https://a")])
        XCTAssertNoThrow(try s.reference(to: el("n1", href: "https://a")))
        XCTAssertThrowsError(try s.reference(to: el("n1", href: "https://evil"))) {
            XCTAssertEqual($0 as? BrowserSnapshotError, .elementNotInSnapshot)
        }
        XCTAssertThrowsError(try s.reference(to: el("n1", href: "https://a", name: "Other")))
    }

    func testIsEnabledIsDerivedFromAvailabilityOnly() throws {
        for (native, aria, inert) in [(true, false, false), (false, true, false), (false, false, true)] {
            let e = BrowserElement(id: ElementLocalID(rawValue: "n1"), role: .button, accessibleName: "B",
                availability: .init(nativeDisabled: native, ariaDisabled: aria, inert: inert),
                isVisibleByStyle: true, isEditable: false)
            XCTAssertFalse(e.isEnabled)
            XCTAssertFalse(String(decoding: try JSONEncoder().encode(e), as: UTF8.self).contains("isEnabled"))
        }
        let on = BrowserElement(id: ElementLocalID(rawValue: "n1"), role: .button, accessibleName: "B",
            availability: .init(nativeDisabled: false, ariaDisabled: false, inert: false),
            isVisibleByStyle: true, isEditable: false)
        XCTAssertTrue(on.isEnabled)
    }

    func testConvenienceInitMapsIsEnabled() {
        let e = BrowserElement(id: ElementLocalID(rawValue: "n1"), role: .button, accessibleName: "B",
                               isEnabled: false, isVisibleByStyle: true, isEditable: false)
        XCTAssertFalse(e.isEnabled)
        XCTAssertTrue(e.availability.nativeDisabled)
    }

    func testMalformedElementIDsRejectedOnInitAndDecode() throws {
        for bad in ["", "a b", String(repeating: "x", count: 65), "n1\"x"] {
            XCTAssertThrowsError(try snap([el(bad)]), bad) {
                XCTAssertEqual($0 as? BrowserSnapshotError, .invalidElementID)
            }
        }
        let s = try snap([el("n1")])
        XCTAssertThrowsError(try roundTripWithReplace(s, "\"n1\"", "\"a b\""))
    }

    func testDuplicateIDsRejectedOnInitAndDecode() throws {
        XCTAssertThrowsError(try snap([el("n1"), el("n1")])) {
            XCTAssertEqual($0 as? BrowserSnapshotError, .duplicateElementID)
        }
        let s = try snap([el("n1"), el("n2")])
        XCTAssertThrowsError(try roundTripWithReplace(s, "\"n2\"", "\"n1\""))
    }

    func testInvalidURLAndEmptyNonceRejectedOnInitAndDecode() throws {
        XCTAssertThrowsError(try snap([el()], url: "javascript:alert(1)")) {
            XCTAssertEqual($0 as? BrowserSnapshotError, .invalidURL)
        }
        XCTAssertThrowsError(try snap([el()], nonce: "")) {
            XCTAssertEqual($0 as? BrowserSnapshotError, .emptyNonce)
        }
        let s = try snap([el()])
        XCTAssertThrowsError(try roundTripWithURL(s, "javascript:alert(1)"))
        XCTAssertThrowsError(try roundTripWithReplace(s, "\"documentNonce\":\"n\"", "\"documentNonce\":\"\""))
    }

    func testMalformedNonceRejectedOnInitAndDecode() throws {
        for bad in ["a b", "n\"", String(repeating: "x", count: 65), "п"] {
            XCTAssertThrowsError(try snap([el()], nonce: bad), bad) {
                XCTAssertEqual($0 as? BrowserSnapshotError, .invalidNonce)
            }
        }
        let s = try snap([el()])
        XCTAssertThrowsError(try roundTripWithReplace(s, "\"documentNonce\":\"n\"", "\"documentNonce\":\"a b\""))
    }

    func testReferenceCarriesNonceAndFrame() throws {
        let s = try snap([el()])
        let r = try s.reference(to: s.elements[0])
        XCTAssertEqual(r.documentNonce, s.documentNonce)
        XCTAssertEqual(r.frameID, .main)
        XCTAssertEqual(r.snapshotID, s.id)
    }
}
