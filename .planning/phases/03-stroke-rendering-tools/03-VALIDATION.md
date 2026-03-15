---
phase: 3
slug: stroke-rendering-tools
status: draft
nyquist_compliant: false
wave_0_complete: false
created: 2026-03-15
---

# Phase 3 — Validation Strategy

> Per-phase validation contract for feedback sampling during execution.

---

## Test Infrastructure

| Property | Value |
|----------|-------|
| **Framework** | XCTest (Xcode built-in) |
| **Config file** | InfiniteCanvas.xcodeproj (no separate config file) |
| **Quick run command** | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/StrokeTests` |
| **Full suite command** | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'` |
| **Estimated runtime** | ~15 seconds |

---

## Sampling Rate

- **After every task commit:** Run `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/StrokeTests`
- **After every plan wave:** Run `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'`
- **Before `/gsd:verify-work`:** Full suite must be green
- **Max feedback latency:** 15 seconds

---

## Per-Task Verification Map

| Task ID | Plan | Wave | Requirement | Test Type | Automated Command | File Exists | Status |
|---------|------|------|-------------|-----------|-------------------|-------------|--------|
| 03-01-01 | 01 | 1 | STRK-01 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testCatmullRomPassesThroughControlPoints` | ❌ W0 | ⬜ pending |
| 03-01-02 | 01 | 1 | STRK-01 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testCatmullRomNoCusps` | ❌ W0 | ⬜ pending |
| 03-01-03 | 01 | 1 | STRK-02 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testPressureMapsToWidth` | ❌ W0 | ⬜ pending |
| 03-01-04 | 01 | 1 | STRK-02 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testVelocityMapsToWidth` | ❌ W0 | ⬜ pending |
| 03-01-05 | 01 | 1 | STRK-03 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testRoundCapsPresent` | ❌ W0 | ⬜ pending |
| 03-01-06 | 01 | 1 | STRK-04 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testMiterLimitBevelFallback` | ❌ W0 | ⬜ pending |
| 03-01-07 | 01 | 1 | STRK-04 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testMiterWithinLimit` | ❌ W0 | ⬜ pending |
| 03-02-01 | 02 | 1 | RNDR-05 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testTriangleStripVertexCount` | ❌ W0 | ⬜ pending |
| 03-03-01 | 03 | 2 | RNDR-02 | manual | Visual: completed strokes remain visible after new stroke begins | — | ⬜ pending |
| 03-03-02 | 03 | 2 | RNDR-03 | manual | Instruments GPU trace shows 1 draw call for active stroke | — | ⬜ pending |
| 03-04-01 | 04 | 2 | TOOL-01 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/ToolStateTests/testToolSwitch` | ❌ W0 | ⬜ pending |
| 03-04-02 | 04 | 2 | TOOL-02 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/ToolStateTests/testEraserPipelineBlend` | ❌ W0 | ⬜ pending |

*Status: ⬜ pending · ✅ green · ❌ red · ⚠️ flaky*

---

## Wave 0 Requirements

- [ ] `InfiniteCanvasTests/StrokeTests.swift` — stubs for STRK-01 through STRK-04 + RNDR-05 (7 test cases)
- [ ] `InfiniteCanvasTests/ToolStateTests.swift` — stubs for TOOL-01, TOOL-02 (2 test cases)

*Existing infrastructure covers XCTest framework — no additional framework install needed.*

---

## Manual-Only Verifications

| Behavior | Requirement | Why Manual | Test Instructions |
|----------|-------------|------------|-------------------|
| Offscreen texture persists between frames | RNDR-02 | Requires visual inspection of rendered output across frames | Draw a stroke, begin a second stroke, verify first stroke remains visible |
| Only active stroke encoded per frame | RNDR-03 | Requires GPU profiling via Instruments | Use Metal System Trace in Instruments, verify single draw call for active stroke |

---

## Validation Sign-Off

- [ ] All tasks have `<automated>` verify or Wave 0 dependencies
- [ ] Sampling continuity: no 3 consecutive tasks without automated verify
- [ ] Wave 0 covers all MISSING references
- [ ] No watch-mode flags
- [ ] Feedback latency < 15s
- [ ] `nyquist_compliant: true` set in frontmatter

**Approval:** pending
