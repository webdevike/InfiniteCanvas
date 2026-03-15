# Requirements: Infinite Canvas

**Defined:** 2026-03-15
**Core Value:** Users can draw freely on an infinite canvas that zooms seamlessly — no edges, no limits, no lag.

## v1 Requirements

Requirements for initial release. Each maps to roadmap phases.

### Rendering

- [x] **RNDR-01**: App launches with a Metal-backed full-screen canvas at 60fps+ on iPad
- [x] **RNDR-02**: Completed strokes render to an offscreen accumulation texture (two-pass rendering)
- [x] **RNDR-03**: Only the active in-progress stroke re-renders each frame
- [x] **RNDR-04**: MTKView uses on-demand rendering (isPaused=true) to preserve battery
- [x] **RNDR-05**: Strokes render as variable-width triangle strip meshes on GPU

### Camera

- [x] **CAM-01**: User can pan the canvas infinitely with two-finger drag
- [x] **CAM-02**: User can zoom in/out infinitely with pinch gesture (keeping pinch center fixed)
- [x] **CAM-03**: Camera uses Double-precision world coordinates to prevent jitter at extreme zoom
- [x] **CAM-04**: Camera transforms apply as GPU uniform with camera-relative Float coordinates

### Input

- [x] **INPT-01**: Single-finger touch captures drawing input as stroke points in canvas coordinates
- [x] **INPT-02**: Two-finger touch triggers pan/zoom navigation (not drawing)
- [x] **INPT-03**: Touch disambiguation locks at touchesBegan — 1 finger=draw, 2 fingers=navigate
- [x] **INPT-04**: Apple Pencil input bypasses disambiguation delay and draws immediately
- [x] **INPT-05**: Coalesced touches are processed for Apple Pencil 240Hz fidelity
- [x] **INPT-06**: Predicted touches render speculatively for low-latency ink feel
- [x] **INPT-07**: Predicted vertices are flushed before next real touch data arrives

### Strokes

- [x] **STRK-01**: Strokes are smoothed with centripetal Catmull-Rom curve fitting (alpha=0.5)
- [x] **STRK-02**: Stroke width varies by pressure (Apple Pencil) or velocity (finger)
- [x] **STRK-03**: Strokes have round caps at start/end
- [x] **STRK-04**: Stroke joins use miter with fallback to bevel at miter limit

### Tools

- [x] **TOOL-01**: User can switch between pen and eraser via SwiftUI toolbar
- [x] **TOOL-02**: Eraser strokes remove underlying content using blend mode rendering
- [x] **TOOL-03**: User can undo the last stroke with two-finger tap gesture
- [x] **TOOL-04**: User can redo with three-finger tap gesture

### Performance

- [x] **PERF-01**: Spatial index (R-tree) enables viewport culling — only visible strokes are processed
- [x] **PERF-02**: Strokes whose screen-projected bounding box < 1px are culled
- [x] **PERF-03**: Level-of-detail simplification renders simplified strokes at low zoom levels
- [x] **PERF-04**: Tile-based memory management with LRU cache keeps memory bounded

### Persistence

- [x] **PERS-01**: Strokes persist to SQLite database on completion (background queue)
- [x] **PERS-02**: SQLite R*Tree virtual table enables spatial queries for viewport loading
- [x] **PERS-03**: Stroke points are stored as packed BLOB data for efficient I/O
- [x] **PERS-04**: Strokes load on demand per viewport when navigating the canvas

### UX

- [x] **UX-01**: App runs fullscreen with hidden status bar and auto-hidden home indicator
- [x] **UX-02**: Drawing preserved across app launches (kill and relaunch restores canvas)

## v2 Requirements

Deferred to future release. Tracked but not in current roadmap.

### Tools

- **TOOL-05**: User can select from a basic color palette
- **TOOL-06**: User can adjust stroke width

### Apple Pencil Pro

- **APRO-01**: Double-tap Apple Pencil to switch tool
- **APRO-02**: Squeeze gesture support
- **APRO-03**: Barrel roll for brush angle

### Export

- **EXPO-01**: User can export visible region to PNG
- **EXPO-02**: User can export to PDF

### Navigation

- **NAV-01**: User can bookmark locations on canvas
- **NAV-02**: User can jump to bookmarked locations

### Gallery

- **GALR-01**: User can manage multiple canvases
- **GALR-02**: User sees thumbnail previews of canvases

## Out of Scope

| Feature | Reason |
|---------|--------|
| Collaboration / multiplayer | Massive complexity (CRDT, networking) — not MVP |
| Layer system | Requires compositing pipeline overhaul; no competitor had layers in v1 |
| Shape recognition | Users seeking infinite canvas apps explicitly want freeform drawing |
| Text tool | Separate input paradigm — adds significant UI complexity |
| Real-time brush preview | Adds rendering complexity with minimal user value for MVP |
| Canvas themes / backgrounds | Polish feature, not core to drawing experience |

## Traceability

Which phases cover which requirements. Updated during roadmap creation.

| Requirement | Phase | Status |
|-------------|-------|--------|
| RNDR-01 | Phase 1 | Complete |
| RNDR-04 | Phase 1 | Complete |
| CAM-01 | Phase 1 | Complete |
| CAM-02 | Phase 1 | Complete |
| CAM-03 | Phase 1 | Complete |
| CAM-04 | Phase 1 | Complete |
| UX-01 | Phase 1 | Complete |
| INPT-01 | Phase 2 | Complete |
| INPT-02 | Phase 2 | Complete |
| INPT-03 | Phase 2 | Complete |
| INPT-04 | Phase 2 | Complete |
| INPT-05 | Phase 2 | Complete |
| INPT-06 | Phase 2 | Complete |
| INPT-07 | Phase 2 | Complete |
| RNDR-02 | Phase 3 | Complete |
| RNDR-03 | Phase 3 | Complete |
| RNDR-05 | Phase 3 | Complete |
| STRK-01 | Phase 3 | Complete |
| STRK-02 | Phase 3 | Complete |
| STRK-03 | Phase 3 | Complete |
| STRK-04 | Phase 3 | Complete |
| TOOL-01 | Phase 3 | Complete |
| TOOL-02 | Phase 3 | Complete |
| PERS-01 | Phase 4 | Complete |
| PERS-02 | Phase 4 | Complete |
| PERS-03 | Phase 4 | Complete |
| PERS-04 | Phase 4 | Complete |
| PERF-01 | Phase 4 | Complete |
| PERF-02 | Phase 4 | Complete |
| PERF-03 | Phase 4 | Complete |
| PERF-04 | Phase 4 | Complete |
| TOOL-03 | Phase 4 | Complete |
| TOOL-04 | Phase 4 | Complete |
| UX-02 | Phase 4 | Complete |

**Coverage:**
- v1 requirements: 34 total
- Mapped to phases: 34
- Unmapped: 0

---
*Requirements defined: 2026-03-15*
*Last updated: 2026-03-15 after roadmap creation — traceability populated*
