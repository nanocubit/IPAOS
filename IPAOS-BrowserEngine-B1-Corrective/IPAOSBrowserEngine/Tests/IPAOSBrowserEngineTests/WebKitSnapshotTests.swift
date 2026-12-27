#if canImport(WebKit)
import XCTest
@testable import IPAOSBrowserEngine

@MainActor final class MutableClock { var now = Date(timeIntervalSince1970: 0) }

@MainActor
final class WebKitSnapshotTests: XCTestCase {
    func adapter(taskID: String? = nil, profile: BrowserProfileKind = .ephemeral,
                 clock: MutableClock? = nil, loadTimeout: Duration = .seconds(60)) throws -> WKBrowserAdapter {
        if let clock {
            return try WKBrowserAdapter(configuration: BrowserSessionConfiguration(profile: profile),
                                        taskID: taskID, loadTimeout: loadTimeout, clock: { clock.now })
        }
        return try WKBrowserAdapter(configuration: BrowserSessionConfiguration(profile: profile),
                                    taskID: taskID, loadTimeout: loadTimeout)
    }
    func named(_ s: BrowserSnapshot, _ n: String) -> BrowserElement? { s.elements.first { $0.accessibleName == n } }
    func target(_ a: WKBrowserAdapter, _ s: BrowserSnapshot, _ name: String,
                action: BrowserActionKind = .click) throws -> ValidatedTarget {
        let e = try XCTUnwrap(named(s, name))
        return try BrowserReferenceValidator.validate(try s.reference(to: e), against: s,
                                                      context: try XCTUnwrap(a.currentContext), action: action)
    }

    // --- снимок ---
    func testSingleButton() async throws {                       // регресс CRITICAL-01 (TreeWalker)
        let a = try adapter()
        try await a.loadHTMLString("<button>Go</button>")
        let s = try await a.takeSnapshot()
        XCTAssertEqual(named(s, "Go")?.role, .button)
    }

    func testPageJSONMatchesContract() async throws {
        let a = try adapter()
        try await a.loadHTMLString("<button>Go</button><a href='https://e.com/x'>L</a>")
        let data = try await a.rawSnapshotJSONForTesting()
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(obj.keys), PayloadContract.topKeys)
        let elements = try XCTUnwrap(obj["elements"] as? [[String: Any]])
        XCTAssertFalse(elements.isEmpty)
        for e in elements { XCTAssertEqual(Set(e.keys), PayloadContract.elementKeys) }
    }

    func testNamesAndSensitivity() async throws {
        let a = try adapter()
        try await a.loadHTMLString(#"<input type=submit value="Pay"><button title="tip">Real</button><input type=password aria-label="pw">"#)
        let s = try await a.takeSnapshot()
        XCTAssertNotNil(named(s, "Pay")); XCTAssertNotNil(named(s, "Real"))
        XCTAssertEqual(named(s, "pw")?.isSensitive, true)
        XCTAssertThrowsError(try target(a, s, "pw", action: .type)) {
            XCTAssertEqual($0 as? BrowserReferenceError, .sensitiveFieldBlocked)
        }
    }

    func testOpenAndClosedShadowDOM() async throws {
        let a = try adapter()
        try await a.loadHTMLString("""
        <div id=o></div><div id=c></div><script>
        document.getElementById('o').attachShadow({mode:'open'}).innerHTML='<button>Open</button>';
        document.getElementById('c').attachShadow({mode:'closed'}).innerHTML='<button>Closed</button>';
        </script>
        """)
        let s = try await a.takeSnapshot()
        XCTAssertNotNil(named(s, "Open")); XCTAssertNil(named(s, "Closed"))
        XCTAssertEqual(s.limitations.shadowRootsVisited, 1)
        XCTAssertFalse(s.limitations.closedShadowRootsSupported)
    }

    func testIframeCountedNotInspected() async throws {
        let a = try adapter()
        try await a.loadHTMLString(#"<iframe srcdoc="<button>X</button>"></iframe>"#)
        let s = try await a.takeSnapshot()
        XCTAssertNil(named(s, "X"))
        XCTAssertEqual(s.limitations.framesObservedNotInspected, 1)
    }

    func testEditingHostVersusEditableRegion() async throws {
        let a = try adapter()
        try await a.loadHTMLString("""
        <div contenteditable role=textbox aria-label=ed><b role=button aria-label=inner>x</b></div>
        """)
        let s = try await a.takeSnapshot()
        XCTAssertEqual(named(s, "ed")?.isEditable, true)
        XCTAssertEqual(named(s, "inner")?.isInEditableRegion, true)
        XCTAssertEqual(named(s, "inner")?.isEditable, false)
    }

    func testAvailabilityFlagsAreSeparate() async throws {
        let a = try adapter()
        try await a.loadHTMLString("""
        <fieldset disabled><button>Off</button></fieldset>
        <div aria-disabled="true"><button>Aria</button></div>
        <div inert><button>Inert</button></div>
        <div id=h aria-disabled="true"></div><script>
        document.getElementById('h').attachShadow({mode:'open'}).innerHTML='<button>Deep</button>';
        </script>
        """)
        let s = try await a.takeSnapshot()
        XCTAssertEqual(named(s, "Off")?.availability.nativeDisabled, true)
        XCTAssertEqual(named(s, "Aria")?.availability.ariaDisabled, true)
        XCTAssertEqual(named(s, "Aria")?.availability.nativeDisabled, false)
        XCTAssertEqual(named(s, "Inert")?.availability.inert, true)
        XCTAssertEqual(named(s, "Deep")?.availability.ariaDisabled, true)
    }

    // --- проверка элемента на странице ---
    func testProbeDetectsRemovalWithoutNavigation() async throws {
        let a = try adapter()
        try await a.loadHTMLString("<button id=b>Go</button>")
        let s = try await a.takeSnapshot()
        let t = try target(a, s, "Go")
        let before = try await a.probe(t)
        XCTAssertEqual(before.status, .connected)
        XCTAssertEqual(before.isEnabled, true)
        try await a.evaluateInPageWorldForTesting("document.getElementById('b').remove()")
        let after = try await a.probe(t)
        XCTAssertEqual(after.status, .detached)
    }

    func testProbeSeesAvailabilityChange() async throws {
        let a = try adapter()
        try await a.loadHTMLString("<button id=b>Go</button>")
        let s = try await a.takeSnapshot()
        let t = try target(a, s, "Go")
        try await a.evaluateInPageWorldForTesting("document.getElementById('b').disabled = true")
        let p = try await a.probe(t)
        XCTAssertEqual(p.status, .connected)
        XCTAssertEqual(p.isEnabled, false)
    }

    func testNewSnapshotReplacesOldProbeTable() async throws {
        let a = try adapter()
        try await a.loadHTMLString("<button>Go</button>")
        let first = try await a.takeSnapshot()
        let old = try target(a, first, "Go")
        _ = try await a.takeSnapshot()
        let p = try await a.probe(old)
        XCTAssertEqual(p.status, .snapshotReplaced)
    }

    func testNewDocumentInvalidatesOldTarget() async throws {
        let a = try adapter()
        try await a.loadHTMLString("<button>Go</button>")
        let s = try await a.takeSnapshot()
        let t = try target(a, s, "Go")
        try await a.loadHTMLString("<button>Go</button>")
        do { _ = try await a.probe(t); XCTFail("ожидалась ошибка") }
        catch { XCTAssertEqual(error as? BrowserAdapterError, .staleTarget) }
    }

    func testEpochAdvancesOnCommitNotInitiatedByUs() async throws {
        let a = try adapter()
        try await a.loadHTMLString("<p>1</p>", baseURL: URL(string: "https://example.com")!)
        let before = a.documentEpoch
        try await a.evaluateInPageWorldForTesting("location.href = 'about:blank'")
        for _ in 0..<50 where a.documentEpoch == before {          // ограниченное ожидание внешней навигации
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertNotEqual(a.documentEpoch, before)
    }

    // --- навигация ---
    func testConcurrentNavigationRejectedDeterministically() async throws {
        let a = try adapter()
        let registered = expectation(description: "первая загрузка зарегистрирована")
        a.testHookLoadRegistered = { registered.fulfill() }
        let first = Task { try await a.loadHTMLString("<p>1</p>") }
        await fulfillment(of: [registered], timeout: 5)
        do { try await a.loadHTMLString("<p>2</p>"); XCTFail("ожидалась ошибка") }
        catch { XCTAssertEqual(error as? BrowserAdapterError, .navigationInProgress) }
        try await first.value
    }

    /// Отмена A откладывается, A завершается сама, стартует B, затем выполняется отложенная отмена A.
    func testDeferredCancelOfFinishedLoadDoesNotAffectNextLoad() async throws {
        let a = try adapter()
        var deferred: (@MainActor @Sendable () -> Void)?
        a.cancelScheduler = { work in deferred = work }
        let registeredA = expectation(description: "A")
        a.testHookLoadRegistered = { registeredA.fulfill() }
        let first = Task { try await a.loadHTMLString("<p>A</p>") }
        await fulfillment(of: [registeredA], timeout: 5)
        first.cancel()
        _ = try? await first.value
        let work = try XCTUnwrap(deferred)

        let registeredB = expectation(description: "B")
        a.testHookLoadRegistered = { registeredB.fulfill() }
        let second = Task { try await a.loadHTMLString("<button>B</button>") }
        await fulfillment(of: [registeredB], timeout: 5)
        work()                                                       // запоздалая отмена A при активной B
        try await second.value
        let s = try await a.takeSnapshot()
        XCTAssertNotNil(named(s, "B"))
    }

    func testDisallowedSchemesAndBaseURLRejected() async throws {
        let a = try adapter()
        do { try await a.navigate(to: URL(string: "file:///etc/passwd")!); XCTFail("ожидалась ошибка") }
        catch { XCTAssertEqual(error as? BrowserAdapterError, .unsupportedURLScheme) }
        do { try await a.loadHTMLString("<p/>", baseURL: URL(string: "file:///")!); XCTFail("ожидалась ошибка") }
        catch { XCTAssertEqual(error as? BrowserAdapterError, .unsupportedURLScheme) }
    }

    // --- таймаут, восстановление, отзыв доступа во время загрузки ---
    func testLoadTimeoutRangeValidated() {
        for bad in [Duration.zero, .milliseconds(10), .seconds(301)] {
            XCTAssertThrowsError(try WKBrowserAdapter(
                configuration: BrowserSessionConfiguration(profile: .ephemeral), loadTimeout: bad)) {
                XCTAssertEqual($0 as? BrowserAdapterError, .invalidLoadTimeout)
            }
        }
    }

    func testLoadTimeoutFailsAndNextLoadSucceeds() async throws {
        let a = try adapter(loadTimeout: .milliseconds(100))
        a.testSuppressFinish = true                                  // имитация пропавшего didFinish
        do { try await a.loadHTMLString("<p>1</p>"); XCTFail("ожидалась ошибка") }
        catch { XCTAssertEqual(error as? BrowserAdapterError, .navigationTimedOut) }
        a.testSuppressFinish = false
        try await a.loadHTMLString("<button>Go</button>")
        let s = try await a.takeSnapshot()
        XCTAssertNotNil(named(s, "Go"))
    }

    func testTerminationFailsPendingLoad() async throws {            // проверяет логику адаптера, не настоящую гибель процесса
        let a = try adapter()
        a.testSuppressFinish = true
        let registered = expectation(description: "загрузка зарегистрирована")
        a.testHookLoadRegistered = { registered.fulfill() }
        let first = Task { try await a.loadHTMLString("<p>1</p>") }
        await fulfillment(of: [registered], timeout: 5)
        a.simulateProcessTerminationForTesting()
        do { try await first.value; XCTFail("ожидалась ошибка") }
        catch { XCTAssertEqual(error as? BrowserAdapterError, .processTerminated) }
    }

    func testSimulatedTerminationBlocksSnapshotAndRecoveryReloads() async throws {
        let a = try adapter()
        try await a.loadHTMLString("<button>Go</button>")
        let epochBefore = a.documentEpoch
        a.simulateProcessTerminationForTesting()
        XCTAssertEqual(a.state, .processTerminated)
        do { _ = try await a.takeSnapshot(); XCTFail("ожидалась ошибка") }
        catch { XCTAssertEqual(error as? BrowserAdapterError, .processTerminated) }
        try await a.recoverByReloading()                             // ждёт завершения через общий механизм загрузки
        XCTAssertEqual(a.state, .live)
        XCTAssertNotEqual(a.documentEpoch, epochBefore)
        _ = try await a.takeSnapshot()                               // содержимое после reload не проверяется
    }

    func testGrantRevokedDuringLoadFailsLoadAndLocksSession() async throws {
        let clock = MutableClock()
        let grant = PersonalProfileGrant(taskID: "t", grantedAt: Date(timeIntervalSince1970: 0),
                                         expiresAt: Date(timeIntervalSince1970: 100))
        let a = try adapter(taskID: "t", profile: .personal(BrowserProfileID(), grant),
                            clock: clock, loadTimeout: .seconds(5))
        a.testHookLoadRegistered = { clock.now = Date(timeIntervalSince1970: 200) }   // отзыв после старта загрузки
        do { try await a.loadHTMLString("<p>x</p>"); XCTFail("ожидалась ошибка") }
        catch { XCTAssertEqual(error as? BrowserAdapterError, .grantInvalid) }
        XCTAssertEqual(a.state, .grantInvalid)
    }

    // --- доступ ---
    func testPersonalGrantTaskMismatchAndExpiry() async throws {
        let clock = MutableClock()
        let grant = PersonalProfileGrant(taskID: "t", grantedAt: Date(timeIntervalSince1970: 0),
                                         expiresAt: Date(timeIntervalSince1970: 100))
        let profile = BrowserProfileKind.personal(BrowserProfileID(), grant)
        XCTAssertThrowsError(try adapter(taskID: "other", profile: profile, clock: clock)) {
            XCTAssertEqual($0 as? BrowserConfigurationError, .personalProfileGrantTaskMismatch)
        }
        let a = try adapter(taskID: "t", profile: profile, clock: clock)
        try await a.loadHTMLString("<p>ok</p>")
        clock.now = Date(timeIntervalSince1970: 200)
        do { _ = try await a.takeSnapshot(); XCTFail("ожидалась ошибка") }
        catch { XCTAssertEqual(error as? BrowserAdapterError, .grantInvalid) }
        XCTAssertEqual(a.state, .grantInvalid)
    }
}
#endif
