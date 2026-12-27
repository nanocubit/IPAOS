import Foundation

/// Разбор JSON, который возвращает скрипт страницы. Данные страницы недоверенные:
/// всё проверяется и ограничивается здесь и в инвариантах BrowserSnapshot.
/// Не зависит от WebKit, поэтому тестируется на Linux.
///
/// Контракт (ключи совпадают с моделью Swift):
///   верхний уровень: documentNonce, url, title, elements, truncated, candidateCount,
///                    framesObserved, shadowRootsVisited, scanTruncated
///   элемент: id, role, rawRole, name, text, href, inputType, availability{nativeDisabled,ariaDisabled,inert},
///            visibleByStyle, editable, inEditableRegion, sensitive, rect
struct BrowserSnapshotPayload: Decodable {
    static let maxElements = 1_500
    static let maxTextLength = 500
    static let maxHrefLength = 2_048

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
        do { return try JSONDecoder().decode(BrowserSnapshotPayload.self, from: data) }
        catch { throw BrowserAdapterError.invalidSnapshotPayload }
    }

    /// Ошибки инвариантов модели (BrowserSnapshotError) пробрасываются без преобразования.
    func makeSnapshot(
        id: SnapshotID, tabID: BrowserTabID, documentEpoch: DocumentEpoch, capturedAt: Date = Date()
    ) throws -> BrowserSnapshot {
        guard elements.count <= Self.maxElements, let pageURL = URL(string: url) else {
            throw BrowserAdapterError.invalidSnapshotPayload
        }
        let decoded = elements.compactMap(\.value)
        let mapped = decoded.map { raw in
            BrowserElement(
                id: ElementLocalID(rawValue: raw.id),
                role: BrowserElementRole(rawValue: raw.role) ?? .unknown,
                rawRole: raw.rawRole,
                accessibleName: Self.clamp(raw.name),
                text: raw.text.map(Self.clamp),
                href: raw.href.flatMap { $0.count <= Self.maxHrefLength ? $0 : nil },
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
                elementsDroppedOnDecode: elements.count - decoded.count))
    }

    private static func clamp(_ s: String) -> String { String(s.prefix(maxTextLength)) }
}
