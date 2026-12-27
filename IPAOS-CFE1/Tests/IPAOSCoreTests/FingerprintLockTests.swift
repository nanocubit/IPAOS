import XCTest
import Foundation
@testable import IPAOSCore

// CFE-1 v1 mechanical freeze.
//
// Compatibility/cfe1-v1-fingerprint-lock.json pins the SHA-256
// fingerprints of the 35 canonical vectors verified for CFE-1 v1.
// It is a static contract file and must never be regenerated from the
// fixture inside tests: otherwise editing the fixture would silently
// move the control set with it, defeating the protection.
//
// Contract rules enforced here:
//   - every locked ID must be present in the fixture (deletion fails);
//   - the fixture's expected_sha256 must equal the locked value
//     (editing the expected fingerprint fails);
//   - the fingerprint recomputed from the declared input must equal
//     the locked value (changing a vector's content under its original
//     ID fails, even if the fixture hash was edited alongside it);
//   - adding new vectors to the fixture is allowed (new IDs may exist
//     outside the lock);
//   - changing the representation itself requires a new encoding
//     contract (CFE-2); historical canonical bytes and fingerprints
//     are never recomputed automatically.

private enum LPV: Decodable {
    case str(String), arr([String])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { self = .str(s); return }
        if let a = try? c.decode([String].self) { self = .arr(a); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "param value must be a string or an array of strings")
    }
}
private struct LParam: Decodable { let k: String; let t: String; let v: LPV }
private struct LInput: Decodable { let params: [LParam]; let attachments: [String] }
private struct LVector: Decodable {
    let vectorId: String; let fingerprintVersion: Int; let commandType: String
    let attachmentOrder: String; let expectedSha256: String; let input: LInput
}
private struct LFixture: Decodable { let vectors: [LVector] }
private struct FingerprintLock: Decodable {
    let encodingVersion: Int
    let hashAlgorithm: String
    let lockedVectorCount: Int
    let fingerprints: [String: String]
}

final class FingerprintLockTests: XCTestCase {

    private func loadLock() throws -> FingerprintLock {
        // Resolve the lock file relative to this source file so the test
        // works under `swift test`, Xcode and any working directory.
        let source = URL(fileURLWithPath: #filePath)                 // .../Tests/IPAOSCoreTests/FingerprintLockTests.swift
        let packageRoot = source
            .deletingLastPathComponent()                             // Tests/IPAOSCoreTests
            .deletingLastPathComponent()                             // Tests
            .deletingLastPathComponent()                             // package root
        let url = packageRoot
            .appendingPathComponent("Compatibility")
            .appendingPathComponent("cfe1-v1-fingerprint-lock.json")
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return try d.decode(FingerprintLock.self, from: Data(contentsOf: url))
    }

    private func loadFixture() throws -> LFixture {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "fingerprint-v1", withExtension: "json", subdirectory: "TestVectors"),
            "fingerprint-v1.json missing from test bundle")
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return try d.decode(LFixture.self, from: Data(contentsOf: url))
    }

    private func isLowerHex(_ s: String) -> Bool {
        s.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) }
    }

    private func commandType(_ s: String) throws -> CFECommandType {
        switch s {
        case "research": return .research
        case "showTaskStatus": return .showTaskStatus
        case "continueResearch": return .continueResearch
        case "importAttachment": return .importAttachment
        default: throw CFEError.invalidValueType
        }
    }

    private func value(_ p: LParam) throws -> CanonicalValue {
        func str() throws -> String {
            guard case .str(let s) = p.v else { throw CFEError.invalidValueType }
            return s
        }
        func arr() throws -> [String] {
            guard case .arr(let a) = p.v else { throw CFEError.invalidValueType }
            return a
        }
        switch p.t {
        case "string": return .string(try str())
        case "integer": return .integer(try CFEStrictParse.int64(try str()))
        case "decimal": return .decimal(Double(bitPattern: try CFEStrictParse.hex64(try str())))
        case "boolean": return .boolean(try CFEStrictParse.bool(try str()))
        case "date": return .date(UnixMillis(value: try CFEStrictParse.int64(try str())))
        case "url": return .url(try str())
        case "strings": return .strings(try arr())
        case "attachmentIDs": return .attachmentIDs(try arr().map(CFEStrictParse.uuid))
        case "entityID": return .entityID(try str())
        default: throw CFEError.invalidValueType
        }
    }

    private func params(_ a: [LParam]) throws -> [CanonicalParameter] {
        try a.map { CanonicalParameter(key: $0.k, value: try value($0)) }
    }

    // Lock file self-check: schema and strict lowercase hex64 values.
    func testLockFileIntegrity() throws {
        let lock = try loadLock()
        XCTAssertEqual(lock.encodingVersion, 1, "encoding_version")
        XCTAssertEqual(lock.hashAlgorithm, "SHA-256", "hash_algorithm")
        XCTAssertEqual(lock.lockedVectorCount, 35, "CFE-1 v1 locks exactly 35 vectors")
        XCTAssertEqual(lock.fingerprints.count, lock.lockedVectorCount, "locked_vector_count vs entries")
        for (id, fp) in lock.fingerprints {
            XCTAssertEqual(fp.count, 64, "\(id): fingerprint length")
            XCTAssertTrue(isLowerHex(fp), "\(id): fingerprint not strict lowercase hex64")
        }
    }

    // Deleting a locked vector from the fixture must fail the build.
    func testAllLockedIDsPresent() throws {
        let lock = try loadLock()
        let f = try loadFixture()
        let ids = Set(f.vectors.map(\.vectorId))
        for id in lock.fingerprints.keys {
            XCTAssertTrue(ids.contains(id),
                          "CFE-1 freeze violation: locked vector \(id) was removed from the fixture")
        }
    }

    // Editing a locked vector (expected fingerprint or input content
    // under the original ID) must fail the build. Recomputation from
    // the declared input makes the check independent of the fixture's
    // stored expected_sha256.
    func testLockedFingerprintsAreFrozen() throws {
        let lock = try loadLock()
        let f = try loadFixture()
        let byId = Dictionary(f.vectors.map { ($0.vectorId, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, locked) in lock.fingerprints {
            let v = try XCTUnwrap(byId[id], "locked vector \(id) missing from fixture")
            XCTAssertEqual(v.expectedSha256, locked,
                           "\(id): expected_sha256 diverges from the frozen CFE-1 v1 contract")
            let att = try v.input.attachments.map(CFEStrictParse.uuid)
            let order: AttachmentOrder
            switch v.attachmentOrder {
            case "ordered": order = .ordered
            case "unordered": order = .unordered
            default: XCTFail("\(id): bad attachment_order"); continue
            }
            let c = try CanonicalEncoder.encode(type: commandType(v.commandType), parameters: params(v.input.params),
                                                attachments: att, order: order)
            XCTAssertEqual(Fingerprint.sha256(c).hex, locked,
                           "\(id): recomputed fingerprint diverges from the frozen CFE-1 v1 contract")
        }
    }

    // Adding new vectors to the fixture is allowed: extra IDs outside
    // the lock must not fail any lock test.
    func testFixtureMayExtendBeyondLock() throws {
        let lock = try loadLock()
        let f = try loadFixture()
        XCTAssertGreaterThanOrEqual(f.vectors.count, lock.lockedVectorCount,
                                    "fixture lost vectors relative to the lock")
        XCTAssertEqual(Set(f.vectors.map(\.vectorId)).count, f.vectors.count,
                       "duplicate vector_id in fixture")
    }
}
