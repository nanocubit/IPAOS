# AXFreefallA4

Executable reconstruction of the Accessibility mechanisms
observed in Freefall during iPAOS R2.2b A4.

## Status

- A4 analytical: INVESTIGATED, NOT FORMALLY CLOSED
- Package: source-level reconstruction
- TEST EXECUTION STATUS: NOT EXECUTED
- ZIP: NOT ASSEMBLED
- SHA-256: NOT COMPUTED

## Attribution

This package is an executable reconstruction of Accessibility
mechanisms observed in `walidboulanouar/freefall`, pinned at
commit `a85dec96ac00fbbd59b36a1f308a3b57c9a1c16a`.

Freefall is MIT-licensed. This package does not include or
copy Freefall source; it reproduces observed behavior as a
separate model for research purposes.

Findings are classified per iPAOS R2.2-META-01:
Observed / Reconstructed / Assumption / Unresolved.

## What is in this package

Five paths through Freefall's secure-field handling:

- Path 1 (`Path1_Collect.swift`): AXSearch.collect — secure
  nodes get role + frame only; subtree skipped.
- Path 2 (`Path2_Focus.swift`): AXSearch.focus — metadata is
  read and sent to client.state → safety gate; planner hint
  excludes it.
- Path 3 (`Path3_SecureFieldMask.swift`): focused field
  fail-closed; background scan best-effort.
- Path 4 (`Path4_Summary.swift`): AXNode.summary — value
  excluded for secure; metadata included.
- Path 5 (`Path5_Description.swift`): AXNode.description —
  value included without isSecure check (DA-007).

Shared:
- SecureFieldClassifier.swift — single isSecure predicate
- ElementContext_Name.swift — first-non-empty after trim,
  truncated to 120
- A4Policy.swift — audited-scope invariant
- A4Evidence.swift — findings registry

## What this package does NOT claim

Tests verify properties of the RECONSTRUCTION, not Freefall
runtime behavior. A green test suite means the model is
internally consistent, not that Freefall is safe or unsafe.

See docs/A4_DETERMINATIONS.md for the full claim boundary.

## Test suite — expected

48 tests across 8 suites:

- Path1Tests (3)
- Path2Tests (2)
- Path3Tests (21)
- Path4Tests (2)
- Path5Tests (4)
- PolicyTests (4)
- EvidenceTests (5)
- ElementContextNameTests (7)

## Requirements

- Swift 5.9+
- macOS 13+

## Build and test

    swift build
    swift test
    swift test -Xswiftc -strict-concurrency=complete

## Reproduction

After tests run, replace TEST_RESULTS.txt with actual output.
Then regenerate SHA256SUMS:

    find . -type f \
      -not -name SHA256SUMS \
      -not -path './.build/*' \
      -not -path '*/.*' \
      | sort | xargs shasum -a 256 > SHA256SUMS

Verify:

    shasum -a 256 -c SHA256SUMS
