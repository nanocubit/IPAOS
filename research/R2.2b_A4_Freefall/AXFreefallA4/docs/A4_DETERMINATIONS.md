# A4 Determinations — AXSearch / ElementContext / SecureFieldMask

Status: INVESTIGATED, NOT FORMALLY CLOSED
Pin: a85dec96ac00fbbd59b36a1f308a3b57c9a1c16a
Repo: walidboulanouar/freefall

## Scope of tests

Tests verify properties of the RECONSTRUCTION, not the runtime
behavior of Freefall.

A green test suite means:
  - our model is internally consistent
  - our model implements the observed algorithm as recorded

A green test suite does NOT mean:
  - Freefall behaves this way at runtime
  - Freefall is safe or unsafe
  - untested paths in Freefall behave like the model

Findings remain classified by R2.2-META-01 evidence status:
  - Observed: sourced from a85dec9 code
  - Reconstructed: verified against source, not run
  - Assumption: inferred, not confirmed
  - Unresolved: open question, tracked explicitly
  - Not tested: build/test not yet executed

## The observed invariant

Among the four audited paths (collect, focus, mask, summary):

> secure `value` does NOT cross.

This is NOT a global claim. AXNode.description (Path 5, DA-007)
includes value without isSecure guard.

## Four audited paths

### Path 1 — AXSearch.collect (DA-001)

- Observed: LiveSupport.swift:53-84. Secure branch `continue`s
  before reading title/label/value; only role+frame to wire.
- Status: CLOSED — clean.

### Path 2 — AXSearch.focus (DA-010)

- Observed: LiveSupport.swift:119-133. Role masked; metadata
  read via ElementContext.name — NOT masked.
- Observed downstream: ClientState.axFocus → client.state →
  SessionBrain.client_focus() → safety gate.
- Observed: session.py comment — ax_focus excluded from planner.
- Status: OBSERVED transmission; policy intent UNRESOLVED.

### Path 3 — SecureFieldMask.verdict (DA-011)

- Observed: SecureFieldMask.swift:66-89.
  - focused field → fail-closed
  - background scan → capped at 1500/0.3s → log warning
  - verdict still returns .mask after capped scan
- Status: CLOSED — documented design limitation.

#### Path 3 — three levels of claims

Observed (from a85dec9):
  - verdict() runs focused-field check first
  - focused secure field → .mask([rect])
  - unknown / noBounds / noAccess → .hold(...)
  - background scan limited to 1500 nodes / 0.3 s
  - capped scan → onLog(warning) only

Reconstructed (our model):
  - NSLock-protected State
  - claimScanIfDue as one atomic operation
  - scanGeneration per PID
  - pageClean cache with ASSUMPTION on cacheability
  - generation is CONSUMED on completion
  - engineering additions; Freefall may not have them

Model-tested:
  - 42 → 99 → 42 rescan
  - concurrent verdicts on different PIDs
  - consumed-generation callback rejection
  - second callback same generation dropped

#### Scope of atomicity

claimScanIfDue is a single atomic operation. It does NOT make
the entire verdict() transactional. Specifically:
  - knownRects(pid:) is read BEFORE claimScanIfDue
  - getPageClean / setPageClean are separate operations
  - completeScan runs from async callback

### Path 4 — AXNode.summary (DA-004)

- Observed: AX.swift:93-99. `if !isSecure, let v = value` —
  value excluded for secure; title/id/label included.
- Observed downstream: summary → observed → commandResults.
- Status: OBSERVED; implicit policy UNRESOLVED.

### Path 5 — AXNode.description (DA-007)

- Observed: AX.swift:96-99. CustomStringConvertible; value
  included WITHOUT isSecure guard.
- Observed: String interpolation `"\(node)"` invokes description.
- Unresolved: real call-sites for secure nodes.
- Status: OPEN FINDING.

## Unresolved

- Path 2: policy intent for focus metadata transmission.
- Path 2: durable retention (logging, persistence, external decider).
- Path 3: trust semantics.
- Path 3: pageClean cacheability.
- Path 3: true stale completion — callback from a superseded scan
  arriving after a newer generation. Not tested: requires
  `invalidateScan` (not observed in Freefall).
- Path 5: real call-sites for AXNode.description.

## A4 is not formally closed because

- Path 2 policy intent is unresolved.
- Path 3 background scan is best-effort.
- Path 3 trust semantics / pageClean / true stale completion
  are unresolved or assumptions.
- Path 5 call-site audit is pending.
- Package has not been compiled or tested.
- SHA-256 and ZIP are not assembled.
