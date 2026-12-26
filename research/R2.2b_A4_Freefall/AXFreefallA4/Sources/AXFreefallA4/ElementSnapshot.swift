// Category: Reconstructed
// Local-only representation. snapshot.name not serialized to wire.

import Foundation

public struct ElementSnapshot: Equatable {
    public let role: String
    public let name: String
    public let frame: [Double]
    public let enabled: Bool
    public let pid: Int32

    public init(
        role: String,
        name: String,
        frame: [Double],
        enabled: Bool,
        pid: Int32
    ) {
        self.role = role
        self.name = name
        self.frame = frame
        self.enabled = enabled
        self.pid = pid
    }
}
