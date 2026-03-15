---
phase: 1
slug: foundation
status: draft
nyquist_compliant: false
wave_0_complete: false
created: 2026-03-15
---

# Phase 1 — Validation Strategy

> Per-phase validation contract for feedback sampling during execution.

---

## Test Infrastructure

| Property | Value |
|----------|-------|
| **Framework** | XCTest (built-in, Xcode 16.3+) |
| **Config file** | None — Xcode project created in Wave 0 |
| **Quick run command** | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/CameraTests` |
| **Full suite command** | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'` |
| **Estimated runtime** | ~15 seconds |

---

## Sampling Rate

- **After every task commit:** Run `xcodebuild test ... -only-testing:InfiniteCanvasTests/CameraTests`
- **After every plan wave:** Run full suite command
- **Before `/gsd:verify-work`:** Full suite must be green
- **Max feedback latency:** 15 seconds

---

## Per-Task Verification Map

| Task ID | Plan | Wave | Requirement | Test Type | Automated Command | File Exists | Status |
|---------|------|------|-------------|-----------|-------------------|-------------|--------|
| 01-01-01 | 01 | 1 | RNDR-01 | smoke | `xcodebuild test ... -only-testing:InfiniteCanvasTests/RendererTests/testDeviceCreation` | ❌ W0 | ⬜ pending |
| 01-01-02 | 01 | 1 | RNDR-04 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/RendererTests/testOnDemandRenderingConfigured` | ❌ W0 | ⬜ pending |
| 01-01-03 | 01 | 1 | CAM-01 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/CameraTests/testPanDeltaApplied` | ❌ W0 | ⬜ pending |
| 01-01-04 | 01 | 1 | CAM-02 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/CameraTests/testZoomAnchorPreserved` | ❌ W0 | ⬜ pending |
| 01-01-05 | 01 | 1 | CAM-03 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/CameraTests/testCameraFieldsAreDouble` | ❌ W0 | ⬜ pending |
| 01-01-06 | 01 | 1 | CAM-04 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/RendererTests/testUniformStructLayout` | ❌ W0 | ⬜ pending |
| 01-01-07 | 01 | 1 | UX-01 | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/FullscreenTests/testStatusBarHidden` | ❌ W0 | ⬜ pending |

*Status: ⬜ pending · ✅ green · ❌ red · ⚠️ flaky*

---

## Wave 0 Requirements

- [ ] `InfiniteCanvasTests/CameraTests.swift` — stubs for CAM-01, CAM-02, CAM-03
- [ ] `InfiniteCanvasTests/RendererTests.swift` — stubs for RNDR-01, RNDR-04, CAM-04
- [ ] `InfiniteCanvasTests/FullscreenTests.swift` — stubs for UX-01
- [ ] Xcode project and scheme must exist before test commands can run

*XCTest ships with Xcode — no install step needed.*

---

## Manual-Only Verifications

| Behavior | Requirement | Why Manual | Test Instructions |
|----------|-------------|------------|-------------------|
| Fullscreen canvas fills edge-to-edge | UX-01 | Visual verification of safe area behavior | Launch on iPad Simulator, verify no status bar, no home indicator |
| Two-finger pan feels smooth | CAM-01 | Requires gesture interaction | Pan with two fingers in Simulator, verify no drift |
| Pinch zoom keeps center fixed | CAM-02 | Requires gesture interaction | Pinch in Simulator, verify anchor point stays fixed |

---

## Validation Sign-Off

- [ ] All tasks have `<automated>` verify or Wave 0 dependencies
- [ ] Sampling continuity: no 3 consecutive tasks without automated verify
- [ ] Wave 0 covers all MISSING references
- [ ] No watch-mode flags
- [ ] Feedback latency < 15s
- [ ] `nyquist_compliant: true` set in frontmatter

**Approval:** pending
