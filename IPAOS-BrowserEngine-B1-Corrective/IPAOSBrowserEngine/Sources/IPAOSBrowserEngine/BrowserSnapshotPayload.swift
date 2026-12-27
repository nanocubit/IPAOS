import Foundation

/// Разбор JSON, который возвращает скрипт страницы. Данные считаются недоверенными:
/// размер ограничивается до декодирования, поля проверяются строго, некорректные элементы отбрасываются и учитываются.
/// Не зависит от WebKit, поэтому тестируется на Linux.
///
/// Контракт (ключи совпадают с моделью Swift):
///   верхний уровень: documentNonce, url, title, elements, truncated, candidateCount,
///                    framesObserved, shadowRootsVisited, scanTruncated
///   элемент: id, role, rawRole, name, text, href, inputType, availability{nativeDisabled,ariaDisabled,inert},
///            visibleByStyle, editable, inEditableRegion, sensitive, rect
struct BrowserSnapshotPayload: Decodable {
    // Жёсткие пределы. Скрипт страницы применяет те же или более строгие ограничения.
    static let maxPayloadBytes = 8 * 1024 * 1024
    static let maxElements = 1_500
    static let maxTextLength = 500
    static let maxHrefLength = 2_048
    static let maxURLLength = 2_048
    static let maxRoleLength = 64
    static let maxInputTypeLength = 32
    static let maxCounter = 50_000
    static let maxCoordinate = 1_000_000.0
    static let nonceLength = 32

    struct RawRect: Decodable { let x: Double; let y: Double; let width: Double; let height: Double }

    struct RawElement: Decodable {
        let id: String
        let role: String
        let rawRole: String
        let name: String
        let text: String?
        let href: String?
        let inputType: String?
        let availability: BrowserElementAvailability
        let visibleByStyle: Bool
        let editable: Bool
        let inEditableRegion: Bool
        let sensitive: Bool
        let rect: RawRect?

        /// Элемент с нарушением пределов отбрасывается и учитывается в limitations.
        var isAcceptable: Bool {
            guard ElementLocalID.isWellFormed(id),
                  role.utf8.count <= BrowserSnapshotPayload.maxRoleLength,
                  rawRole.utf8.count <= BrowserSnapshotPayload.maxRoleLength,
                  (inputType?.utf8.count ?? 0) <= BrowserSnapshotPayload.maxInputTypeLength else { return false }
            if let r = rect {
                let m = BrowserSnapshotPayload.maxCoordinate
                for v in [r.x, r.y, r.width, r.height] where !(v.isFinite && abs(v) <= m) { return false }
            }
            return true
        }
    }

    /// Некорректный элемент не ломает весь снимок, но учитывается в limitations.
    struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    let documentNonce: String
    let url: String
    let title: String
    let elements: [Lossy<RawElement>]
    let truncated: Bool
    let candidateCount: Int
    let framesObserved: Int
    let shadowRootsVisited: Int
    let scanTruncated: Bool

    static func decode(_ data: Data) throws -> BrowserSnapshotPayload {
        guard data.count <= maxPayloadBytes else { throw BrowserAdapterError.invalidSnapshotPayload }
        do { return try JSONDecoder().decode(BrowserSnapshotPayload.self, from: data) }
        catch { throw BrowserAdapterError.invalidSnapshotPayload }
    }

    /// Nonce страницы: ровно 32 символа [0-9a-f] (16 случайных байт).
    static func isPageNonce(_ s: String) -> Bool {
        s.utf8.count == nonceLength && s.utf8.allSatisfy { ($0 >= 48 && $0 <= 57) || ($0 >= 97 && $0 <= 102) }
    }

    /// Ошибки инвариантов модели (BrowserSnapshotError) пробрасываются без преобразования.
    func makeSnapshot(
        id: SnapshotID, tabID: BrowserTabID, documentEpoch: DocumentEpoch, capturedAt: Date = Date()
    ) throws -> BrowserSnapshot {
        let counters = [candidateCount, framesObserved, shadowRootsVisited]
        guard Self.isPageNonce(documentNonce),
              url.utf8.count <= Self.maxURLLength,
              elements.count <= Self.maxElements,
              counters.allSatisfy({ (0...Self.maxCounter).contains($0) }),
              let pageURL = URL(string: url) else {
            throw BrowserAdapterError.invalidSnapshotPayload
        }
        let accepted = elements.compactMap(\.value).filter(\.isAcceptable)
        let mapped = accepted.map { raw in
            BrowserElement(
                id: ElementLocalID(rawValue: raw.id),
                role: BrowserElementRole(rawValue: raw.role) ?? .unknown,
                rawRole: raw.rawRole,
                accessibleName: Self.clamp(raw.name),
                text: raw.text.map(Self.clamp),
                href: raw.href.flatMap { $0.utf8.count <= Self.maxHrefLength ? $0 : nil },
                inputType: raw.inputType,
                availability: raw.availability,
                isVisibleByStyle: raw.visibleByStyle,
                isEditable: raw.editable,
                isInEditableRegion: raw.inEditableRegion,
                isSensitive: raw.sensitive,
                boundingBox: raw.rect.map { BrowserRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) })
        }
        return try BrowserSnapshot(
            id: id, tabID: tabID, documentEpoch: documentEpoch,
            documentNonce: DocumentNonce(rawValue: documentNonce), url: pageURL,
            capturedAt: capturedAt, title: Self.clamp(title), elements: mapped, truncated: truncated,
            limitations: BrowserSnapshotLimitations(
                framesObservedNotInspected: framesObserved, shadowRootsVisited: shadowRootsVisited,
                scanTruncated: scanTruncated, candidateCount: candidateCount,
                elementsDroppedOnDecode: elements.count - accepted.count))
    }

    private static func clamp(_ s: String) -> String { String(s.prefix(maxTextLength)) }
}
