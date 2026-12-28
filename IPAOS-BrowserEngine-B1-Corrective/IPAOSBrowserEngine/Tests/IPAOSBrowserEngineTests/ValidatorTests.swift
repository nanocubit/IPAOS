import XCTest
@testable import IPAOSBrowserEngine


final class ValidatorTests: XCTestCase {
    let nonce = DocumentNonce(rawValue: "nonce-a")
    let epoch = DocumentEpoch(rawValue: 4)
    let now = Date(timeIntervalSince1970: 1_000)

    struct Fixture { let tab: BrowserTabID; let snapshot: BrowserSnapshot; let context: BrowserTabContext }

    func element(_ id: String = "n1", role: BrowserElementRole = .button, enabled: Bool = true,
                 visible: Bool = true, editable: Bool = false, region: Bool = false,
                 sensitive: Bool = false) -> BrowserElement {
        BrowserElement(id: ElementLocalID(rawValue: id), role: role, accessibleName: "X",
                       isEnabled: enabled, isVisibleByStyle: visible, isEditable: editable,
                       isInEditableRegion: region, isSensitive: sensitive)
    }
    func element(_ id: String, availability: BrowserElementAvailability) -> BrowserElement {
        BrowserElement(id: ElementLocalID(rawValue: id), role: .button, accessibleName: "X",
                       availability: availability, isVisibleByStyle: true, isEditable: false)
    }

    func snapshot(_ e: [BrowserElement], id: SnapshotID = SnapshotID(), tab: BrowserTabID,
                  epoch: DocumentEpoch? = nil, nonce: DocumentNonce? = nil,
                  capturedAt: Date? = nil, url: URL = URL(string: "https://e.com")!) -> BrowserSnapshot {
        try! BrowserSnapshot(id: id, tabID: tab, documentEpoch: epoch ?? self.epoch,
                             documentNonce: nonce ?? self.nonce, url: url,
                             capturedAt: capturedAt ?? now, title: "", elements: e, truncated: false)
    }
    func fixture(_ e: [BrowserElement]) -> Fixture {
        let tab = BrowserTabID()
        let page = snapshot(e, tab: tab)
        return Fixture(
            tab: tab,
            snapshot: page,
            context: BrowserTabContext(
                tabID: tab,
                documentEpoch: epoch,
                documentNonce: nonce,
                origin: page.origin))
    }
    func ref(_ f: Fixture, _ e: BrowserElement, tab: BrowserTabID? = nil, epoch: DocumentEpoch? = nil,
             nonce: DocumentNonce? = nil, snapshotID: SnapshotID? = nil,
             frameID: FrameID = .main, origin: BrowserOrigin? = nil) -> BrowserElementReference {
        BrowserElementReference(tabID: tab ?? f.tab, documentEpoch: epoch ?? self.epoch,
                                documentNonce: nonce ?? self.nonce, snapshotID: snapshotID ?? f.snapshot.id,
                                frameID: frameID, origin: origin ?? f.snapshot.origin, localID: e.id)
    }
    func ctx(_ f: Fixture, tab: BrowserTabID? = nil, epoch: DocumentEpoch? = nil,
             nonce: DocumentNonce? = nil, origin: BrowserOrigin? = nil) -> BrowserTabContext {
        BrowserTabContext(
            tabID: tab ?? f.tab,
            documentEpoch: epoch ?? self.epoch,
            documentNonce: nonce ?? self.nonce,
            origin: origin ?? f.snapshot.origin)
    }
    func expect(_ expected: BrowserReferenceError, _ r: BrowserElementReference, _ s: BrowserSnapshot,
                _ c: BrowserTabContext, _ a: BrowserActionKind = .click, at: Date? = nil,
                maxAge: TimeInterval = 30, line: UInt = #line) {
        XCTAssertThrowsError(try BrowserReferenceValidator.validate(
            r, against: s, context: c, action: a, now: at ?? now, maxSnapshotAge: maxAge), line: line) {
            XCTAssertEqual($0 as? BrowserReferenceError, expected, line: line)
        }
    }
    func accept(_ r: BrowserElementReference, _ s: BrowserSnapshot, _ c: BrowserTabContext,
                _ a: BrowserActionKind = .click, at: Date? = nil) throws -> ValidatedTarget {
        try BrowserReferenceValidator.validate(r, against: s, context: c, action: a, now: at ?? now)
    }

    // --- успешные пути ---
    func testValidClickTypeRead() throws {
        let b = element("n1"), t = element("n2", role: .textbox, editable: true)
        let f = fixture([b, t])
        let click = try accept(ref(f, b), f.snapshot, f.context)
        XCTAssertEqual(click.element, b); XCTAssertEqual(click.action, .click)
        XCTAssertEqual(click.documentNonce, nonce); XCTAssertEqual(click.snapshotID, f.snapshot.id)
        XCTAssertEqual(try accept(ref(f, t), f.snapshot, f.context, .type).element.id, t.id)
        XCTAssertNoThrow(try accept(ref(f, b), f.snapshot, f.context, .read))
    }

    // --- вкладка: три независимых значения ---
    func testWrongTabInReference() { let e = element(); let f = fixture([e])
        expect(.wrongTab, ref(f, e, tab: BrowserTabID()), f.snapshot, f.context) }
    func testWrongTabInSnapshot() { let e = element(); let f = fixture([e])
        let other = snapshot([e], id: f.snapshot.id, tab: BrowserTabID())
        expect(.wrongTab, ref(f, e), other, f.context) }
    func testWrongTabInContext() { let e = element(); let f = fixture([e])
        expect(.wrongTab, ref(f, e), f.snapshot, ctx(f, tab: BrowserTabID())) }

    func testUnsupportedFrameRejectedBeforeOtherReferenceChecks() {
        let e = element()
        let f = fixture([e])
        expect(
            .unsupportedFrame,
            ref(f, e, tab: BrowserTabID(), frameID: FrameID(rawValue: "frame-7")),
            f.snapshot,
            f.context)
    }

    // --- эпоха: вперёд и назад, во всех трёх местах ---
    func testEpochInContextAheadAndBehind() { let e = element(); let f = fixture([e])
        for v in [3, 5] as [UInt64] {
            expect(.staleDocumentEpoch, ref(f, e), f.snapshot, ctx(f, epoch: DocumentEpoch(rawValue: v)))
        } }
    func testEpochInReference() { let e = element(); let f = fixture([e])
        for v in [3, 5] as [UInt64] {
            expect(.staleDocumentEpoch, ref(f, e, epoch: DocumentEpoch(rawValue: v)), f.snapshot, f.context)
        } }
    func testEpochInSnapshot() { let e = element(); let f = fixture([e])
        let old = snapshot([e], id: f.snapshot.id, tab: f.tab, epoch: DocumentEpoch(rawValue: 3))
        expect(.staleDocumentEpoch, ref(f, e), old, f.context) }

    // --- nonce ---
    func testNonceInReference() { let e = element(); let f = fixture([e])
        expect(.documentReplaced, ref(f, e, nonce: DocumentNonce(rawValue: "x")), f.snapshot, f.context) }
    func testNonceInSnapshot() { let e = element(); let f = fixture([e])
        let other = snapshot([e], id: f.snapshot.id, tab: f.tab, nonce: DocumentNonce(rawValue: "x"))
        expect(.documentReplaced, ref(f, e), other, f.context) }
    func testNonceInContext() { let e = element(); let f = fixture([e])
        expect(.documentReplaced, ref(f, e), f.snapshot, ctx(f, nonce: DocumentNonce(rawValue: "x"))) }

    func testOriginMismatchInReference() {
        let e = element()
        let f = fixture([e])
        expect(
            .originMismatch,
            ref(f, e, origin: BrowserOrigin(url: URL(string: "https://other.example")!)),
            f.snapshot,
            f.context)
    }

    func testOriginMismatchInCurrentContext() {
        let e = element()
        let f = fixture([e])
        expect(
            .originMismatch,
            ref(f, e),
            f.snapshot,
            ctx(f, origin: BrowserOrigin(url: URL(string: "https://other.example")!)))
    }

    func testOpaqueSnapshotOriginCannotAuthorizeElementReference() throws {
        let e = element()
        let tab = BrowserTabID()
        let opaqueSnapshot = snapshot([e], tab: tab, url: URL(string: "about:blank")!)
        let reference = try opaqueSnapshot.reference(to: e)
        let context = BrowserTabContext(
            tabID: tab,
            documentEpoch: epoch,
            documentNonce: nonce,
            origin: nil)
        expect(.originUnavailable, reference, opaqueSnapshot, context)
    }

    func testDifferentSnapshotID() { let e = element(); let f = fixture([e])
        expect(.staleSnapshot, ref(f, e, snapshotID: SnapshotID()), f.snapshot, f.context) }

    // --- время ---
    func testSnapshotAgeBoundary() throws { let e = element(); let f = fixture([e])
        XCTAssertNoThrow(try accept(ref(f, e), f.snapshot, f.context, at: now.addingTimeInterval(30)))
        expect(.snapshotExpired, ref(f, e), f.snapshot, f.context, at: now.addingTimeInterval(30.001)) }
    func testFutureSnapshotRejected() { let e = element(); let f = fixture([e])
        expect(.snapshotTimestampInvalid, ref(f, e), f.snapshot, f.context, at: now.addingTimeInterval(-1)) }
    func testInvalidAgeLimitRejected() { let e = element(); let f = fixture([e])
        for bad in [-1, .infinity, .nan] as [TimeInterval] {
            expect(.invalidAgeLimit, ref(f, e), f.snapshot, f.context, maxAge: bad)
        } }

    // --- элемент ---
    func testMissingElement() { let e = element(); let f = fixture([e])
        let ghost = BrowserElementReference(tabID: f.tab, documentEpoch: epoch, documentNonce: nonce,
                                            snapshotID: f.snapshot.id, origin: f.snapshot.origin,
                                            localID: ElementLocalID(rawValue: "zzz"))
        expect(.elementMissing, ghost, f.snapshot, f.context) }
    func testInvisible() { let e = element(visible: false); let f = fixture([e])
        expect(.elementNotVisible, ref(f, e), f.snapshot, f.context) }
    func testEachAvailabilityFlagDisables() {
        let flags = [BrowserElementAvailability(nativeDisabled: true, ariaDisabled: false, inert: false),
                     BrowserElementAvailability(nativeDisabled: false, ariaDisabled: true, inert: false),
                     BrowserElementAvailability(nativeDisabled: false, ariaDisabled: false, inert: true)]
        for a in flags {
            let e = element("n1", availability: a); let f = fixture([e])
            expect(.elementDisabled, ref(f, e), f.snapshot, f.context)
        } }
    func testNotEditableAndRegionIsNotATarget() {
        let plain = element("a", role: .textbox), inner = element("b", region: true)
        let f = fixture([plain, inner])
        expect(.notEditable, ref(f, plain), f.snapshot, f.context, .type)
        expect(.notEditable, ref(f, inner), f.snapshot, f.context, .type) }
    func testReadSkipsVisibilityAndAvailability() throws {
        let e = element(enabled: false, visible: false); let f = fixture([e])
        XCTAssertNoThrow(try accept(ref(f, e), f.snapshot, f.context, .read)) }
    func testSensitiveBlockedForTypeOnly() throws {
        let p = element("p", role: .textbox, editable: true, sensitive: true); let f = fixture([p])
        expect(.sensitiveFieldBlocked, ref(f, p), f.snapshot, f.context, .type)
        XCTAssertNoThrow(try accept(ref(f, p), f.snapshot, f.context, .click)) }

    // --- приоритет ошибок (часть контракта) ---
    func testErrorPriority() {
        let e = element(enabled: false, visible: false); let f = fixture([e])
        let badTab = BrowserTabContext(tabID: BrowserTabID(), documentEpoch: DocumentEpoch(rawValue: 99),
                                       documentNonce: DocumentNonce(rawValue: "x"))
        expect(.invalidAgeLimit, ref(f, e), f.snapshot, badTab, maxAge: -1)
        expect(.wrongTab, ref(f, e), f.snapshot, badTab)
        expect(.staleDocumentEpoch, ref(f, e), f.snapshot,
               ctx(f, epoch: DocumentEpoch(rawValue: 99), nonce: DocumentNonce(rawValue: "x")))
        expect(.documentReplaced, ref(f, e, snapshotID: SnapshotID()), f.snapshot,
               ctx(f, nonce: DocumentNonce(rawValue: "x")))
        expect(.staleSnapshot, ref(f, e, snapshotID: SnapshotID()), f.snapshot, f.context, at: now.addingTimeInterval(999))
        expect(.snapshotExpired, ref(f, e), f.snapshot, f.context, at: now.addingTimeInterval(999))
        expect(.elementNotVisible, ref(f, e), f.snapshot, f.context)       // невидимый и отключённый
        let hiddenOnlyDisabled = element("n2", enabled: false); let g = fixture([hiddenOnlyDisabled])
        expect(.elementDisabled, ref(g, hiddenOnlyDisabled), g.snapshot, g.context)
        let both = element("n3", role: .textbox, sensitive: true); let h = fixture([both])
        expect(.notEditable, ref(h, both), h.snapshot, h.context, .type)    // раньше sensitiveFieldBlocked
    }
}
