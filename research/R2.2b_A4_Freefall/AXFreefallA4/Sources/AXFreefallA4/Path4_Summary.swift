// Path 4: AXNode.summary
// Category: Observed
// Source:   AX.swift:93-99 (a85dec9)

import Foundation

public enum Path4_Summary {

    public static func summaryFor(_ node: AXNode) -> [String: String] {
        var d: [String: String] = ["role": node.role]
        if !node.title.isEmpty      { d["title"] = node.title }
        if !node.identifier.isEmpty { d["id"]    = node.identifier }
        if !node.label.isEmpty      { d["label"] = node.label }
        if !node.isSecure, let v = node.value, !v.isEmpty {
            d["value"] = String(v.prefix(200))
        }
        return d
    }
}
