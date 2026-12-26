import CoreGraphics
import XCTest
@testable import AXFreefallA4

final class Path1Tests: XCTestCase {

    private func secureField() -> AXNode {
        AXNode(
            role: "AXTextField",
            subrole: "AXSecureTextField",
            title: "Password",
            label: "Enter your password",
            placeholder: "Password",
            identifier: "passwordField_1",
            value: "hunter2",
            frame: CGRect(x: 100, y: 200, width: 200, height: 30),
            pid: 1234
        )
    }

    func test_secure_wire_info_contains_only_role_and_frame() {
        let result = Path1_Collect.collect(root: secureField())
        XCTAssertEqual(result.found.count, 1)
        let info = result.found[0].info
        XCTAssertEqual(info.role, "AXSecureTextField")
        XCTAssertEqual(info.x, 100)
        XCTAssertEqual(info.y, 200)
        XCTAssertEqual(info.w, 200)
        XCTAssertEqual(info.h, 30)
        XCTAssertNil(info.title)
        XCTAssertNil(info.label)
        XCTAssertNil(info.value)
        XCTAssertNil(info.identifier)
        XCTAssertNil(info.help)
    }

    func test_secure_children_are_not_visited() {
        let child = AXNode(
            role: "AXStaticText",
            label: "should not appear",
            value: "secret-child",
            frame: CGRect(x: 100, y: 200, width: 100, height: 20),
            pid: 1234
        )
        let secure = AXNode(
            role: "AXTextField",
            subrole: "AXSecureTextField",
            title: "Password",
            label: "Enter your password",
            placeholder: "Password",
            identifier: "passwordField_1",
            value: "hunter2",
            frame: CGRect(x: 100, y: 200, width: 200, height: 30),
            pid: 1234,
            children: [child]
        )
        let result = Path1_Collect.collect(root: secure)
        XCTAssertEqual(result.found.count, 1)
        XCTAssertNil(result.found[0].info.value)
    }

    func test_non_secure_element_info_has_full_attributes() {
        let normal = AXNode(
            role: "AXTextField",
            subrole: "",
            title: "Username",
            label: "Enter username",
            placeholder: "Username",
            identifier: "usernameField",
            value: "alice",
            frame: CGRect(x: 100, y: 100, width: 200, height: 30),
            pid: 1234
        )
        let result = Path1_Collect.collect(root: normal)
        XCTAssertEqual(result.found.count, 1)
        let info = result.found[0].info
        XCTAssertEqual(info.value, "alice")
        XCTAssertEqual(info.title, "Username")
        XCTAssertEqual(info.identifier, "usernameField")
    }
}
