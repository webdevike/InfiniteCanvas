# Roadmap: Infinite Canvas

## Overview

Four phases build the app from the ground up along the dependency graph that Metal rendering demands: the coordinate and rendering scaffold first (all irreversible decisions), then the touch input pipeline, then stroke rendering and tools, then persistence and performance. Each phase delivers a coherent, independently verifiable capability. By the end of Phase 4, users have a complete, production-ready infinite canvas drawing experience that survives app launches and stays performant at scale.

## Phases

**Phase Numbering:**
- Integer phases (1, 2, 3): Planned milestone work
- Decimal phases (2.1, 2.2): Urgent insertions (marked with INSERTED)

Decimal phases appear between their surrounding integers in numeric order.

- [x] **Phase 1: Foundation** - Camera system, Metal scaffold, on-demand rendering, and Double/Float coordinate boundary established
- [x] **Phase 2: Input Pipeline** - Touch disambiguation, coalesced/predicted Apple Pencil input, and full gesture handling (completed 2026-03-15)
- [x] **Phase 3: Stroke Rendering + Tools** - Two-pass Metal rendering, Catmull-Rom stroke pipeline, eraser blend mode, and SwiftUI toolbar (completed 2026-03-15)
- [x] **Phase 4: Persistence + Performance** - SQLite R-tree persistence, viewport culling, LOD, LRU cache, and undo/redo (completed 2026-03-15)

## Phase Details

### Phase 1: Foundation
**Goal**: The app launches with a correct, performant Metal canvas that handles all irreversible architectural decisions — Double-precision world coordinates, on-demand rendering, triple-buffer frame pacing, and a camera that transforms between world and screen space
**Depends on**: Nothing (first phase)
**Requirements**: RNDR-01, RNDR-04, CAM-01, CAM-02, CAM-03, CAM-04, UX-01
**Success Criteria** (what must be TRUE):
  1. App launches on iPad to a full-screen blank Metal canvas with status bar and home indicator hidden
  2. Two-finger drag pans the canvas with no drift or jitter at any pan distance
  3. Pinch gesture zooms the canvas with the pinch center held fixed on screen
  4. Canvas renders on-demand (battery preserved at idle) and fires a new frame only when camera moves
  5. Camera uses Double-precision world coordinates — no visible coordinate jitter when zoomed to extreme levels
**Plans:** 2/2 plans complete

Plans:
- [x] 01-01-PLAN.md — Xcode project, Camera model (TDD), CameraUniforms struct
- [ ] 01-02-PLAN.md — Metal renderer, UIViewRepresentable, gestures, fullscreen UX

### Phase 2: Input Pipeline
**Goal**: All touch input is captured correctly — finger drawing, two-finger navigation, Apple Pencil 240Hz coalesced samples, predicted touch buffering, and disambiguation are fully operational before any stroke rendering depends on them
**Depends on**: Phase 1
**Requirements**: INPT-01, INPT-02, INPT-03, INPT-04, INPT-05, INPT-06, INPT-07
**Success Criteria** (what must be TRUE):
  1. Single-finger touch produces a stream of canvas-coordinate points ready for the stroke pipeline
  2. Two-finger touch triggers pan/zoom navigation and never produces drawing points
  3. First-touch lock is instant — once a gesture type is determined at touchesBegan, it cannot change mid-gesture
  4. Apple Pencil draws immediately without any disambiguation delay
  5. Predicted touch points are held in a separate buffer and fully replaced (not appended) on each frame
**Plans:** 2/2 plans complete

Plans:
- [ ] 02-01-PLAN.md — TDD StrokePoint model + InputHandler disambiguation/buffer logic
- [ ] 02-02-PLAN.md — CanvasTouchView MTKView subclass + CanvasMetalView integration wiring

### Phase 3: Stroke Rendering + Tools
**Goal**: Users can draw visible, premium-quality strokes on the infinite canvas — variable-width, smoothed, with round caps and correct miter joins — and switch between pen and eraser tools via a SwiftUI toolbar
**Depends on**: Phase 2
**Requirements**: RNDR-02, RNDR-03, RNDR-05, STRK-01, STRK-02, STRK-03, STRK-04, TOOL-01, TOOL-02
**Success Criteria** (what must be TRUE):
  1. Drawing with a finger produces a smooth, variable-width stroke with round caps on screen
  2. Apple Pencil pressure produces visibly thinner/thicker strokes; fast finger velocity produces narrower strokes
  3. Sharp angle reversals in a stroke do not produce spike artifacts (miter limit enforced with bevel fallback)
  4. Completed strokes render to an offscreen accumulation texture; only the active stroke re-renders each frame
  5. Switching to the eraser tool and drawing over existing strokes removes them cleanly using blend mode rendering
**Plans:** 3/3 plans complete

Plans:
- [ ] 03-01-PLAN.md — TDD stroke geometry pipeline: CurveFitter, MeshGenerator, StrokeVertex
- [ ] 03-02-PLAN.md — ToolState, ToolbarView, Metal shaders, pipeline factory, offscreen texture
- [ ] 03-03-PLAN.md — Two-pass Renderer rewrite, Coordinator wiring, ContentView toolbar overlay

### Phase 4: Persistence + Performance
**Goal**: The canvas survives app launches, drawing remains performant at scale (thousands of strokes), and users can undo and redo stroke-by-stroke
**Depends on**: Phase 3
**Requirements**: PERS-01, PERS-02, PERS-03, PERS-04, PERF-01, PERF-02, PERF-03, PERF-04, TOOL-03, TOOL-04, UX-02
**Success Criteria** (what must be TRUE):
  1. Strokes drawn in one session are fully restored after killing and relaunching the app
  2. Two-finger tap undoes the last stroke; three-finger tap redoes it — including eraser strokes
  3. Drawing and panning remains smooth (60fps+) on a canvas with 1,000+ strokes
  4. Only strokes visible in the current viewport are rendered — strokes outside the viewport are culled
  5. At low zoom levels, stroke geometry is simplified — detail is restored when zooming in
**Plans:** 4/4 plans complete

Plans:
- [ ] 04-01-PLAN.md — TDD SQLite persistence layer: StrokeDatabase actor, StrokeRecord, BLOB encoding, R-tree queries
- [ ] 04-02-PLAN.md — TDD performance utilities: ViewportCuller, StrokeLOD (RDP), TileCache (LRU)
- [ ] 04-03-PLAN.md — Undo/redo stack + gesture wiring, Coordinator persistence integration, batch commit, launch restore
- [ ] 04-04-PLAN.md — Performance integration into rebuild path, viewport-driven loading, visual verification checkpoint

## Progress

**Execution Order:**
Phases execute in numeric order: 1 -> 2 -> 3 -> 4

| Phase | Plans Complete | Status | Completed |
|-------|----------------|--------|-----------|
| 1. Foundation | 2/2 | Complete    | 2026-03-15 |
| 2. Input Pipeline | 2/2 | Complete    | 2026-03-15 |
| 3. Stroke Rendering + Tools | 3/3 | Complete   | 2026-03-15 |
| 4. Persistence + Performance | 4/4 | Complete   | 2026-03-15 |
