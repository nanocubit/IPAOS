import XCTest
import Foundation
@testable import IPAOSCore

private enum PV: Decodable {
    case str(String), arr([String])
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { self = .str(s); return }
        if let a = try? c.decode([String].self) { self = .arr(a); return }
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "param value must be a string or an array of strings")
    }
}
private struct Param: Decodable { let k: String; let t: String; let v: PV }
private struct Input: Decodable { let params: [Param]; let attachments: [String] }
private struct Vector: Decodable {
    let vectorId: String; let fingerprintVersion: Int; let commandType: String
    let attachmentOrder: String; let canonicalBytesHex: String; let expectedSha256: String; let input: Input
}
private struct Invalid: Decodable { let id: String; let params: [Param]; let attachments: [String]?; let expected: String }
private struct DateVec: Decodable { let inputBitsHex: String; let inputRepr: String; let expected: String }
private struct Counts: Decodable { let vectors: Int; let invalidInputs: Int; let dateConversionVectors: Int }
private struct Fixture: Decodable {
    let cfe: String
    let unicodeBaseline: String
    let equalPairs: [[String]]
    let distinctPairs: [[String]]
    let vectors: [Vector]
    let invalidInputs: [Invalid]
    let dateConversionVectors: [DateVec]
    let expectedCounts: Counts
}

final class GoldenVectorTests: XCTestCase {
    private func loadFixture() throws -> Fixture {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: "fingerprint-v1", withExtension: "json", subdirectory: "TestVectors"),
            "fingerprint-v1.json missing from test bundle")
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return try d.decode(Fixture.self, from: Data(contentsOf: url))
    }

    private func hexString(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined() }
    private func isLowerHex(_ s: String) -> Bool { s.utf8.allSatisfy { ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x61 && $0 <= 0x66) } }

    private func commandType(_ s: String) throws -> CFECommandType {
        switch s {
        case "research": return .research
        case "showTaskStatus": return .showTaskStatus
        case "continueResearch": return .continueResearch
        case "importAttachment": return .importAttachment
        default: throw CFEError.invalidValueType
        }
    }

    private func value(_ p: Param) throws -> CanonicalValue {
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

    private func params(_ a: [Param]) throws -> [CanonicalParameter] {
        try a.map { CanonicalParameter(key: $0.k, value: try value($0)) }
    }

    func testFixtureIntegrity() throws {
        let f = try loadFixture()
        XCTAssertEqual(f.cfe, "CFE-1")
        XCTAssertEqual(f.unicodeBaseline, "15.0.0")
        XCTAssertEqual(f.vectors.count, f.expectedCounts.vectors, "vector count")
        XCTAssertEqual(f.invalidInputs.count, f.expectedCounts.invalidInputs, "invalid input count")
        XCTAssertEqual(f.dateConversionVectors.count, f.expectedCounts.dateConversionVectors, "date vector count")

        let ids = f.vectors.map(\.vectorId)
        XCTAssertEqual(Set(ids).count, ids.count, "duplicate vector_id")
        for v in f.vectors {
            XCTAssertEqual(v.fingerprintVersion, 1, v.vectorId)
            XCTAssertEqual(v.expectedSha256.utf8.count, 64, v.vectorId)
            XCTAssertTrue(isLowerHex(v.expectedSha256), "\(v.vectorId): expected_sha256 not lowercase hex")
            XCTAssertTrue(v.canonicalBytesHex.utf8.count % 2 == 0 && isLowerHex(v.canonicalBytesHex), "\(v.vectorId): bad canonical_bytes_hex")
        }
        XCTAssertFalse(f.equalPairs.isEmpty, "equal_pairs empty")
        XCTAssertFalse(f.distinctPairs.isEmpty, "distinct_pairs empty")
        for (name, pairs) in [("equal_pairs", f.equalPairs), ("distinct_pairs", f.distinctPairs)] {
            for p in pairs {
                XCTAssertEqual(p.count, 2, "\(name): pair length \(p)")
                guard p.count == 2 else { continue }
                XCTAssertNotEqual(p[0], p[1], "\(name): identical ids \(p)")
                for id in p { XCTAssertTrue(ids.contains(id), "\(name): unknown vector id \(id)") }
            }
        }
        let iids = f.invalidInputs.map(\.id)
        XCTAssertEqual(Set(iids).count, iids.count, "duplicate invalid-input id")
        let known = Set(CFEError.allCases.map(\.code))
        for x in f.invalidInputs { XCTAssertTrue(known.contains(x.expected), "\(x.id): unknown expected code \(x.expected)") }
        for x in f.dateConversionVectors {
            XCTAssertTrue(["REJECT", "INVALID_HEX"].contains(x.expected) || (try? CFEStrictParse.int64(x.expected)) != nil,
                          "date vector \(x.inputRepr): bad expected \(x.expected)")
        }
    }

    func testGoldenVectors() throws {
        let f = try loadFixture()
        var hashes: [String: String] = [:]
        for v in f.vectors {
            let att = try v.input.attachments.map(CFEStrictParse.uuid)
            let order: AttachmentOrder
            switch v.attachmentOrder {
            case "ordered": order = .ordered
            case "unordered": order = .unordered
            default: XCTFail("\(v.vectorId): bad attachment_order"); continue
            }
            let c = try CanonicalEncoder.encode(type: commandType(v.commandType), parameters: params(v.input.params),
                                                attachments: att, order: order)
            XCTAssertEqual(hexString(c.bytes), v.canonicalBytesHex, "\(v.vectorId): canonical bytes")
            let h = Fingerprint.sha256(c).hex
            XCTAssertEqual(h, v.expectedSha256, "\(v.vectorId): sha256")
            hashes[v.vectorId] = h
        }
        for p in f.equalPairs where p.count == 2 {
            let a = try XCTUnwrap(hashes[p[0]], "no hash for \(p[0])")
            let b = try XCTUnwrap(hashes[p[1]], "no hash for \(p[1])")
            XCTAssertEqual(a, b, "equal pair \(p)")
        }
        for p in f.distinctPairs where p.count == 2 {
            let a = try XCTUnwrap(hashes[p[0]], "no hash for \(p[0])")
            let b = try XCTUnwrap(hashes[p[1]], "no hash for \(p[1])")
            XCTAssertNotEqual(a, b, "distinct pair \(p)")
        }
    }

    func testInvalidInputs() throws {
        for x in try loadFixture().invalidInputs {
            do {
                let att = try (x.attachments ?? []).map(CFEStrictParse.uuid)
                _ = try CanonicalEncoder.encode(type: .research, parameters: params(x.params), attachments: att, order: .unordered)
                XCTFail("\(x.id): accepted, expected \(x.expected)")
            } catch let e as CFEError {
                XCTAssertEqual(e.code, x.expected, x.id)
            } catch {
                XCTFail("\(x.id): unexpected non-CFE error \(error)")
            }
        }
    }

    func testDateConversionVectors() throws {
        for v in try loadFixture().dateConversionVectors {
            let label = "\(v.inputRepr) [\(v.inputBitsHex)]"
            let bits: UInt64
            do { bits = try CFEStrictParse.hex64(v.inputBitsHex) }
            catch {
                XCTAssertEqual(v.expected, "INVALID_HEX", label)
                continue
            }
            XCTAssertNotEqual(v.expected, "INVALID_HEX", "\(label): hex was accepted")
            let x = Double(bitPattern: bits)
            if v.expected == "REJECT" {
                XCTAssertThrowsError(try UnixMillis(secondsSince1970: x), label) {
                    XCTAssertEqual(($0 as? CFEError)?.code, "dateOutOfRange", label)
                }
            } else {
                let want = try CFEStrictParse.int64(v.expected)
                XCTAssertEqual(try UnixMillis(secondsSince1970: x).value, want, label)
            }
        }
    }

    func testLengthOverflowIsRejected() {
        #if arch(x86_64) || arch(arm64)
        XCTAssertThrowsError(try CanonicalEncoder.u32(Int(UInt32.max) + 1)) { XCTAssertEqual($0 as? CFEError, .lengthOverflow) }
        XCTAssertNoThrow(try CanonicalEncoder.u32(Int(UInt32.max)))
        #endif
        XCTAssertThrowsError(try CanonicalEncoder.u32(-1))
    }

    func testStrictGrammars() throws {
        XCTAssertEqual(try CFEStrictParse.int64("0"), 0)
        XCTAssertEqual(try CFEStrictParse.int64("-9223372036854775808"), Int64.min)
        XCTAssertEqual(try CFEStrictParse.int64("9223372036854775807"), Int64.max)
        for bad in ["+1", "", "-", "007", "-0", " 1", "1 ", "\u{0661}", "1.0", "1e3", "9223372036854775808"] {
            XCTAssertThrowsError(try CFEStrictParse.int64(bad), "int64 \(bad.debugDescription)")
        }
        XCTAssertEqual(try CFEStrictParse.hex64("3ff0000000000000"), 0x3ff0000000000000)
        XCTAssertEqual(try CFEStrictParse.hex64("3FF0000000000000"), 0x3ff0000000000000)
        for bad in ["3ff", "0x3ff0000000000000", " 3ff000000000000", "3ff0 00000000000", "+3ff000000000000",
                    "3ff00000000000000", "", "\u{FF13}ff0000000000000"] {
            XCTAssertThrowsError(try CFEStrictParse.hex64(bad), "hex64 \(bad.debugDescription)")
        }
        XCTAssertNoThrow(try CFEStrictParse.uuid("00000000-0000-0000-0000-00000000000A"))
        for bad in ["00000000000000000000000000000001", "{00000000-0000-0000-0000-000000000001}", ""] {
            XCTAssertThrowsError(try CFEStrictParse.uuid(bad), "uuid \(bad.debugDescription)")
        }
    }
}
