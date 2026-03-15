# Infinite Canvas

## What This Is

A native iPad app (Swift/Metal) that lets users draw on an infinite canvas and zoom in/out endlessly — similar to "Endless Paper." Finger-first with optional Apple Pencil enhancement. MVP includes pen + eraser tools with touch-count navigation (1 finger draws, 2 fingers pan/zoom).

## Core Value

Users can draw freely on an infinite canvas that zooms seamlessly — no edges, no limits, no lag.

## Requirements

### Validated

(None yet — ship to validate)

### Active

- [ ] Metal-backed rendering with smooth 60fps+ performance
- [ ] Infinite pan and zoom via custom camera system (tldraw-style `{x, y, z}`)
- [ ] Single-finger drawing with smooth, variable-width strokes
- [ ] Two-finger pan and pinch-to-zoom navigation
- [ ] Touch disambiguation: 1 finger = draw, 2 fingers = navigate
- [ ] Apple Pencil support with pressure sensitivity and 240Hz coalesced touches
- [ ] Stroke smoothing via centripetal Catmull-Rom curve fitting
- [ ] Predicted touches for low-latency "draw ahead" feel
- [ ] Pen and eraser tools with SwiftUI toolbar
- [ ] Stroke-based eraser using blend mode rendering
- [ ] Spatial indexing (R-tree) for viewport culling
- [ ] SQLite persistence with R*Tree for spatial queries and BLOB stroke storage
- [ ] Memory management with tile-based loading/unloading and LRU cache
- [ ] Level-of-detail (LOD) stroke simplification at different zoom levels
- [ ] Fullscreen iPad experience (hidden status bar, home indicator)

### Out of Scope

- Collaboration / multiplayer — complexity too high for MVP
- Layer system — adds significant UI/rendering complexity
- Shape recognition — not core to freeform drawing
- Text tool — separate input paradigm, defer to v2
- Color picker beyond basic presets — defer to v2
- Export to image/PDF — stretch goal, not MVP
- Undo/redo — stretch goal, not MVP

## Context

- Built as a native iPadOS 17+ app using Swift and Metal
- SwiftUI for chrome/toolbar, UIKit for canvas via UIViewRepresentable
- Metal (MTKView) is the only viable option for pro-level drawing performance on iPad
- World coordinates use Double precision (15 digits), camera-relative Float for GPU
- Stroke rendering uses triangle strip meshes for GPU efficiency and variable width support
- SQLite R*Tree is built into iOS — zero dependency spatial indexing
- Key references: vger (Metal 2D), MaLiang (Metal drawing), tldraw camera model

## Constraints

- **Platform**: iPadOS 17+ only — leverages latest Metal and SwiftUI APIs
- **Rendering**: Metal required — Core Graphics/UIKit too slow for infinite canvas at scale
- **Coordinates**: Double (world) → Float (GPU) — prevents precision loss at extreme zoom
- **Dependencies**: Zero external dependencies — SQLite and Metal are system frameworks
- **Input**: Must handle both finger and Apple Pencil seamlessly with touch count disambiguation

## Key Decisions

| Decision | Rationale | Outcome |
|----------|-----------|---------|
| Metal over Core Graphics | Only option for pro-level drawing perf on iPad | — Pending |
| Custom camera over UIScrollView | UIScrollView can't handle infinite zoom | — Pending |
| Triangle strip mesh for strokes | GPU-efficient, supports variable width | — Pending |
| Centripetal Catmull-Rom smoothing | Passes through all points, no cusps | — Pending |
| SQLite R*Tree for spatial index | Built into iOS, persistent, O(log n) queries | — Pending |
| Touch count disambiguation (1=draw, 2=nav) | Most natural, auto-upgrades when Pencil detected | — Pending |
| SwiftUI chrome + UIKit canvas | Best of both worlds via UIViewRepresentable | — Pending |

---
*Last updated: 2026-03-15 after initialization*
