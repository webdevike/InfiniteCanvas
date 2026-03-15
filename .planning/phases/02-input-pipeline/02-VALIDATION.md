---
phase: 2
slug: input-pipeline
status: draft
nyquist_compliant: false
wave_0_complete: false
created: 2026-03-15
---

# Phase 2 — Validation Strategy

> Per-phase validation contract for feedback sampling during execution.

---

## Test Infrastructure

| Property | Value |
|----------|-------|
| **Framework** | XCTest (Xcode built-in) |
| **Config file** | InfiniteCanvas.xcodeproj (no separate config file) |
| **Quick run command** | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/InputHandlerTests` |
| **Full suite command** | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'` |
| **Estimated runtime** | ~15 seconds |

---

## Sampling Rate

- **After every task commit:** Run `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/InputHandlerTests`
- **After every plan wave:** Run `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'`
- **Before `/gsd:verify-work`:** Full suite must be green
- **Max feedback latency:** 15 seconds

---

## Per-Task Verification Map

| Task ID | Plan | Wave | Requirement | Test Type | Automated Command | File Exists | Status |
|---------|------|------|-------------|-----------|-------------------|-------------|--------|
| 02-01-01 | 01 | 1 | INPT-01 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testSingleFingerProducesDrawingPoints` | ❌ W0 | ⬜ pending |
| 02-01-02 | 01 | 1 | INPT-02 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testTwoFingerProducesNoDrawingPoints` | ❌ W0 | ⬜ pending |
| 02-01-03 | 01 | 1 | INPT-03 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testGestureTypeLockImmutable` | ❌ W0 | ⬜ pending |
| 02-01-04 | 01 | 1 | INPT-04 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testPencilBypassesDisambiguation` | ❌ W0 | ⬜ pending |
| 02-01-05 | 01 | 1 | INPT-05 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testCoalescedTouchesAllCaptured` | ❌ W0 | ⬜ pending |
| 02-01-06 | 01 | 1 | INPT-06 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testPredictedTouchesPopulatedSeparately` | ❌ W0 | ⬜ pending |
| 02-01-07 | 01 | 1 | INPT-07 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testPredictedTouchesReplacedNotAppended` | ❌ W0 | ⬜ pending |
| 02-01-08 | 01 | 1 | INPT-01 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testCoordinateConversionUsesCamera` | ❌ W0 | ⬜ pending |

*Status: ⬜ pending · ✅ green · ❌ red · ⚠️ flaky*

---

## Wave 0 Requirements

- [ ] `InfiniteCanvasTests/InputHandlerTests.swift` — stubs for INPT-01 through INPT-07 (all 8 test cases)
- [ ] `InfiniteCanvas/Input/StrokePoint.swift` — data model (RawTouchSample + StrokePoint)
- [ ] `InfiniteCanvas/Input/InputHandler.swift` — pure Swift handler (UIKit-free core)
- [ ] `InfiniteCanvas/Input/CanvasTouchView.swift` — MTKView subclass (UIKit boundary)

---

## Manual-Only Verifications

| Behavior | Requirement | Why Manual | Test Instructions |
|----------|-------------|------------|-------------------|
| Apple Pencil 240Hz coalesced fidelity | INPT-05 | Requires physical Apple Pencil hardware | Draw with Pencil, verify coalescedTouches count > 1 per touchesMoved via debug log |
| Predicted touch visual smoothness | INPT-06 | Visual quality requires human judgment | Draw quickly, verify no "jump" when predicted points are replaced by real ones |
| Palm rejection during Pencil use | INPT-04 | Requires physical palm + Pencil interaction | Rest palm on screen while drawing with Pencil, verify no stray draw points |

---

## Validation Sign-Off

- [ ] All tasks have `<automated>` verify or Wave 0 dependencies
- [ ] Sampling continuity: no 3 consecutive tasks without automated verify
- [ ] Wave 0 covers all MISSING references
- [ ] No watch-mode flags
- [ ] Feedback latency < 15s
- [ ] `nyquist_compliant: true` set in frontmatter

**Approval:** pending
