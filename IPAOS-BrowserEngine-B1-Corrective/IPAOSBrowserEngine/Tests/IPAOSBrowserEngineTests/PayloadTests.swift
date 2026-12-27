import XCTest
@testable import IPAOSBrowserEngine


enum PayloadContract {
    static let topKeys: Set<String> = ["documentNonce", "url", "title", "elements", "truncated",
        "candidateCount", "framesObserved", "shadowRootsVisited", "scanTruncated"]
    static let elementKeys: Set<String> = ["id", "role", "rawRole", "name", "text", "href", "inputType",
        "availability", "visibleByStyle", "editable", "inEditableRegion", "sensitive", "rect"]
    static let validNonce = "0123456789abcdef0123456789abcdef"
    static let probeKeys: Set<String> = ["status", "documentNonce", "availability", "isVisibleByStyle"]
    static let goodElement = #"{"id":"n1","role":"button","rawRole":"button","name":"Go","text":null,"href":null,"inputType":null,"availability":{"nativeDisabled":false,"ariaDisabled":false,"inert":false},"visibleByStyle":true,"editable":false,"inEditableRegion":false,"sensitive":false,"rect":{"x":0,"y":0,"width":10,"height":10}}"#
}

final class PayloadTests: XCTestCase {
    let good = PayloadContract.goodElement

    func payload(url: String = "https://e.com/", frames: Int = 0, nonce: String = PayloadContract.validNonce,
                 elements: String) -> Data {
        Data("""
        {"documentNonce":"\(nonce)","url":"\(url)","title":"T","elements":[\(elements)],"truncated":false,
         "candidateCount":1,"framesObserved":\(frames),"shadowRootsVisited":0,"scanTruncated":false}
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
    func testPageNonceMustBe32LowercaseHex() {
        for bad in ["", "abc", "0123456789ABCDEF0123456789ABCDEF", "0123456789abcdef0123456789abcdeg",
                    String(repeating: "a", count: 31), String(repeating: "a", count: 33)] {
            XCTAssertThrowsError(try snapshot(payload(nonce: bad, elements: good)), bad) {
                XCTAssertEqual($0 as? BrowserAdapterError, .invalidSnapshotPayload)
            }
        }
    }
    func testDuplicateIDsRejected() {
        XCTAssertThrowsError(try snapshot(payload(elements: good + "," + good))) {
            XCTAssertEqual($0 as? BrowserSnapshotError, .duplicateElementID)
        }
    }
    func testMalformedElementIDDropsElementAndCountsIt() throws {
        let bad = good.replacingOccurrences(of: #""id":"n1""#, with: #""id":"a b""#)
        let s = try snapshot(payload(elements: bad))
        XCTAssertEqual(s.elements.count, 0)
        XCTAssertEqual(s.limitations.elementsDroppedOnDecode, 1)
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
    func testOversizedPayloadRejectedBeforeDecoding() {
        let big = Data(repeating: 0x20, count: BrowserSnapshotPayload.maxPayloadBytes + 1)
        XCTAssertThrowsError(try BrowserSnapshotPayload.decode(big)) {
            XCTAssertEqual($0 as? BrowserAdapterError, .invalidSnapshotPayload)
        }
    }
    func testOverlongURLRejected() {
        let url = "https://e.com/" + String(repeating: "a", count: 2_100)
        XCTAssertThrowsError(try snapshot(payload(url: url, elements: good))) {
            XCTAssertEqual($0 as? BrowserAdapterError, .invalidSnapshotPayload)
        }
    }
    func testCounterRangesEnforced() {
        for bad in [-1, 50_001] {
            XCTAssertThrowsError(try snapshot(payload(frames: bad, elements: good)), "\(bad)") {
                XCTAssertEqual($0 as? BrowserAdapterError, .invalidSnapshotPayload)
            }
        }
        XCTAssertNoThrow(try snapshot(payload(frames: 50_000, elements: good)))
    }
    func testOutOfRangeRectDropsElementAndCountsIt() throws {
        let e = good.replacingOccurrences(of: #""x":0"#, with: #""x":1000000000000"#)
        let s = try snapshot(payload(elements: e))
        XCTAssertEqual(s.elements.count, 0)
        XCTAssertEqual(s.limitations.elementsDroppedOnDecode, 1)
    }
    func testOverlongRoleOrInputTypeDropsElement() throws {
        let longRole = good.replacingOccurrences(of: #""rawRole":"button""#,
                                                  with: #""rawRole":"\#(String(repeating: "r", count: 65))""#)
        let longType = good.replacingOccurrences(of: #""inputType":null"#,
                                                  with: #""inputType":"\#(String(repeating: "t", count: 33))""#)
        for e in [longRole, longType] {
            let s = try snapshot(payload(elements: e))
            XCTAssertEqual(s.elements.count, 0)
            XCTAssertEqual(s.limitations.elementsDroppedOnDecode, 1)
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
