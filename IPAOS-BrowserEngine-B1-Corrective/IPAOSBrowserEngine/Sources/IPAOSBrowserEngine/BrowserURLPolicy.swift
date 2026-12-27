import Foundation

public enum BrowserURLPolicy {
    /// Разрешены только http(s) с хостом и about:blank.
    /// Запрещены javascript:, file:, data:, blob:, tel:, itms-apps: и любые другие схемы.
    public static func isAllowed(_ url: URL?) -> Bool {
        guard let url else { return false }
        switch url.scheme?.lowercased() {
        case "http", "https": return !(url.host ?? "").isEmpty
        case "about": return url.absoluteString == "about:blank"
        default: return false
        }
    }
}
