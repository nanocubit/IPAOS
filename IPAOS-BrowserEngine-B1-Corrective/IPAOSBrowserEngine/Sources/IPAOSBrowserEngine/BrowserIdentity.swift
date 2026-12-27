import Foundation

// Все идентификаторы кодируются одинаково: одно голое значение.

public struct BrowserProfileID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
    public init(from d: Decoder) throws { rawValue = try d.singleValueContainer().decode(UUID.self) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(rawValue) }
}

public struct BrowserSessionID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
    public init(from d: Decoder) throws { rawValue = try d.singleValueContainer().decode(UUID.self) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(rawValue) }
}

public struct BrowserTabID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
    public init(from d: Decoder) throws { rawValue = try d.singleValueContainer().decode(UUID.self) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(rawValue) }
}

public struct SnapshotID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: UUID
    public init(rawValue: UUID = UUID()) { self.rawValue = rawValue }
    public init(from d: Decoder) throws { rawValue = try d.singleValueContainer().decode(UUID.self) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(rawValue) }
}

/// Одна фиксация документа внутри вкладки (счётчик на стороне Swift).
/// Продвигается на каждый commit, кто бы навигацию ни инициировал.
/// Навигация внутри документа (pushState, якорь) эпоху НЕ меняет.
public struct DocumentEpoch: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: UInt64
    public init(rawValue: UInt64) { self.rawValue = rawValue }
    public init(from d: Decoder) throws { rawValue = try d.singleValueContainer().decode(UInt64.self) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(rawValue) }

    /// nil при переполнении: молчаливое обнуление нарушило бы монотонность.
    public func successor() -> DocumentEpoch? {
        let (value, overflow) = rawValue.addingReportingOverflow(1)
        return overflow ? nil : DocumentEpoch(rawValue: value)
    }
}

/// Случайный идентификатор экземпляра документа (создаётся страницей при documentStart).
public struct DocumentNonce: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(from d: Decoder) throws { rawValue = try d.singleValueContainer().decode(String.self) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(rawValue) }
}

public struct FrameID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let main = FrameID(rawValue: "main")
    public init(from d: Decoder) throws { rawValue = try d.singleValueContainer().decode(String.self) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(rawValue) }
}

public struct ElementLocalID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public init(from d: Decoder) throws { rawValue = try d.singleValueContainer().decode(String.self) }
    public func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(rawValue) }

    /// 1–64 символа: ASCII-буквы, цифры, '-' и '_'. Формат принадлежит модели, а не скрипту страницы.
    public static func isWellFormed(_ s: String) -> Bool {
        guard (1...64).contains(s.utf8.count) else { return false }
        return s.unicodeScalars.allSatisfy {
            ($0.value >= 48 && $0.value <= 57) || ($0.value >= 65 && $0.value <= 90) ||
            ($0.value >= 97 && $0.value <= 122) || $0 == "-" || $0 == "_"
        }
    }
}

extension DocumentNonce {
    /// Общий формат модели: 1–64 символа ASCII (буквы, цифры, '-', '_'). Страница выдаёт ровно 32 hex-символа (см. BrowserSnapshotPayload).
    public static func isWellFormed(_ s: String) -> Bool { ElementLocalID.isWellFormed(s) }
}
