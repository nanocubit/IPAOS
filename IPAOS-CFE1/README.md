# IPAOS-CFE1 (status: Implementation pending)

Contents
- Package.swift, Sources/IPAOSCore/CanonicalEncoding/CanonicalEncoder.swift
- Tests/IPAOSCoreTests/GoldenVectorTests.swift
- Tests/IPAOSCoreTests/TestVectors/fingerprint-v1.json (35 vectors, 36 invalid inputs, 25 date vectors; params are arrays so duplicate keys survive; integers/dates/booleans are strings)
- Reference/cfe1_reference.py (independent Python reference)

Strict grammars (identical in Python and Swift)
- int64: 0 | -?[1-9][0-9]{0,18}, ASCII digits only, no '+', no leading zeros, no "-0", range-checked
- uuid: hyphenated 8-4-4-4-12, hex digits, case-insensitive; braces/urn/no-hyphen forms rejected
- boolean (fixture): "true" | "false"
- date conversion: finite x, finite x*1000, round ties-to-even, Int64 range

Run
- python3 Reference/cfe1_reference.py Tests/IPAOSCoreTests/TestVectors/fingerprint-v1.json
- swift test

Verified by author: Python reference only (see VERIFICATION_REPORT.md).
NOT verified: Swift compilation, swift-crypto resolution, any Swift test run (Linux or Apple).
Known gaps: Unicode baseline diagnostics not implemented.

See CHANGELOG.md, VERIFICATION_REPORT.md, codemagic.yaml.
hex64 grammar: exactly 16 ASCII hex characters, either case.
