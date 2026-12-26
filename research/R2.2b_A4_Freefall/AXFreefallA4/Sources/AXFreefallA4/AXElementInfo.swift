// Category: Reconstructed
// Wire representation. For secure nodes, only role + frame are populated.

import Foundation

public struct AXElementInfo: Equatable {
    public let role: String
    public let x: Int
    public let y: Int
    public let w: Int
    public let h: Int
    public let title: String?
    public let label: String?
    public let value: String?
    public let identifier: String?
    public let help: String?

    public init(
        role: String,
        x: Int, y: Int, w: Int, h: Int,
        title: String? = nil,
        label: String? = nil,
        value: String? = nil,
        identifier: String? = nil,
        help: String? = nil
    ) {
        self.role = role
        self.x = x; self.y = y; self.w = w; self.h = h
        self.title = title
        self.label = label
        self.value = value
        self.identifier = identifier
        self.help = help
    }
}
