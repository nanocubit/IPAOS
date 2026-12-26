// Path 5: AXNode.description — DA-007
// Category: Observed (read-side)
// Source:   AX.swift:96-99 (a85dec9)
// Unresolved: real call-sites for secure nodes.

import Foundation

public enum Path5_Description {

    public static func describe(_ node: AXNode) -> String {
        let name = [node.title, node.label, node.identifier]
            .first(where: { !$0.isEmpty }) ?? ""
        let v = node.value.map { " value='\($0.prefix(60))'" } ?? ""
        return "\(node.role)\(name.isEmpty ? "" : " '\(name)'")\(v)"
    }
}
