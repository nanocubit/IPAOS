// Category: Reconstructed (subset of Freefall AXNode fields for A4)
// Observed: description includes value without isSecure check (DA-007).

import CoreGraphics
import Foundation

public struct AXNode: Equatable {
    public let role: String
    public let subrole: String
    public let title: String
    public let label: String
    public let placeholder: String
    public let identifier: String
    public let value: String?
    public let help: String
    public let frame: CGRect
    public let pid: Int32
    public let enabled: Bool
    public let children: [AXNode]

    public init(
        role: String,
        subrole: String = "",
        title: String = "",
        label: String = "",
        placeholder: String = "",
        identifier: String = "",
        value: String? = nil,
        help: String = "",
        frame: CGRect = .zero,
        pid: Int32 = 0,
        enabled: Bool = true,
        children: [AXNode] = []
    ) {
        self.role = role
        self.subrole = subrole
        self.title = title
        self.label = label
        self.placeholder = placeholder
        self.identifier = identifier
        self.value = value
        self.help = help
        self.frame = frame
        self.pid = pid
        self.enabled = enabled
        self.children = children
    }

    public var isSecure: Bool {
        SecureFieldClassifier.isSecure(role: role, subrole: subrole)
    }
}

// Observed (AX.swift:93-99): CustomStringConvertible, no isSecure check.
extension AXNode: CustomStringConvertible {
    public var description: String {
        let name = [title, label, identifier]
            .first(where: { !$0.isEmpty }) ?? ""
        let v = value.map { " value='\($0.prefix(60))'" } ?? ""
        return "\(role)\(name.isEmpty ? "" : " '\(name)'")\(v)"
    }
}
