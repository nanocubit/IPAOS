// Category: Reconstructed
//
// OBSERVED INVARIANT (four audited paths ONLY):
//   secure `value` does NOT cross in collect / focus / mask / summary.
//
// NOT GLOBAL:
//   AXNode.description (Path 5, DA-007) includes value without isSecure.

import Foundation

public enum A4Policy {

    public static func secureValueNeverCrossesAudited(
        node: AXNode,
        wireInfo: AXElementInfo,
        summaryDict: [String: String],
        focusedTitle: String?,
        plannerHint: String
    ) -> Bool {
        guard node.isSecure, let secret = node.value, !secret.isEmpty
        else { return true }

        if wireInfo.value == secret { return false }
        if wireInfo.value != nil { return false }
        if summaryDict["value"] != nil { return false }
        if let t = focusedTitle, t.contains(secret) { return false }
        if plannerHint.contains(secret) { return false }

        return true
    }

    public static func secureValueCrossesViaDescription(
        node: AXNode
    ) -> Bool {
        guard node.isSecure, let secret = node.value, !secret.isEmpty
        else { return false }
        return Path5_Description.describe(node).contains(secret)
    }

    public static func secureMetadataMayCross(
        summaryDict: [String: String]
    ) -> Bool {
        return summaryDict["title"] != nil
            || summaryDict["label"] != nil
            || summaryDict["id"] != nil
    }
}
