import XCTest
@testable import IPAOSBrowserEngine


enum PayloadContract {
    static let topKeys: Set<String> = ["documentNonce", "url", "title", "elements", "truncated",
        "candidateCount", "framesObserved", "shadowRootsVisited", "scanTruncated"]
    static let elementKeys: Set<String> = ["id", "role", "rawRole", "name", "text", "href", "inputType",
        "availability", "visibleByStyle", "editable", "inEditableRegion", "sensitive", "rect"]
    static let probeKeys: Set<String> = ["status", "documentNonce", "availability", "isVisibleByStyle"]
    static let goodElement = #"{"id":"n1","role":"button","rawRole":"button","name":"Go","text":null,"href":null,"inputType":null,"availability":{"nativeDisabled":false,"ariaDisabled":false,"inert":false},"visibleByStyle":true,"editable":false,"inEditableRegion":false,"sensitive":false,"rect":{"x":0,"y":0,"width":10,"height":10}}"#
}

final class PayloadTests: XCTestCase {
    let good = PayloadContract.goodElement

    func payload(url: String = "https://e.com/", nonce: String = "abc", elements: String) -> Data {
        Data("""
        {"documentNonce":"\(nonce)","url":"\(url)","title":"T","elements":[\(elements)],"truncated":false,
         "candidateCount":1,"framesObserved":0,"shadowRootsVisited":0,"scanTruncated":false}
        """.utf8)
    }
    func snapshot(_ d: Data) throws -> BrowserSnapshot {
        try BrowserSnapshotPayload.decode(d)
            .makeSnapshot(id: SnapshotID(), tabID: BrowserTabID(), documentEpoch: DocumentEpoch(rawValue: 1))
    }

    func testGoodPayload() throws {
        let s = try snapshot(payload(elements: good))
        XCTAssertEqual(s.elements.count, 1)
        XCTAssertEqual(s.elements[0].isEnabled, true)
        XCTAssertEqual(s.limitations.elementsDroppedOnDecode, 0)
    }
    func testAvailabilityMapsToIsEnabled() throws {
        let off = good.replacingOccurrences(of: #""inert":false"#, with: #""inert":true"#)
        XCTAssertEqual(try snapshot(payload(elements: off)).elements[0].isEnabled, false)
    }
    func testMalformedElementIsCounted() throws {
        let s = try snapshot(payload(elements: good + "," + #"{"id":5}"#))
        XCTAssertEqual(s.elements.count, 1)
        XCTAssertEqual(s.limitations.elementsDroppedOnDecode, 1)
    }
    func testElementWithoutAvailabilityIsDroppedAndCounted() throws {
        let broken = good.replacingOccurrences(
            of: #""availability":{"nativeDisabled":false,"ariaDisabled":false,"inert":false},"#, with: "")
        let s = try snapshot(payload(elements: broken))
        XCTAssertEqual(s.elements.count, 0)
        XCTAssertEqual(s.limitations.elementsDroppedOnDecode, 1)
    }
    func testBadURLsRejected() {
        for u in ["/relative", "javascript:alert(1)", "file:///etc/passwd", "data:text/html,x", ""] {
            XCTAssertThrowsError(try snapshot(payload(url: u, elements: good)), u)
        }
    }
    func testEmptyNonceRejected() {
        XCTAssertThrowsError(try snapshot(payload(nonce: "", elements: good))) {
            XCTAssertEqual($0 as? BrowserSnapshotError, .emptyNonce)
        }
    }
    func testDuplicateIDsRejected() {
        XCTAssertThrowsError(try snapshot(payload(elements: good + "," + good))) {
            XCTAssertEqual($0 as? BrowserSnapshotError, .duplicateElementID)
        }
    }
    func testMalformedElementIDRejected() {
        let bad = good.replacingOccurrences(of: #""id":"n1""#, with: #""id":"a b""#)
        XCTAssertThrowsError(try snapshot(payload(elements: bad))) {
            XCTAssertEqual($0 as? BrowserSnapshotError, .invalidElementID)
        }
    }
    func testTooManyElementsRejected() {
        let many = (1...1501).map { good.replacingOccurrences(of: #""id":"n1""#, with: #""id":"n\#($0)""#) }
            .joined(separator: ",")
        XCTAssertThrowsError(try snapshot(payload(elements: many))) {
            XCTAssertEqual($0 as? BrowserAdapterError, .invalidSnapshotPayload)
        }
    }
    func testLongNameAndHrefAreBounded() throws {
        let longName = String(repeating: "x", count: 600)
        let longHref = "https://e.com/" + String(repeating: "a", count: 2_100)
        let e = good.replacingOccurrences(of: #""name":"Go""#, with: #""name":"\#(longName)""#)
            .replacingOccurrences(of: #""href":null"#, with: #""href":"\#(longHref)""#)
        let s = try snapshot(payload(elements: e))
        XCTAssertEqual(s.elements[0].accessibleName.count, 500)
        XCTAssertNil(s.elements[0].href)
    }
    func testGarbagePayloadRejected() {
        XCTAssertThrowsError(try BrowserSnapshotPayload.decode(Data("not json".utf8))) {
            XCTAssertEqual($0 as? BrowserAdapterError, .invalidSnapshotPayload)
        }
    }
    func testProbeContractDecodes() throws {
        let json = #"{"status":"connected","documentNonce":"abc","availability":{"nativeDisabled":false,"ariaDisabled":true,"inert":false},"isVisibleByStyle":true}"#
        let p = try JSONDecoder().decode(LiveElementProbe.self, from: Data(json.utf8))
        XCTAssertEqual(p.isEnabled, false)
        let missing = #"{"status":"detached","documentNonce":"abc","availability":null,"isVisibleByStyle":null}"#
        XCTAssertNil(try JSONDecoder().decode(LiveElementProbe.self, from: Data(missing.utf8)).isEnabled)
    }
}

// Грубая статическая защита: скрипт снимка не должен содержать действий, сети и чтения значений полей.
// Это не доказательство безопасности, только быстрый барьер от случайного добавления.
final class ScriptStaticTests: XCTestCase {
    func testScriptContainsNoActionsNetworkOrFieldValueReads() {
        let s = DOMSnapshotScript.installer
        for banned in ["eval(", "new Function", ".click(", "dispatchEvent", "fetch(", "XMLHttpRequest",
                       "sendBeacon", ".submit(", ".focus(", "innerHTML", "document.write", "postMessage",
                       "window.open", "location =", ".value"] {
            XCTAssertFalse(s.contains(banned), banned)
        }
    }
    func testScriptEmitsContractKeys() {
        let s = DOMSnapshotScript.installer
        for key in PayloadContract.topKeys.union(PayloadContract.elementKeys).union(PayloadContract.probeKeys) {
            XCTAssertTrue(s.contains(key), key)
        }
    }
}
