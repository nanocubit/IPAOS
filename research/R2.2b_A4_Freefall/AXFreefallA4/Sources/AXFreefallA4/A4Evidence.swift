// Category: Observed (registry)

import Foundation

public enum EvidenceStatus: String, Sendable {
    case observed
    case reconstructed
    case assumption
    case unresolved
}

public struct A4Finding: Equatable, Sendable {
    public let id: String
    public let status: EvidenceStatus
    public let source: String
    public let determination: String

    public init(
        id: String,
        status: EvidenceStatus,
        source: String,
        determination: String
    ) {
        self.id = id
        self.status = status
        self.source = source
        self.determination = determination
    }
}

public enum A4Findings {

    public static let all: [A4Finding] = [
        A4Finding(
            id: "A4-F01",
            status: .observed,
            source: "LiveSupport.swift:53-84 (a85dec9)",
            determination: "collect: secure node → role+frame only; "
                + "title/label/value NOT read; subtree skipped"
        ),
        A4Finding(
            id: "A4-F02",
            status: .observed,
            source: "LiveSupport.swift:119-133; session.py",
            determination: "focus: metadata read, enters ClientState.axFocus, "
                + "reaches safety gate; planner hint excludes it"
        ),
        A4Finding(
            id: "A4-F02-N",
            status: .observed,
            source: "ElementContext.swift (a85dec9): first-non-empty + prefix(120)",
            determination: "ElementContext.name: first non-empty after "
                + "whitespace-trim, priority title > label > placeholder > help, "
                + "truncated to 120"
        ),
        A4Finding(
            id: "A4-F02-P",
            status: .unresolved,
            source: "session.py comment",
            determination: "policy intent for focus metadata transmission "
                + "is not documented as design decision"
        ),
        A4Finding(
            id: "A4-F03",
            status: .observed,
            source: "SecureFieldMask.swift:66-89 (a85dec9)",
            determination: "focused path fail-closed; "
                + "background scan best-effort (capped → log only)"
        ),
        A4Finding(
            id: "A4-F04",
            status: .observed,
            source: "AX.swift:93-99 (a85dec9)",
            determination: "summary: value excluded under isSecure; "
                + "title/id/label included"
        ),
        A4Finding(
            id: "A4-F04-P",
            status: .unresolved,
            source: "AX.swift:93-99 (no explicit comment)",
            determination: "implicit policy 'metadata OK, value NOT' "
                + "inferred from code, not documented"
        ),
        A4Finding(
            id: "A4-F05",
            status: .observed,
            source: "Elements.swift:11-16 (a85dec9)",
            determination: "ElementReader.snapshot reads title/label/"
                + "placeholder/identifier without isSecure check; "
                + "snapshot stays in ElementEntry, NOT sent on wire"
        ),
        A4Finding(
            id: "A4-F06",
            status: .observed,
            source: "Executor.swift:302-340; ClientSession",
            determination: "summary reaches observed in inspect/"
                + "pid-events/axClick; reaches commandResults"
        ),
        A4Finding(
            id: "A4-F07",
            status: .observed,
            source: "AX.swift:96-99 (a85dec9)",
            determination: "AXNode.description includes value without "
                + "isSecure check; CustomStringConvertible conformance"
        ),
        A4Finding(
            id: "A4-F07-C",
            status: .unresolved,
            source: "call-site audit pending",
            determination: "no call-site in Executor.swift / "
                + "ClientSession.swift; full repo audit pending"
        ),
        A4Finding(
            id: "A4-F08",
            status: .observed,
            source: "LiveSupport.swift:119-133; session.py",
            determination: "focus metadata reaches safety gate; "
                + "durable retention unresolved"
        ),
        A4Finding(
            id: "A4-F09",
            status: .observed,
            source: "SecureFieldMask.swift:79-83, 89",
            determination: "capped scan → onLog warning; "
                + "verdict still returns .mask; "
                + "field beyond budget may remain unmasked"
        ),
    ]

    public static func findByID(_ id: String) -> A4Finding? {
        return all.first { $0.id == id }
    }

    public static var observedCount: Int {
        all.filter { $0.status == .observed }.count
    }

    public static var unresolvedCount: Int {
        all.filter { $0.status == .unresolved }.count
    }
}
