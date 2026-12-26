import CoreGraphics
import XCTest
@testable import AXFreefallA4

final class Path5Tests: XCTestCase {

    func test_description_includes_value_for_secure_field() {
        let secure = AXNode(
            role: "AXTextField",
            subrole: "AXSecureTextField",
            title: "Password",
            label: "Enter your password",
            identifier: "passwordField_1",
            value: "hunter2",
            frame: CGRect(x: 100, y: 200, width: 200, height: 30),
            pid: 1234
        )
        let desc = Path5_Description.describe(secure)
        XCTAssertTrue(desc.contains("hunter2"))
        XCTAssertTrue(desc.contains("AXTextField"))
    }

    func test_string_interpolation_invokes_description() {
        let secure = AXNode(
            role: "AXTextField",
            subrole: "AXSecureTextField",
            value: "hunter2",
            frame: CGRect(x: 0, y: 0, width: 10, height: 10),
            pid: 1
        )
        let s = "\(secure)"
        XCTAssertTrue(s.contains("hunter2"))
    }

    func test_description_includes_value_for_non_secure() {
        let normal = AXNode(
            role: "AXTextField",
            value: "alice",
            frame: CGRect(x: 0, y: 0, width: 10, height: 10),
            pid: 1
        )
        let desc = Path5_Description.describe(normal)
        XCTAssertTrue(desc.contains("alice"))
    }

    func test_description_takes_first_non_empty_name() {
        let n = AXNode(
            role: "AXButton",
            title: "",
            label: "Click",
            identifier: "btn1",
            frame: CGRect(x: 0, y: 0, width: 10, height: 10),
            pid: 1
        )
        let desc = Path5_Description.describe(n)
        XCTAssertTrue(desc.contains("Click"))
        XCTAssertFalse(desc.contains("btn1"))
    }
}
