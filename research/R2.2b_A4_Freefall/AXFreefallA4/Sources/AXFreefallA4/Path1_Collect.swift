// Path 1: AXSearch.collect
// Category: Observed
// Source:   LiveSupport.swift:53-84 (a85dec9)
// Determination: CLOSED — clean

import CoreGraphics
import Foundation

public enum Path1_Collect {

    public struct Found {
        public let node: AXNode
        public let info: AXElementInfo
        public let isSecureBranch: Bool

        public init(node: AXNode, info: AXElementInfo, isSecureBranch: Bool) {
            self.node = node
            self.info = info
            self.isSecureBranch = isSecureBranch
        }
    }

    public struct Result {
        public let found: [Found]
        public let seen: Int
        public let capped: Bool
    }

    public static func collect(
        root: AXNode,
        limit: Int = 150,
        maxNodes: Int = 4000,
        shotRect: (CGRect) -> CGRect? = { $0 }
    ) -> Result {
        var out: [Found] = []
        var stack: [AXNode] = [root]
        var seen = 0

        while let n = stack.popLast(), seen < maxNodes, out.count < limit {
            seen += 1

            if n.isSecure {
                if n.frame.width > 1, n.frame.height > 1,
                   let r = shotRect(n.frame) {
                    out.append(Found(
                        node: n,
                        info: AXElementInfo(
                            role: "AXSecureTextField",
                            x: Int(r.minX), y: Int(r.minY),
                            w: Int(r.width), h: Int(r.height)
                        ),
                        isSecureBranch: true
                    ))
                }
                continue
            }

            out.append(Found(
                node: n,
                info: AXElementInfo(
                    role: n.role,
                    x: Int(n.frame.minX), y: Int(n.frame.minY),
                    w: Int(n.frame.width), h: Int(n.frame.height),
                    title: n.title.isEmpty ? nil : n.title,
                    label: n.label.isEmpty ? nil : n.label,
                    value: n.value,
                    identifier: n.identifier.isEmpty ? nil : n.identifier,
                    help: n.help.isEmpty ? nil : n.help
                ),
                isSecureBranch: false
            ))

            for child in n.children.reversed() {
                stack.append(child)
            }
        }

        return Result(
            found: out,
            seen: seen,
            capped: seen >= maxNodes || out.count >= limit
        )
    }
}
