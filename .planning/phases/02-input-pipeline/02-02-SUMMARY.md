---
phase: 02-input-pipeline
plan: 02
subsystem: input
tags: [uikit, mtk-view, touch, coalesced, predicted, input-wiring]
dependency_graph:
  requires:
    - InfiniteCanvas/Input/InputHandler.swift (InputHandler class from Plan 01)
    - InfiniteCanvas/Input/StrokePoint.swift (RawTouchSample boundary type)
    - InfiniteCanvas/Model/Camera.swift (Camera for coordinate sync)
    - InfiniteCanvas/Rendering/CanvasMetalView.swift (existing Coordinator structure)
  provides:
    - InfiniteCanvas/Input/CanvasTouchView.swift (MTKView subclass bridging UIKit to InputHandler)
    - InfiniteCanvas/Rendering/CanvasMetalView.swift (updated to use CanvasTouchView)
  affects:
    - Phase 03 (stroke rendering will read committedPoints / predictedPoints from InputHandler)
tech_stack:
  added: []
  patterns:
    - UIKit boundary pattern (CanvasTouchView converts UITouch -> RawTouchSample, never passes UITouch to InputHandler)
    - MTKView subclass for touch delivery (avoids gesture recognizer interference with raw touches)
    - Coordinator-owned InputHandler with Camera sync on every gesture delta
key_files:
  created:
    - InfiniteCanvas/Input/CanvasTouchView.swift
  modified:
    - InfiniteCanvas/Rendering/CanvasMetalView.swift
    - InfiniteCanvas.xcodeproj/project.pbxproj
decisions:
  - CanvasTouchView uses preciseLocation(in:) for .stylus, location(in:) for .direct — sub-pixel Pencil accuracy
  - InputHandler initialized with Camera(x:0,y:0,z:1.0) matching Coordinator default — stays in sync from first gesture
  - mtkView weak ref changed from MTKView? to CanvasTouchView? — enables type-safe setNeedsDisplay calls
  - isMultipleTouchEnabled set on CanvasTouchView directly — UIView defaults to false which blocks multi-touch
metrics:
  duration: 4min
  completed_date: "2026-03-15"
  tasks: 2
  files: 3
---

# Phase 2 Plan 2: UIKit Touch Wiring — CanvasTouchView and CanvasMetalView Integration Summary

**One-liner:** MTKView subclass (CanvasTouchView) bridges UIKit raw touch delivery to InputHandler with coalesced/predicted extraction and Apple Pencil precision, wired into CanvasMetalView Coordinator with Camera sync on every pan/pinch gesture.

## What Was Built

### CanvasTouchView.swift

New `final class CanvasTouchView: MTKView` in `InfiniteCanvas/Input/`:

- **touchesBegan:** counts active touches via `event?.allTouches?.filter` (excludes ended/cancelled), builds `RawTouchSample` per touch, calls `inputHandler?.touchesBegan(sample:allTouchCount:)`
- **touchesMoved:** extracts `event?.coalescedTouches(for:)` and `event?.predictedTouches(for:)` per touch, maps both to `[RawTouchSample]`, calls `inputHandler?.touchesMoved(coalescedSamples:predictedSamples:)`, calls `setNeedsDisplay()`
- **touchesEnded:** builds sample, calls `inputHandler?.touchesEnded(sample:)`, calls `setNeedsDisplay()`
- **touchesCancelled:** calls `inputHandler?.touchesCancelled()`, calls `setNeedsDisplay()`
- Private `makeSample(from:UITouch)` — uses `preciseLocation(in:)` for `.stylus`, `location(in:)` for `.direct`; force 0.5 for finger, `touch.force` for pencil
- `weak var inputHandler: InputHandler?` — weak to avoid retain cycle (Coordinator owns both view and handler)

### CanvasMetalView.swift — Updated

Changes from Plan 01 baseline:

| Before | After |
|--------|-------|
| `makeUIView(context:) -> MTKView` | `makeUIView(context:) -> CanvasTouchView` |
| `updateUIView(_ uiView: MTKView, ...)` | `updateUIView(_ uiView: CanvasTouchView, ...)` |
| `MTKView(frame:device:)` | `CanvasTouchView(frame:device:)` |
| No `isMultipleTouchEnabled` | `canvasTouchView.isMultipleTouchEnabled = true` |
| No InputHandler in Coordinator | `let inputHandler = InputHandler(camera: Camera(x:0,y:0,z:1.0))` |
| No camera sync in gestures | `inputHandler.camera = camera` after every pan/pinch |
| `weak var mtkView: MTKView?` | `weak var mtkView: CanvasTouchView?` |

All existing functionality preserved: pan gesture, pinch gesture, on-demand rendering, delegate forwarding.

### project.pbxproj

- Added `A20000020000000000000004` file reference for `CanvasTouchView.swift` in Input group
- Added `A10000020000000000000004` build file in InfiniteCanvas target Sources

## Decisions Made

| Decision | Rationale |
|----------|-----------|
| `weak var inputHandler` in CanvasTouchView | Coordinator owns both view and handler — weak prevents retain cycle |
| `InputHandler(camera: Camera(x:0,y:0,z:1.0))` at Coordinator init | Matches Coordinator's own default Camera — overwritten to same value in makeUIView, stays consistent |
| `inputHandler.camera = camera` after pan AND pinch | Any navigation changes the viewport; InputHandler must convert screen->canvas correctly for next stroke point |
| `mtkView` weak ref typed as `CanvasTouchView?` | Allows direct use without downcasting; CanvasTouchView is the actual concrete type used throughout |

## Deviations from Plan

### Auto-fixed Issues

**1. [Rule 1 - Bug] InputHandler initializer requires Camera parameter**
- **Found during:** Task 2
- **Issue:** Plan specified `let inputHandler = InputHandler()` but `InputHandler.init(camera:)` is a required initializer taking a `Camera` value (established in Plan 01)
- **Fix:** Used `InputHandler(camera: Camera(x: 0, y: 0, z: 1.0))` matching the Coordinator's own default camera. The camera is immediately overwritten to `coordinator.camera` in `makeUIView` before the view is returned.
- **Files modified:** InfiniteCanvas/Rendering/CanvasMetalView.swift
- **Commit:** 560c5b5

## Self-Check

Files created/modified:
- [x] InfiniteCanvas/Input/CanvasTouchView.swift — exists
- [x] InfiniteCanvas/Rendering/CanvasMetalView.swift — updated (uses CanvasTouchView, isMultipleTouchEnabled, InputHandler wiring)
- [x] InfiniteCanvas.xcodeproj/project.pbxproj — CanvasTouchView registered in Input group and Sources phase

Commits:
- [x] e1cf895 — feat(02-02): create CanvasTouchView MTKView subclass
- [x] 560c5b5 — feat(02-02): wire CanvasTouchView and InputHandler into CanvasMetalView

Note: xcodebuild is not available in the Linux development environment. Correctness verified by:
1. Manual review of all four touches* overrides against plan specification
2. Confirmed coalesced/predicted extraction pattern matches UIEvent API
3. Confirmed preciseLocation/location branch logic matches plan spec
4. Confirmed isMultipleTouchEnabled=true is set
5. Confirmed InputHandler.camera sync in both handlePan and handlePinch

## Self-Check: PASSED
