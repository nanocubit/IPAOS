// Path 2: AXSearch.focus → client.state → safety gate
// Category: Observed (transmission); Unresolved (policy intent)
// Source:   LiveSupport.swift:119-133 (a85dec9)

import Foundation

public enum Path2_Focus {

    public struct FocusResult: Equatable {
        public let role: String
        public let title: String
        public let context: String
    }

    public static func focus(
        focused: AXNode,
        dialogText: String
    ) -> FocusResult {
        let role = focused.isSecure
            ? "AXSecureTextField"
            : focused.role

        let title = ElementContext_Name.name(
            title: focused.title,
            label: focused.label,
            placeholder: focused.placeholder,
            help: focused.help
        )

        return FocusResult(role: role, title: title, context: dialogText)
    }
}

public struct ClientState {
    public let axFocus: (role: String, title: String)?
    public let focusContext: String

    public init(axFocus: (role: String, title: String)?, focusContext: String) {
        self.axFocus = axFocus
        self.focusContext = focusContext
    }
}

public struct SafetyGate {
    public private(set) var lastFocus: (role: String, title: String)?
    public private(set) var lastDialog: String = ""

    public mutating func update(role: String, title: String, dialog: String) {
        self.lastFocus = (role: role, title: title)
        self.lastDialog = dialog
    }
}

public struct SessionBrain {
    public private(set) var state: [String: String] = [:]
    public var gate = SafetyGate()

    public mutating func receive(_ client: ClientState) {
        if let f = client.axFocus {
            state["ax_focus_role"] = f.role
            state["ax_focus_title"] = f.title
            gate.update(role: f.role, title: f.title, dialog: client.focusContext)
        }
        state["focus_context"] = client.focusContext
    }

    public func plannerHint() -> String {
        // ax_focus deliberately excluded (Observed comment in session.py)
        return ""
    }
}
