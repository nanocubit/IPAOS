import XCTest
@testable import AXFreefallA4

final class ElementContextNameTests: XCTestCase {

    func test_priority_title_wins() {
        let r = ElementContext_Name.name(
            title: "T", label: "L", placeholder: "P", help: "H"
        )
        XCTAssertEqual(r, "T")
    }

    func test_priority_label_when_title_empty() {
        let r = ElementContext_Name.name(
            title: "", label: "L", placeholder: "P", help: "H"
        )
        XCTAssertEqual(r, "L")
    }

    func test_priority_placeholder_when_title_label_empty() {
        let r = ElementContext_Name.name(
            title: "", label: "", placeholder: "P", help: "H"
        )
        XCTAssertEqual(r, "P")
    }

    func test_priority_help_when_others_empty() {
        let r = ElementContext_Name.name(
            title: "", label: "", placeholder: "", help: "H"
        )
        XCTAssertEqual(r, "H")
    }

    func test_whitespace_only_title_is_skipped() {
        let r = ElementContext_Name.name(
            title: "   ", label: "L", placeholder: "P", help: "H"
        )
        XCTAssertEqual(r, "L")
    }

    func test_truncated_to_name_limit() {
        let long = String(repeating: "a", count: 500)
        let r = ElementContext_Name.name(
            title: long, label: "", placeholder: "", help: ""
        )
        XCTAssertEqual(r.count, ElementContext_Name.nameLimit)
    }

    func test_all_empty_returns_empty_string() {
        let r = ElementContext_Name.name(
            title: "", label: "", placeholder: "", help: ""
        )
        XCTAssertEqual(r, "")
    }
}
