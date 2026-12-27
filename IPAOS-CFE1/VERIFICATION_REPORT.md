# Verification report (v0.3)

Scope: CFE-1 v1 canonical encoding (`Sources/IPAOSCore/CanonicalEncoding/`) and its mechanical freeze (`Compatibility/cfe1-v1-fingerprint-lock.json`).

Environments:
- Reference: Python 3.12.16, unicodedata 15.0.0.
- Swift: Codemagic workflow `cfe1-macos` (macOS runner, mac_mini_m2) — PR #1, commit `ad7b0c02aa74c6753514b8773d44a5e2899ab127`. Result: green (Codemagic dashboard; Codemagic does not publish commit statuses to GitHub).

| Check | Result |
|---|---|
| python3 Reference/cfe1_reference.py (35 vectors, 36 invalid, 25 date) | PASS, 0 failures |
| Fixture validator: 10 deliberate corruptions (duplicate id, unknown pair id, wrong pair length, identical pair, removed invalid case, unknown code, duplicate invalid id, wrong param type, bad sha, empty pair list) | all 10 detected |
| Strict hex64 (Python): 2 valid forms, 6 invalid forms | PASS |
| swift package dump-package (macOS / Codemagic `cfe1-macos`) | PASS |
| swift test (macOS / Codemagic `cfe1-macos`): GoldenVectorTests — 35 vectors against `Tests/IPAOSCoreTests/TestVectors/fingerprint-v1.json` | PASS |
| FingerprintLockTests (macOS / Codemagic `cfe1-macos`): lock schema integrity, all locked IDs present, frozen fingerprints recomputed from declared input, fixture may extend beyond lock | PASS (4 tests) |
| Python and Swift cross-conformance | CONFIRMED — green `cfe1-macos` run on `ad7b0c0` |
| Fingerprint lock conformance: 35/35 locked IDs, recomputed fingerprint of each vector equals locked value | PASS |
| Lock file fingerprint (`Compatibility/cfe1-v1-fingerprint-lock.json`, SHA-256) | `ca1a721181269964fb8ec369d68e4025d54dfcc7a6bb363a60b633d79ebce0b2` |
| swift test (Linux) | NOT RUN — CI scope is macOS (`cfe1-macos`) |

Mechanical freeze contract (enforced by `FingerprintLockTests`; by design the tests never regenerate the lock from the fixture):
- CFE-1 v1 is immutable: historical canonical bytes and fingerprints are never recomputed; any change to the encoding goes to a new version (CFE-2).
- Removing or renaming a locked vector fails the build.
- Editing a vector's declared input under a locked ID fails fingerprint recomputation, even if the lock is edited in the same commit.
- Adding new vectors beyond the lock is allowed; duplicate IDs are rejected.

Run to reproduce (from the `IPAOS-CFE1/` package root):
    python3 Reference/cfe1_reference.py Tests/IPAOSCoreTests/TestVectors/fingerprint-v1.json
    swift --version && swift package dump-package > /dev/null
    swift test

Status: VERIFIED — CFE-1 v1 mechanically frozen (lock file authoritative).
