import CoreGraphics
import XCTest
@testable import AXFreefallA4

final class Path4Tests: XCTestCase {

    func test_summary_includes_metadata_excludes_value_for_secure() {
        let secure = AXNode(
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
        let summary = Path4_Summary.summaryFor(secure)
        XCTAssertEqual(summary["title"], "Password")
        XCTAssertEqual(summary["label"], "Enter your password")
        XCTAssertEqual(summary["id"], "passwordField_1")
        XCTAssertNil(summary["value"])
    }

    func test_summary_includes_value_for_non_secure() {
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
        let summary = Path4_Summary.summaryFor(normal)
        XCTAssertEqual(summary["value"], "alice")
    }
}
