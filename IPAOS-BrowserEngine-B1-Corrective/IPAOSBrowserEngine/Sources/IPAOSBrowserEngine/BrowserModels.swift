import Foundation

public enum BrowserElementRole: String, Codable, Sendable {
    case link, button, textbox, searchbox, checkbox, radio, combobox
    case option, heading, image, list, listitem, navigation, main
    case form, table, row, cell, generic
    case spinbutton, slider, tab, menuitem
    case unknown

    /// Неизвестная строка не ломает декодирование сохранённого снимка.
    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        self = BrowserElementRole(rawValue: s) ?? .unknown
    }
}

public struct BrowserRect: Codable, Sendable, Equatable {
    public let x: Double, y: Double, width: Double, height: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }
}

/// Три разных свойства. Единственный источник «доступен ли элемент»: isActionable.
public struct BrowserElementAvailability: Codable, Sendable, Equatable {
    public let nativeDisabled: Bool
    public let ariaDisabled: Bool
    public let inert: Bool
    public init(nativeDisabled: Bool, ariaDisabled: Bool, inert: Bool) {
        self.nativeDisabled = nativeDisabled; self.ariaDisabled = ariaDisabled; self.inert = inert
    }
    public var isActionable: Bool { !(nativeDisabled || ariaDisabled || inert) }
}

public struct BrowserElement: Codable, Sendable, Identifiable, Equatable {
    public let id: ElementLocalID
    public let role: BrowserElementRole
    /// Исходная роль со страницы (например "spinbutton", "presentation").
    public let rawRole: String
    public let accessibleName: String
    public let text: String?
    public let href: String?
    public let inputType: String?
    public let availability: BrowserElementAvailability
    /// Только стили и размер; НЕ учитывает перекрытие, aria-hidden, inert, прокрутку.
    public let isVisibleByStyle: Bool
    /// Допустимая цель ввода: текстовое поле или editing host. Не означает «внутри редактора».
    public let isEditable: Bool
    /// Находится внутри редактируемой области (наследуется); права вводить текст не даёт.
    public let isInEditableRegion: Bool
    /// Пароли, одноразовые коды, платёжные поля: агент не вводит и не читает значения.
    public let isSensitive: Bool
    public let boundingBox: BrowserRect?
    /// Производное свойство: не хранится и не сериализуется.
    public var isEnabled: Bool { availability.isActionable }

    public init(
        id: ElementLocalID, role: BrowserElementRole, rawRole: String? = nil, accessibleName: String,
        text: String? = nil, href: String? = nil, inputType: String? = nil,
        availability: BrowserElementAvailability, isVisibleByStyle: Bool,
        isEditable: Bool, isInEditableRegion: Bool = false, isSensitive: Bool = false,
        boundingBox: BrowserRect? = nil
    ) {
        self.id = id; self.role = role; self.rawRole = rawRole ?? role.rawValue
        self.accessibleName = accessibleName; self.text = text; self.href = href
        self.inputType = inputType; self.availability = availability
        self.isVisibleByStyle = isVisibleByStyle; self.isEditable = isEditable
        self.isInEditableRegion = isInEditableRegion; self.isSensitive = isSensitive
        self.boundingBox = boundingBox
    }

    /// Удобный инициализатор (тесты, простые случаи).
    public init(
        id: ElementLocalID, role: BrowserElementRole, rawRole: String? = nil, accessibleName: String,
        text: String? = nil, href: String? = nil, inputType: String? = nil,
        isEnabled: Bool, isVisibleByStyle: Bool, isEditable: Bool, isInEditableRegion: Bool = false,
        isSensitive: Bool = false, boundingBox: BrowserRect? = nil
    ) {
        self.init(
            id: id, role: role, rawRole: rawRole, accessibleName: accessibleName, text: text, href: href,
            inputType: inputType,
            availability: BrowserElementAvailability(nativeDisabled: !isEnabled, ariaDisabled: false, inert: false),
            isVisibleByStyle: isVisibleByStyle, isEditable: isEditable,
            isInEditableRegion: isInEditableRegion, isSensitive: isSensitive, boundingBox: boundingBox)
    }
}

public struct BrowserSnapshotLimitations: Codable, Sendable, Equatable {
    /// iframe/frame, замеченные в просканированном DOM. Не гарантирует, что найдены все, и не означает проверку содержимого.
    public let framesObservedNotInspected: Int
    public let shadowRootsVisited: Int
    public let scanTruncated: Bool
    public let candidateCount: Int
    public let elementsDroppedOnDecode: Int
    public let nameAlgorithm: String
    public let textAlgorithm: String
    /// Свойство механизма, не счётчик: закрытые shadow roots не обнаруживаются, их содержимое отсутствует молча.
    public let closedShadowRootsSupported: Bool

    public init(
        framesObservedNotInspected: Int, shadowRootsVisited: Int, scanTruncated: Bool,
        candidateCount: Int, elementsDroppedOnDecode: Int,
        nameAlgorithm: String = "bounded-heuristic-v2", textAlgorithm: String = "text-nodes-bounded-v1",
        closedShadowRootsSupported: Bool = false
    ) {
        self.framesObservedNotInspected = framesObservedNotInspected
        self.shadowRootsVisited = shadowRootsVisited; self.scanTruncated = scanTruncated
        self.candidateCount = candidateCount; self.elementsDroppedOnDecode = elementsDroppedOnDecode
        self.nameAlgorithm = nameAlgorithm; self.textAlgorithm = textAlgorithm
        self.closedShadowRootsSupported = closedShadowRootsSupported
    }
}

public struct BrowserElementReference: Hashable, Codable, Sendable {
    public let tabID: BrowserTabID
    public let documentEpoch: DocumentEpoch
    public let documentNonce: DocumentNonce
    public let snapshotID: SnapshotID
    public let frameID: FrameID
    public let origin: BrowserOrigin?
    public let localID: ElementLocalID

    public init(
        tabID: BrowserTabID, documentEpoch: DocumentEpoch, documentNonce: DocumentNonce,
        snapshotID: SnapshotID, frameID: FrameID = .main, origin: BrowserOrigin? = nil,
        localID: ElementLocalID
    ) {
        self.tabID = tabID; self.documentEpoch = documentEpoch; self.documentNonce = documentNonce
        self.snapshotID = snapshotID; self.frameID = frameID; self.origin = origin; self.localID = localID
    }
}

public enum BrowserSnapshotError: Error, Equatable, Sendable {
    case duplicateElementID, elementNotInSnapshot, invalidElementID, invalidURL, emptyNonce, invalidNonce
}

public struct BrowserSnapshot: Codable, Sendable, Identifiable {
    public let id: SnapshotID
    public let tabID: BrowserTabID
    public let documentEpoch: DocumentEpoch
    public let documentNonce: DocumentNonce
    public var origin: BrowserOrigin? { BrowserOrigin(url: url) }
    public let url: URL
    public let capturedAt: Date
    public let title: String
    public let elements: [BrowserElement]
    public let truncated: Bool
    public let limitations: BrowserSnapshotLimitations

    public init(
        id: SnapshotID = SnapshotID(), tabID: BrowserTabID, documentEpoch: DocumentEpoch,
        documentNonce: DocumentNonce, url: URL, capturedAt: Date = Date(), title: String,
        elements: [BrowserElement], truncated: Bool,
        limitations: BrowserSnapshotLimitations = BrowserSnapshotLimitations(
            framesObservedNotInspected: 0, shadowRootsVisited: 0, scanTruncated: false,
            candidateCount: 0, elementsDroppedOnDecode: 0)
    ) throws {
        try Self.requireValid(elements: elements, url: url, nonce: documentNonce)
        self.id = id; self.tabID = tabID; self.documentEpoch = documentEpoch
        self.documentNonce = documentNonce; self.url = url; self.capturedAt = capturedAt
        self.title = title; self.elements = elements; self.truncated = truncated
        self.limitations = limitations
    }

    private enum CodingKeys: String, CodingKey {
        case id, tabID, documentEpoch, documentNonce, url, capturedAt, title, elements, truncated, limitations
    }

    /// Декодирование не обходит инварианты конструктора.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let elements = try c.decode([BrowserElement].self, forKey: .elements)
        let url = try c.decode(URL.self, forKey: .url)
        let nonce = try c.decode(DocumentNonce.self, forKey: .documentNonce)
        try Self.requireValid(elements: elements, url: url, nonce: nonce)
        self.elements = elements; self.url = url; self.documentNonce = nonce
        id = try c.decode(SnapshotID.self, forKey: .id)
        tabID = try c.decode(BrowserTabID.self, forKey: .tabID)
        documentEpoch = try c.decode(DocumentEpoch.self, forKey: .documentEpoch)
        capturedAt = try c.decode(Date.self, forKey: .capturedAt)
        title = try c.decode(String.self, forKey: .title)
        truncated = try c.decode(Bool.self, forKey: .truncated)
        limitations = try c.decode(BrowserSnapshotLimitations.self, forKey: .limitations)
    }

    private static func requireValid(elements: [BrowserElement], url: URL, nonce: DocumentNonce) throws {
        guard !nonce.rawValue.isEmpty else { throw BrowserSnapshotError.emptyNonce }
        guard DocumentNonce.isWellFormed(nonce.rawValue) else { throw BrowserSnapshotError.invalidNonce }
        guard BrowserURLPolicy.isAllowed(url) else { throw BrowserSnapshotError.invalidURL }
        var seen = Set<ElementLocalID>()
        for e in elements {
            guard ElementLocalID.isWellFormed(e.id.rawValue) else { throw BrowserSnapshotError.invalidElementID }
            guard seen.insert(e.id).inserted else { throw BrowserSnapshotError.duplicateElementID }
        }
    }

    /// Ссылку можно построить только на элемент, полностью совпадающий с элементом снимка.
    public func reference(to element: BrowserElement) throws -> BrowserElementReference {
        guard elements.contains(where: { $0 == element }) else { throw BrowserSnapshotError.elementNotInSnapshot }
        return BrowserElementReference(
            tabID: tabID, documentEpoch: documentEpoch, documentNonce: documentNonce,
            snapshotID: id, origin: origin, localID: element.id)
    }
}

public enum LiveElementStatus: String, Codable, Sendable {
    case connected, detached, unknown, snapshotReplaced
}

/// Результат проверки элемента на странице (только чтение).
public struct LiveElementProbe: Codable, Sendable, Equatable {
    public let status: LiveElementStatus
    public let documentNonce: DocumentNonce
    public let availability: BrowserElementAvailability?
    public let isVisibleByStyle: Bool?
    public var isEnabled: Bool? { availability?.isActionable }
}

public enum BrowserAdapterState: Equatable, Sendable {
    case live, processTerminated, recovering, epochExhausted, grantInvalid, closed
}

public enum BrowserAdapterError: Error, Equatable, Sendable {
    case unsupportedURLScheme
    case blockedByPolicy
    case processTerminated
    case recoveryInProgress
    case epochExhausted
    case grantInvalid
    case adapterClosed
    case navigationInProgress
    case navigationRejected
    case navigationTimedOut
    case navigationRaced
    case navigationSuperseded
    case documentReplaced
    case snapshotScriptUnavailable
    case snapshotScriptInstallFailed(String?)
    case invalidSnapshotPayload
    case staleTarget
    case invalidLoadTimeout
}
