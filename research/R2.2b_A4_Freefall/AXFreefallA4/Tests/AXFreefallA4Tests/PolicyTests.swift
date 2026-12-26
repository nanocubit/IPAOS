import CoreGraphics
import XCTest
@testable import AXFreefallA4

final class PolicyTests: XCTestCase {

    private func secureField() -> AXNode {
        AXNode(
            role: "AXTextField",
            subrole: "AXSecureTextField",
            title: "Password",
            label: "Enter your password",
            identifier: "passwordField_1",
            value: "hunter2",
            frame: CGRect(x: 100, y: 200, width: 200, height: 30),
            pid: 1234
        )
    }

    func test_audited_paths_invariant() {
        let secure = secureField()
        let secret = secure.value!

        let collect = Path1_Collect.collect(root: secure)
        let wireInfo = collect.found[0].info
        let focus = Path2_Focus.focus(focused: secure, dialogText: "Sign in")
        let summary = Path4_Summary.summaryFor(secure)

        var brain = SessionBrain()
        brain.receive(ClientState(
            axFocus: (role: focus.role, title: focus.title),
            focusContext: focus.context
        ))
        let hint = brain.plannerHint()

        XCTAssertTrue(
            A4Policy.secureValueNeverCrossesAudited(
                node: secure,
                wireInfo: wireInfo,
                summaryDict: summary,
                focusedTitle: focus.title,
                plannerHint: hint
            )
        )

        XCTAssertFalse(focus.title.contains(secret))
        XCTAssertFalse(hint.contains(secret))
        XCTAssertNil(wireInfo.value)
        XCTAssertNil(summary["value"])
    }

    func test_invariant_scope_excludes_description() {
        let secure = secureField()
        XCTAssertTrue(
            A4Policy.secureValueCrossesViaDescription(node: secure)
        )
    }

    func test_secure_metadata_may_cross_to_summary() {
        let secure = secureField()
        let summary = Path4_Summary.summaryFor(secure)
        XCTAssertTrue(A4Policy.secureMetadataMayCross(summaryDict: summary))
        XCTAssertEqual(summary["title"], "Password")
        XCTAssertEqual(summary["label"], "Enter your password")
        XCTAssertEqual(summary["id"], "passwordField_1")
    }

    func test_path3_async_between_focused_and_scan() {
        let focusedRect = CGRect(x: 100, y: 100, width: 200, height: 30)

        let s1 = Path3_SecureFieldMask.State()
        let focusedMask = Path3_SecureFieldMask.verdict(
            focused: .secure(focusedRect), pid: 42, state: s1,
            clock: { 0 },
            launchScan: { _, _ in }
        )
        XCTAssertEqual(focusedMask, .mask([focusedRect]))

        let s2 = Path3_SecureFieldMask.State()
        let focusedUnknown = Path3_SecureFieldMask.verdict(
            focused: .unknown, pid: 42, state: s2,
            clock: { 0 },
            launchScan: { _, _ in }
        )
        XCTAssertEqual(focusedUnknown, .hold("focusedUnknown"))
    }
}
