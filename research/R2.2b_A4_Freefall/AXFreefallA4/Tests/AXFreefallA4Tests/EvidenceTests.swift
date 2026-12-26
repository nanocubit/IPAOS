import XCTest
@testable import AXFreefallA4

final class EvidenceTests: XCTestCase {

    func test_all_findings_have_source() {
        for finding in A4Findings.all {
            XCTAssertFalse(finding.source.isEmpty,
                "Finding \(finding.id) must have source")
            XCTAssertFalse(finding.determination.isEmpty,
                "Finding \(finding.id) must have determination")
        }
    }

    func test_all_observed_findings_reference_source_file() {
        for finding in A4Findings.all {
            guard finding.status == .observed else { continue }
            let hasFileRef = finding.source.contains(".swift")
                || finding.source.contains(".py")
                || finding.source.contains(".rs")
            XCTAssertTrue(hasFileRef,
                "Observed \(finding.id) must reference source file")
        }
    }

    func test_unresolved_findings_exist() {
        XCTAssertGreaterThan(A4Findings.unresolvedCount, 0)
    }

    func test_specific_finding_statuses() {
        XCTAssertEqual(
            A4Findings.findByID("A4-F07")?.status,
            .observed
        )
        XCTAssertEqual(
            A4Findings.findByID("A4-F07-C")?.status,
            .unresolved
        )
        XCTAssertEqual(
            A4Findings.findByID("A4-F02-P")?.status,
            .unresolved
        )
    }

    func test_evidence_contains_all_paths() {
        let ids = Set(A4Findings.all.map(\.id))
        XCTAssertTrue(ids.contains("A4-F01"))
        XCTAssertTrue(ids.contains("A4-F02"))
        XCTAssertTrue(ids.contains("A4-F03"))
        XCTAssertTrue(ids.contains("A4-F04"))
        XCTAssertTrue(ids.contains("A4-F07"))
    }
}
