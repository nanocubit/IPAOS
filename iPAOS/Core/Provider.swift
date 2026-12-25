import Foundation

enum Provider: String, CaseIterable, Identifiable {
    case chatGPT
    case claude

    var id: String { rawValue }

    var title: String {
        switch self {
        case .chatGPT: return "ChatGPT"
        case .claude: return "Claude"
        }
    }

    var expectedAction: String {
        switch self {
        case .chatGPT: return "Ask ChatGPT"
        case .claude: return "Ask Claude"
        }
    }

    /// Имя команды Shortcuts по умолчанию для протокола v0.3.
    var defaultShortcutName: String {
        switch self {
        case .chatGPT: return "iPAOS ChatGPT"
        case .claude: return "iPAOS Claude"
        }
    }
}
