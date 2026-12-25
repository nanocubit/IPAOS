# iPAOS v0.3 — project status

- [x] SwiftUI slice carried forward from v0.1 / v0.2
- [x] task_id correlation (one-time nonce) + rejection of unknown/late callbacks
- [x] x-callback-url dispatch: done / cancelled / failed confirmed by Shortcuts itself
- [x] TaskState machine + 180 s watchdog + manual abort
- [x] Persistent JSON Lines evidence ledger (`Documents/evidence-ledger.jsonl`)
- [x] Info.plist core keys fixed (CFBundleExecutable / Identifier / versions) — installer blocker from v0.2 removed
- [x] Clipboard side-channel for long answers (`via=clipboard&len=…`)
- [x] Strict RFC 3986 encoding for x-callback parameters (incl. nested URLs)
- [x] Single-flight task policy (dispatch locked while a task is active)
- [x] Native Xcode project (`iPAOS.xcodeproj/project.pbxproj`) + shared scheme
- [x] Codemagic workflow `ios-ipaos` (unsigned simulator build) — repo root layout, no working_directory needed
- [x] Public GitHub repo `nanocubit/IPAOS` — CI-ready layout (sources at root, README, .gitignore)
- [ ] Xcode compilation — first check via Codemagic build (this environment has no macOS/Xcode)
- [ ] Physical iPhone round-trip: result+done / done-without-result / cancelled / timeout matrix — not tested
- [ ] Signed device IPA — requires Apple signing configuration

Bundle ID placeholder: `com.example.ipaos`
Minimum iOS: 17.0
Marketing version: 0.3.0
Protocol schema: 1 (JSON envelope `{schema, task, prompt}`)
