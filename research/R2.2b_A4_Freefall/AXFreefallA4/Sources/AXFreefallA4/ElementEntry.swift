// Category: Reconstructed (shape of Freefall ElementEntry<Ref>)
// Observed: publishTable sends entries.map(\.info).

import Foundation

public struct ElementEntry {
    public let info: AXElementInfo
    public let actionable: Bool
    public let snapshot: ElementSnapshot
    public let ref: AXNode

    public init(
        info: AXElementInfo,
        actionable: Bool,
        snapshot: ElementSnapshot,
        ref: AXNode
    ) {
        self.info = info
        self.actionable = actionable
        self.snapshot = snapshot
        self.ref = ref
    }
}
