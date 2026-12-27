# Changelog

## v0.3 (this revision)
- HEX: strict `hex64` (exactly 16 ASCII hex chars, either case; no prefix/sign/space/non-ASCII) in Swift (`CFEStrictParse.hex64`) and Python (`parse_hex64`); new error `invalidHex`. Applied to decimal parameters and to date-vector inputs.
- Fixture: date `expected` values are strings ("REJECT", "INVALID_HEX", or an Int64 string); +10 date vectors (uppercase hex, 9 invalid-hex forms); +8 decimal invalid-hex inputs. Totals: 35 vectors, 36 invalid inputs, 25 date vectors.
- Fixture integrity (Swift and Python): unique vector_id; all ids in equal/distinct pairs exist; pairs have length 2 and distinct members; pair lists non-empty; declared counts match; unique invalid ids; known expected codes; sha256 and canonical bytes are lowercase hex; fingerprint_version == 1.
- No more nil == nil: pair comparison unwraps both hashes with diagnostics.
- Swift tests decode the fixture with Codable (strict types, descriptive decoding errors) instead of `as!`/force unwraps; every assertion carries a vector/case id.
- Python reference validates fixture structure before running and exits 2 on a malformed fixture.
- Added `codemagic.yaml` (macOS workflow, not run).

## v0.2
- `[CanonicalParameter]` instead of Dictionary; strict int64/uuid/boolean grammars; `invalidValueType`; `CanonicalBytes` / `Fingerprint` API split; `CFEError.code`.
