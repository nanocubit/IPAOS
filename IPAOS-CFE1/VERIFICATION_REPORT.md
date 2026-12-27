# Verification report (v0.3)

Environment of the author: Python 3.12.14, unicodedata 15.0.0. No Swift toolchain was available.

| Check | Result |
|---|---|
| python3 Reference/cfe1_reference.py (35 vectors, 36 invalid, 25 date) | PASS, 0 failures |
| Fixture validator: 10 deliberate corruptions (duplicate id, unknown pair id, wrong pair length, identical pair, removed invalid case, unknown code, duplicate invalid id, wrong param type, bad sha, empty pair list) | all 10 detected |
| Strict hex64 (Python): 2 valid forms, 6 invalid forms | PASS |
| swift package dump-package | NOT RUN here (reported PASS by reviewer for v0.2 manifest) |
| swift build / swift test (Linux) | NOT RUN |
| swift test (macOS / Codemagic) | NOT RUN |
| Python and Swift cross-conformance | NOT CONFIRMED |

Run these to complete verification:
    python3 Reference/cfe1_reference.py Tests/IPAOSCoreTests/TestVectors/fingerprint-v1.json
    swift --version && swift package dump-package > /dev/null
    swift test

Status: Implementation pending.
