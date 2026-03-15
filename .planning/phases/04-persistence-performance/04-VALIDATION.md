---
phase: 4
slug: persistence-performance
status: draft
nyquist_compliant: false
wave_0_complete: false
created: 2026-03-15
---

# Phase 4 — Validation Strategy

> Per-phase validation contract for feedback sampling during execution.

---

## Test Infrastructure

| Property | Value |
|----------|-------|
| **Framework** | XCTest (existing, confirmed in InfiniteCanvasTests/) |
| **Config file** | InfiniteCanvas.xcodeproj (Xcode scheme) |
| **Quick run command** | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro (12.9-inch) (6th generation)' -only-testing:InfiniteCanvasTests/PersistenceTests -only-testing:InfiniteCanvasTests/PerformanceTests -only-testing:InfiniteCanvasTests/UndoRedoTests` |
| **Full suite command** | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro (12.9-inch) (6th generation)' -only-testing:InfiniteCanvasTests` |
| **Estimated runtime** | ~30 seconds |

---

## Sampling Rate

- **After every task commit:** Run quick run command (persistence + performance + undo/redo tests)
- **After every plan wave:** Run full suite command (all InfiniteCanvasTests)
- **Before `/gsd:verify-work`:** Full suite must be green
- **Max feedback latency:** 30 seconds

---

## Per-Task Verification Map

| Task ID | Plan | Wave | Requirement | Test Type | Automated Command | File Exists | Status |
|---------|------|------|-------------|-----------|-------------------|-------------|--------|
| 4-01-01 | 01 | 1 | PERS-01 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testStrokeSavedAfterCompletion` | ❌ W0 | ⬜ pending |
| 4-01-02 | 01 | 1 | PERS-02 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testRTreeViewportQuery` | ❌ W0 | ⬜ pending |
| 4-01-03 | 01 | 1 | PERS-03 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testBlobRoundTrip` | ❌ W0 | ⬜ pending |
| 4-01-04 | 01 | 1 | PERS-04 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testViewportLoadOnPan` | ❌ W0 | ⬜ pending |
| 4-02-01 | 02 | 1 | PERF-01 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PerformanceTests/testViewportCulling` | ❌ W0 | ⬜ pending |
| 4-02-02 | 02 | 1 | PERF-02 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PerformanceTests/testSubPixelCull` | ❌ W0 | ⬜ pending |
| 4-02-03 | 02 | 1 | PERF-03 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PerformanceTests/testLODSimplification` | ❌ W0 | ⬜ pending |
| 4-02-04 | 02 | 1 | PERF-04 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PerformanceTests/testLRUEviction` | ❌ W0 | ⬜ pending |
| 4-03-01 | 03 | 2 | TOOL-03 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/UndoRedoTests/testUndoPopsLastStroke` | ❌ W0 | ⬜ pending |
| 4-03-02 | 03 | 2 | TOOL-04 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/UndoRedoTests/testRedoRestoresStroke` | ❌ W0 | ⬜ pending |
| 4-03-03 | 03 | 2 | UX-02 | integration | `xcodebuild test ... -only-testing:InfiniteCanvasTests/PersistenceTests/testCanvasRestoreOnLaunch` | ❌ W0 | ⬜ pending |

*Status: ⬜ pending · ✅ green · ❌ red · ⚠️ flaky*

---

## Wave 0 Requirements

- [ ] `InfiniteCanvasTests/PersistenceTests.swift` — stubs for PERS-01, PERS-02, PERS-03, PERS-04, UX-02
- [ ] `InfiniteCanvasTests/PerformanceTests.swift` — stubs for PERF-01, PERF-02, PERF-03, PERF-04
- [ ] `InfiniteCanvasTests/UndoRedoTests.swift` — stubs for TOOL-03, TOOL-04
- [ ] `InfiniteCanvas/Persistence/StrokeDatabase.swift` — must exist before any persistence test
- [ ] `InfiniteCanvas/Performance/StrokeLOD.swift` — pure Swift, testable without GPU

---

## Manual-Only Verifications

| Behavior | Requirement | Why Manual | Test Instructions |
|----------|-------------|------------|-------------------|
| 60fps during pan with 1000+ strokes | PERF-01 | Requires real GPU rendering + Instruments profiling | Draw 1000+ strokes, pan rapidly, verify via Instruments GPU trace |
| LOD visual quality at low zoom | PERF-03 | Visual fidelity requires human judgment | Zoom out to < 0.1, verify strokes look reasonable |
| Three-finger tap redo gesture | TOOL-04 | System gesture override requires device testing | Three-finger tap on device, verify redo fires |

---

## Validation Sign-Off

- [ ] All tasks have `<automated>` verify or Wave 0 dependencies
- [ ] Sampling continuity: no 3 consecutive tasks without automated verify
- [ ] Wave 0 covers all MISSING references
- [ ] No watch-mode flags
- [ ] Feedback latency < 30s
- [ ] `nyquist_compliant: true` set in frontmatter

**Approval:** pending
