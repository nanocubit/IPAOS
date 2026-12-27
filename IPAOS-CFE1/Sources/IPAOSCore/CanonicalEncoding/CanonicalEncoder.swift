import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

public enum CFEError: Error, Equatable, CaseIterable {
    case nonFiniteDecimal, dateOutOfRange, duplicateKeyAfterNFC, lengthOverflow, invalidInteger, invalidUUID, invalidBoolean, invalidValueType, invalidHex
}

/// Strict grammars shared with the Python reference; Swift's own parsers are more lenient
/// (e.g. Int64("+1") succeeds), so these are checked first.
public enum CFEStrictParse {
    public static func int64(_ s: String) throws -> Int64 {
        let u = Array(s.utf8)
        let neg = u.first == 0x2D
        let d = Array(u.dropFirst(neg ? 1 : 0))
        guard !d.isEmpty, d.count <= 19, d.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { throw CFEError.invalidInteger }
        if d[0] == 0x30 && (d.count > 1 || neg) { throw CFEError.invalidInteger }
        guard let v = Int64(s) else { throw CFEError.invalidInteger }
        return v
    }
    public static func uuid(_ s: String) throws -> UUID {
        let u = Array(s.utf8)
        guard u.count == 36 else { throw CFEError.invalidUUID }
        for (i, b) in u.enumerated() {
            if [8, 13, 18, 23].contains(i) { guard b == 0x2D else { throw CFEError.invalidUUID } }
            else {
                let hex = (b >= 0x30 && b <= 0x39) || (b >= 0x61 && b <= 0x66) || (b >= 0x41 && b <= 0x46)
                guard hex else { throw CFEError.invalidUUID }
            }
        }
        guard let id = UUID(uuidString: s) else { throw CFEError.invalidUUID }
        return id
    }
    /// Exactly 16 ASCII hex characters (either case): no prefix, sign, or whitespace.
    public static func hex64(_ s: String) throws -> UInt64 {
        let u = Array(s.utf8)
        let ok = u.count == 16 && u.allSatisfy {
            ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) || ($0 >= 0x41 && $0 <= 0x46)
        }
        guard ok, let v = UInt64(s, radix: 16) else { throw CFEError.invalidHex }
        return v
    }
    public static func bool(_ s: String) throws -> Bool {
        switch s { case "true": return true; case "false": return false; default: throw CFEError.invalidBoolean }
    }
}

public struct UnixMillis: Codable, Hashable, Sendable {
    public let value: Int64
    public init(value: Int64) { self.value = value }
    /// binary64 multiply by 1000, round ties-to-even, validate Int64 range.
    public init(secondsSince1970 s: Double) throws {
        guard s.isFinite else { throw CFEError.dateOutOfRange }
        let r = (s * 1000).rounded(.toNearestOrEven)
        guard r.isFinite, let v = Int64(exactly: r) else { throw CFEError.dateOutOfRange }
        self.value = v
    }
    public init(date: Date) throws { try self.init(secondsSince1970: date.timeIntervalSince1970) }
}

public enum CanonicalValue: Sendable, Equatable {
    case string(String), integer(Int64), decimal(Double), boolean(Bool)
    case date(UnixMillis), url(String), strings([String])
    case attachmentIDs([UUID]), entityID(String)
}

public extension CFEError {
    /// Stable wire names used by the fixture; independent of String(describing:).
    var code: String {
        switch self {
        case .nonFiniteDecimal: return "nonFiniteDecimal"
        case .dateOutOfRange: return "dateOutOfRange"
        case .duplicateKeyAfterNFC: return "duplicateKeyAfterNFC"
        case .lengthOverflow: return "lengthOverflow"
        case .invalidInteger: return "invalidInteger"
        case .invalidUUID: return "invalidUUID"
        case .invalidBoolean: return "invalidBoolean"
        case .invalidValueType: return "invalidValueType"
        case .invalidHex: return "invalidHex"
        }
    }
}

public struct CanonicalParameter: Sendable, Equatable {
    public let key: String
    public let value: CanonicalValue
    public init(key: String, value: CanonicalValue) { self.key = key; self.value = value }
}

public struct CanonicalBytes: Sendable, Equatable {
    public let bytes: [UInt8]
    fileprivate init(_ b: [UInt8]) { bytes = b }
}

public struct Fingerprint: Sendable, Hashable {
    public let digest: [UInt8]
    public static func sha256(_ c: CanonicalBytes) -> Fingerprint { Fingerprint(digest: Array(SHA256.hash(data: Data(c.bytes)))) }
    public var hex: String { digest.map { String(format: "%02x", $0) }.joined() }
}

public enum AttachmentOrder: UInt8, Sendable { case unordered = 0, ordered = 1 }
public enum CFECommandType: UInt8, Sendable {
    case research = 1, showTaskStatus = 2, continueResearch = 3, importAttachment = 4
}

public enum CanonicalEncoder {
    public static let version: UInt16 = 1

    static func u32(_ n: Int) throws -> [UInt8] {
        guard n >= 0, n <= Int(UInt32.max) else { throw CFEError.lengthOverflow }
        return withUnsafeBytes(of: UInt32(n).bigEndian, Array.init)
    }
    static func nfcBytes(_ s: String) -> [UInt8] {
        Array(s.precomposedStringWithCanonicalMapping.utf8)
    }
    static func str(_ s: String) throws -> [UInt8] {
        let b = nfcBytes(s); return try u32(b.count) + b
    }
    static func uuidBytes(_ u: UUID) -> [UInt8] { withUnsafeBytes(of: u.uuid, Array.init) }

    static func value(_ v: CanonicalValue) throws -> [UInt8] {
        switch v {
        case .string(let s): return [1] + (try str(s))
        case .integer(let i): return [2] + withUnsafeBytes(of: i.bigEndian, Array.init)
        case .decimal(let d):
            guard d.isFinite else { throw CFEError.nonFiniteDecimal }
            let x = d == 0 ? 0.0 : d
            return [3] + withUnsafeBytes(of: x.bitPattern.bigEndian, Array.init)
        case .boolean(let b): return [4, b ? 1 : 0]
        case .date(let m): return [5] + withUnsafeBytes(of: m.value.bigEndian, Array.init)
        case .url(let s): return [6] + (try str(s))
        case .strings(let a): return [7] + (try u32(a.count)) + (try a.flatMap { try str($0) })
        case .attachmentIDs(let a): return [8] + (try u32(a.count)) + a.flatMap(uuidBytes)
        case .entityID(let s): return [9] + (try str(s))
        }
    }

    public static func encode(
        type: CFECommandType,
        parameters: [CanonicalParameter],
        attachments: [UUID],
        order: AttachmentOrder
    ) throws -> CanonicalBytes {
        var entries: [(key: [UInt8], value: CanonicalValue)] = []
        for p in parameters { entries.append((nfcBytes(p.key), p.value)) }
        entries.sort { $0.key.lexicographicallyPrecedes($1.key) }
        for i in entries.indices.dropFirst() where entries[i].key == entries[i - 1].key {
            throw CFEError.duplicateKeyAfterNFC
        }
        var out: [UInt8] = Array("CFE".utf8)
        out += withUnsafeBytes(of: version.bigEndian, Array.init)
        out.append(type.rawValue)
        out += try u32(entries.count)
        for e in entries { out += try u32(e.key.count) + e.key + (try value(e.value)) }
        var ids = attachments.map(uuidBytes)
        if order == .unordered { ids.sort { $0.lexicographicallyPrecedes($1) } }
        out.append(order.rawValue)
        out += try u32(ids.count) + ids.flatMap { $0 }
        return CanonicalBytes(out)
    }
}
