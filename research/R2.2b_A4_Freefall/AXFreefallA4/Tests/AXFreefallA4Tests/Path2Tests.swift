import CoreGraphics
import XCTest
@testable import AXFreefallA4

final class Path2Tests: XCTestCase {

    func test_focus_uses_element_context_name_priority() {
        let secure = AXNode(
            role: "AXTextField",
            subrole: "AXSecureTextField",
            title: "   ",
            label: "Enter your password",
            placeholder: "Password",
            value: "hunter2",
            help: "Help text",
            frame: CGRect(x: 100, y: 200, width: 200, height: 30),
            pid: 1234
        )
        let result = Path2_Focus.focus(focused: secure, dialogText: "Sign in")

        XCTAssertEqual(result.role, "AXSecureTextField")
        XCTAssertEqual(result.title, "Enter your password")
        XCTAssertFalse(result.title.contains("Password"))
        XCTAssertFalse(result.title.contains("Help text"))
        XCTAssertFalse(result.title.contains("hunter2"))
    }

    func test_focus_reaches_gate_but_not_planner() {
        let client = ClientState(
            axFocus: (role: "AXSecureTextField", title: "Password"),
            focusContext: "Sign in"
        )
        var brain = SessionBrain()
        brain.receive(client)

        XCTAssertEqual(brain.gate.lastFocus?.role, "AXSecureTextField")
        XCTAssertEqual(brain.gate.lastFocus?.title, "Password")
        XCTAssertEqual(brain.gate.lastDialog, "Sign in")

        let hint = brain.plannerHint()
        XCTAssertFalse(hint.contains("Password"))
    }
}
