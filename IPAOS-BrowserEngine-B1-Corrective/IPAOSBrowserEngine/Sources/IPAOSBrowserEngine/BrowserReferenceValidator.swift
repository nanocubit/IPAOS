import Foundation

public enum BrowserActionKind: String, Sendable {
    case read, click, type
    var requiresVisible: Bool { self != .read }
    var requiresEnabled: Bool { self != .read }
    var requiresEditable: Bool { self == .type }
}

public struct BrowserTabContext: Sendable, Equatable {
    public let tabID: BrowserTabID
    public let documentEpoch: DocumentEpoch
    public let documentNonce: DocumentNonce
    public let origin: BrowserOrigin?
    public init(
        tabID: BrowserTabID,
        documentEpoch: DocumentEpoch,
        documentNonce: DocumentNonce,
        origin: BrowserOrigin? = nil
    ) {
        self.tabID = tabID
        self.documentEpoch = documentEpoch
        self.documentNonce = documentNonce
        self.origin = origin
    }
}

public enum BrowserReferenceError: Error, Equatable, Sendable {
    case invalidAgeLimit
    case unsupportedFrame
    case wrongTab
    case staleDocumentEpoch
    case documentReplaced
    case originMismatch
    case originUnavailable
    case staleSnapshot
    case snapshotTimestampInvalid
    case snapshotExpired
    case elementMissing
    case duplicateElementID
    case elementNotVisible
    case elementDisabled
    case notEditable
    case sensitiveFieldBlocked
}

/// Подтверждает только прохождение Swift-проверки. НЕ доказывает, что элемент жив в DOM:
/// исполнитель обязан повторно разрешить ссылку на странице в том же JS-вызове, что и действие.
/// Намеренно не Codable: иначе значение можно подделать декодированием.
public struct ValidatedTarget: Sendable {
    public let reference: BrowserElementReference
    public let element: BrowserElement
    public let action: BrowserActionKind
    public var snapshotID: SnapshotID { reference.snapshotID }
    public var documentNonce: DocumentNonce { reference.documentNonce }

    fileprivate init(reference: BrowserElementReference, element: BrowserElement, action: BrowserActionKind) {
        self.reference = reference; self.element = element; self.action = action
    }
}

public enum BrowserReferenceValidator {
    /// Порядок проверок зафиксирован контрактом и проверяется тестами:
    /// invalidAgeLimit → unsupportedFrame → wrongTab → staleDocumentEpoch → documentReplaced →
    /// originUnavailable/originMismatch → staleSnapshot →
    /// snapshotTimestampInvalid → snapshotExpired → elementMissing → duplicateElementID →
    /// elementNotVisible → elementDisabled → notEditable → sensitiveFieldBlocked.
    public static func validate(
        _ reference: BrowserElementReference,
        against snapshot: BrowserSnapshot,
        context: BrowserTabContext,
        action: BrowserActionKind,
        now: Date = Date(),
        maxSnapshotAge: TimeInterval = 30
    ) throws -> ValidatedTarget {
        guard maxSnapshotAge.isFinite, maxSnapshotAge >= 0 else { throw BrowserReferenceError.invalidAgeLimit }
        guard reference.frameID == .main else { throw BrowserReferenceError.unsupportedFrame }
        guard reference.tabID == context.tabID, snapshot.tabID == context.tabID else {
            throw BrowserReferenceError.wrongTab
        }
        guard reference.documentEpoch == context.documentEpoch,
              snapshot.documentEpoch == context.documentEpoch else {
            throw BrowserReferenceError.staleDocumentEpoch
        }
        guard reference.documentNonce == context.documentNonce,
              snapshot.documentNonce == context.documentNonce else {
            throw BrowserReferenceError.documentReplaced
        }
        guard let snapshotOrigin = snapshot.origin else {
            throw BrowserReferenceError.originUnavailable
        }
        guard reference.origin == snapshotOrigin, context.origin == snapshotOrigin else {
            throw BrowserReferenceError.originMismatch
        }
        guard reference.snapshotID == snapshot.id else { throw BrowserReferenceError.staleSnapshot }
        let age = now.timeIntervalSince(snapshot.capturedAt)
        guard age >= 0 else { throw BrowserReferenceError.snapshotTimestampInvalid }
        guard age <= maxSnapshotAge else { throw BrowserReferenceError.snapshotExpired }

        let matches = snapshot.elements.filter { $0.id == reference.localID }
        guard let element = matches.first else { throw BrowserReferenceError.elementMissing }
        guard matches.count == 1 else { throw BrowserReferenceError.duplicateElementID }   // защита в глубину
        if action.requiresVisible && !element.isVisibleByStyle { throw BrowserReferenceError.elementNotVisible }
        if action.requiresEnabled && !element.isEnabled { throw BrowserReferenceError.elementDisabled }
        if action.requiresEditable && !element.isEditable { throw BrowserReferenceError.notEditable }
        if action == .type && element.isSensitive { throw BrowserReferenceError.sensitiveFieldBlocked }
        return ValidatedTarget(reference: reference, element: element, action: action)
    }
}
