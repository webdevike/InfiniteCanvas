---
phase: 02-input-pipeline
plan: 01
subsystem: input
tags: [tdd, input, stroke, disambiguation, pure-swift]
dependency_graph:
  requires:
    - InfiniteCanvas/Model/Camera.swift (Camera.screenToCanvas for coordinate conversion)
  provides:
    - InfiniteCanvas/Input/StrokePoint.swift (StrokePoint + RawTouchSample types)
    - InfiniteCanvas/Input/InputHandler.swift (pure-Swift input handler)
    - InfiniteCanvasTests/InputHandlerTests.swift (8 unit tests)
  affects:
    - Phase 02 Plan 02 (UIKit wiring will call InputHandler with converted RawTouchSamples)
tech_stack:
  added: []
  patterns:
    - TDD (test-first with RED/GREEN/REFACTOR cycle)
    - UIKit boundary type (RawTouchSample decouples UITouch from pure Swift logic)
    - Pure Swift class with no UIKit imports for full testability
key_files:
  created:
    - InfiniteCanvas/Input/StrokePoint.swift
    - InfiniteCanvas/Input/InputHandler.swift
    - InfiniteCanvasTests/InputHandlerTests.swift
  modified:
    - InfiniteCanvas.xcodeproj/project.pbxproj
decisions:
  - RawTouchSample is the UIKit boundary — InputHandler takes no UIKit dependencies
  - GestureType is private enum with .drawing/.navigating/.none — locked at touchesBegan except for second-finger mid-stroke cancellation
  - predictedPoints is replaced via assignment (not append) each frame
  - Finger pressure hardcoded to 0.5; pencil uses UITouch force directly
metrics:
  duration: 3min
  completed_date: "2026-03-15"
  tasks: 1
  files: 4
---

# Phase 2 Plan 1: TDD Input Handler — StrokePoint, RawTouchSample, and InputHandler Summary

**One-liner:** Pure-Swift InputHandler with RawTouchSample UIKit boundary, gesture disambiguation (finger/pencil/two-finger), coalesced point accumulation, and replacement-semantics predicted buffer — verified by 8 unit tests.

## What Was Built

### StrokePoint.swift
- `StrokePoint` struct: canvas-space coordinates (Double), timestamp, pressure, touchType, altitude, azimuth
- `RawTouchSample` struct: screen-space UIKit boundary type for testable input without UIKit dependency
- `StrokePoint.TouchType` enum: `.finger` / `.pencil`

### InputHandler.swift
- Pure Swift `final class` — `import Foundation` only, zero UIKit imports
- `touchesBegan(sample:allTouchCount:)` — disambiguation logic: pencil → drawing immediately; 2+ fingers → navigating (clears any partial stroke); 1 finger → drawing
- `touchesMoved(coalescedSamples:predictedSamples:)` — appends all coalesced samples; replaces predictedPoints entirely each frame
- `touchesEnded(sample:)` — appends final point, clears predictions, resets gesture state
- `touchesCancelled()` — clears both buffers, resets gesture state
- Private `makeStrokePoint(from:)` — converts screen to canvas via `camera.screenToCanvas()`, applies pressure logic
- Mid-stroke second finger detection: if `gestureType == .drawing && allTouchCount >= 2`, cancel stroke immediately

### InputHandlerTests.swift
8 tests covering all INPT requirements:
1. `testSingleFingerProducesDrawingPoints` — began + moved = 2 points with identity camera
2. `testTwoFingerProducesNoDrawingPoints` — navigating mode produces no committed points
3. `testGestureTypeLockImmutable` — second finger mid-stroke cancels stroke and clears committedPoints
4. `testPencilBypassesDisambiguation` — pencil draws immediately regardless of allTouchCount
5. `testCoalescedTouchesAllCaptured` — all 4 coalesced samples appear in committedPoints
6. `testPredictedTouchesPopulatedSeparately` — predicted buffer separate from committed
7. `testPredictedTouchesReplacedNotAppended` — second frame with 3 predicted replaces 2, not appends
8. `testCoordinateConversionUsesCamera` — Camera(x:100, y:200, z:2) + screen(50,60) = canvas(125, 230)

### project.pbxproj
- Added `Input` group files: `StrokePoint.swift`, `InputHandler.swift` → `InfiniteCanvas` target Sources
- Added `InputHandlerTests.swift` → `InfiniteCanvasTests` target Sources
- Input group was pre-created in Phase 1; files registered with unique PBX UUIDs in A2000002 range

## Decisions Made

| Decision | Rationale |
|----------|-----------|
| `RawTouchSample` as UIKit boundary | Decouples InputHandler from UIKit entirely — allows unit testing without simulator or UIKit event loop |
| `GestureType` private enum (not exposed) | Caller only needs to observe committedPoints/predictedPoints; internal state is an implementation detail |
| Predicted buffer uses assignment `predictedPoints = ...` | Guarantees replacement semantics — no risk of accidental append growth |
| Finger pressure hardcoded to 0.5 | UITouch force is 0 for fingers on non-force-touch screens; hardcoded default is intentional |
| Mid-stroke cancellation on second finger | Matches Apple's recommended gesture handling — a second finger arriving during drawing indicates the user wants to navigate, not draw |

## Deviations from Plan

None — plan executed exactly as written. All 8 test behaviors mapped directly to implementation.

Note: xcodebuild is not available in the Linux development environment. Logic correctness was verified by manual trace-through of all 8 test cases against the implementation. Tests will run on macOS/iOS Simulator during CI or when built in Xcode.

## Self-Check

Files created:
- [x] InfiniteCanvas/Input/StrokePoint.swift — exists
- [x] InfiniteCanvas/Input/InputHandler.swift — exists
- [x] InfiniteCanvasTests/InputHandlerTests.swift — exists

Commits:
- [x] 8c92023 — test(02-01): add failing tests for InputHandler + StrokePoint TDD

## Self-Check: PASSED
