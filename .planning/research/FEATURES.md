# Feature Research

**Domain:** Infinite canvas drawing app — native iPad (iPadOS 17+)
**Researched:** 2026-03-15
**Confidence:** HIGH (grounded in direct competitor analysis: Endless Paper, Concepts, Procreate, Apple Freeform)

---

## Feature Landscape

### Table Stakes (Users Expect These)

Features users assume exist. Missing these = product feels incomplete or broken.

| Feature | Why Expected | Complexity | Notes |
|---------|--------------|------------|-------|
| Smooth freehand pen stroke | Core purpose of any drawing app | HIGH | Must be low-latency; users notice lag immediately. Predicted touches and Catmull-Rom smoothing are expected at this quality tier. |
| Apple Pencil pressure sensitivity | Every serious iPad drawing app supports it | MEDIUM | Pressure maps to stroke width. Missing it makes the app feel like a toy. Also: tilt and velocity. |
| Palm rejection | Required to rest hand on screen while drawing | MEDIUM | UIKit handles most of this automatically when PencilKit interactions are active; custom Metal input pipelines must implement it explicitly. |
| Pinch-to-zoom and two-finger pan | Standard iPad navigation paradigm | MEDIUM | Must be smooth and responsive. Users expect inertia/momentum to carry through. |
| Eraser tool | Universal drawing primitive | LOW | Can be a blend-mode render trick or explicit eraser stroke; both work. Finger eraser or dedicated tool both acceptable. |
| Undo / redo | "Every digital artist's favorite button" — users expect it universally | HIGH | Two-finger tap (undo) + three-finger tap (redo) is the Procreate/Concepts convention. Missing this causes real frustration and app abandonment. Gesture-driven, not just toolbar button. |
| Stroke color selection | Can't draw without color control | LOW | At minimum: a small palette of preset colors. Full color wheel is expected in non-MVP but presets alone can launch. |
| Stroke width / brush size control | Variable line width is assumed for any brush tool | LOW | Can be pressure-driven (preferred) and/or explicit slider. |
| Persistent canvas (save/restore) | Work must survive closing the app | HIGH | SQLite or file-based; users never expect to lose work. Auto-save is the standard — no manual save dialogs. |
| 60fps+ rendering | iPad ProMotion sets the bar at 120fps for pro apps | HIGH | Any visible frame drops will be called out in reviews. Metal is mandatory to meet this bar. |
| Infinite (or very large) canvas | Core concept of this app category | HIGH | This is the defining feature. Users specifically choose this category to escape canvas size limits. |
| Fullscreen canvas experience | Drawing apps hide chrome by default | LOW | Status bar hidden, toolbar minimal or collapsible. Anything else feels cramped. |

### Differentiators (Competitive Advantage)

Features that set the product apart. Not required for MVP, but create real advantage.

| Feature | Value Proposition | Complexity | Notes |
|---------|-------------------|------------|-------|
| 120fps Apple Pencil coalesced touches (240Hz) | Dramatically reduces perceived latency vs 60fps apps | HIGH | Procreate and Endless Paper both advertise this. Requires coalesced/predicted touch APIs. This is what separates "good" from "pro." |
| Seamless zoom without level-of-detail pop-in | Infinite zoom that never shows degradation or LOD artifacts | HIGH | Endless Paper's Fractile engine is the gold standard. Most raster apps show quality loss at extreme zoom. Vector or LOD-managed raster both work. |
| Level-of-detail (LOD) stroke simplification | Renders millions of strokes without slowing down | HIGH | Spatial indexing (R-tree) + LOD enables performance at scale. Users notice when panning slows as canvas fills up. |
| Touch-count disambiguation (1 finger = draw, 2 fingers = navigate) | Finger-first drawing that doesn't require switching modes | MEDIUM | Endless Paper's model. Removes tool-switching friction. Auto-upgrades when Pencil detected. Highly natural. |
| Bookmarks / spatial navigation | Save locations on the canvas and jump to them | MEDIUM | Endless Paper has this. Critical for large canvases — users get lost without spatial anchors. |
| Canvas themes (dark, warm, chalkboard, etc.) | Aesthetic personalization with real functional impact | LOW | Endless Paper offers 6 themes. Low effort, high user satisfaction. Changes ambient feel. |
| Stroke-accurate eraser (not bitmap smear) | Erase precise strokes without leaving artifacts | MEDIUM | Blend-mode or stroke-aware eraser. Raster erase produces smearing that artists hate. |
| Variable stroke width via pressure + tilt | Expressive marks that feel like real media | MEDIUM | Requires Apple Pencil tilt (azimuth/altitude) data in addition to pressure. Concepts and Procreate both support this. |
| Export to image (PNG/JPG/PDF) | Users want to share work | MEDIUM | Not MVP per PROJECT.md but expected quickly after. Competitors all have this. |
| Adaptive grid overlay | Helps with spacing, alignment, sketching | LOW | Endless Paper has bullet journal and dot grid options. Very popular with note-takers. |

### Anti-Features (Commonly Requested, Often Problematic)

Features that seem good but create complexity without proportional value at this stage.

| Feature | Why Requested | Why Problematic | Alternative |
|---------|---------------|-----------------|-------------|
| Real-time collaboration / multiplayer | "Draw together" is a compelling pitch | Requires CRDT/OT data structures, server infrastructure, conflict resolution, and presence UIs. Completely different engineering domain. Multiplayer is a product unto itself. | Export + share workflow for v1. Add collaboration only after core is proven. |
| Layer system | Artists use layers for organization and non-destructive editing | Layers add rendering pipeline complexity (compositing, blend modes per layer, layer ordering UI), significantly complicate undo/redo, and multiply memory use. Premature layers create a half-baked experience. | Single drawing surface for MVP. Add layers in v2 once rendering pipeline is proven. |
| AI shape recognition / autocorrect | "Smart shapes" feel futuristic | Shape recognition requires ML model (Vision framework or custom), conflicts with freeform drawing intent, and often fires at wrong times. Creates "fighting the app" moments. | Let users draw freely. Add optional snap-to-shape as explicit opt-in toggle, never automatic. |
| Text tool | Writing and drawing together seems natural | Text is a completely different input paradigm (keyboard, fonts, rich text). Integrating text into a canvas coordinate system is non-trivial and pulls focus from drawing. | Defer to v2. Note: Freeform and Concepts both have text, but it's not their core draw. |
| Full color wheel + COPIC/HSL pickers | Power users want full color control | Color pickers are deep UI rabbit holes. A full COPIC wheel (as in Concepts) adds significant design and implementation work. Users are fine with a compact preset palette for MVP. | Ship with a curated palette of ~8 presets + recent colors. Add full picker post-validation. |
| Infinite undo history (deep stack) | "I want to undo 500 steps" | Deep undo stacks have memory implications on a device with limited RAM. Stroke-level undo is far harder than action-level and requires careful data structure design. | Reasonable undo depth (e.g., last 100 strokes). Communicate limit clearly. |
| Vector editing (node manipulation) | SVG-style editable strokes | Vector node editing (select anchor, move control points) is an entirely different UX and rendering pipeline from freehand drawing. Concepts spent years on this. | Ship raster/triangle-mesh strokes first. Vector editing is a v3+ effort. |
| File browser / document management | Multiple canvases, folders, tags | Adds a full document management layer (file picker, iCloud sync, conflict resolution). Endless Paper took years to do this well. | Single persistent canvas for MVP. Multiple canvases are a v1.x feature. |
| Brush engine with 100+ brushes | "More brushes = more value" | Users are overwhelmed by choice. Apps like Concepts and Procreate have spent years curating their brush libraries. A half-baked 100-brush set is worse than 3 great brushes. | Ship with pen, pencil, and eraser done exceptionally well. |

---

## Feature Dependencies

```
Infinite Canvas
    └──requires──> Custom Camera System (world {x,y,z} coordinates)
                       └──requires──> Double-precision world coords + Float GPU coords
                       └──requires──> Viewport culling (R-tree spatial index)
                                          └──requires──> Stroke storage (SQLite R*Tree)

Smooth Pen Stroke
    └──requires──> Metal rendering pipeline (MTKView + triangle strip meshes)
    └──requires──> Touch input pipeline (UIGestureRecognizer / UITouch coalesced)
        └──enhances──> Apple Pencil coalesced touches (240Hz)
        └──enhances──> Predicted touches (draw-ahead latency reduction)

Undo / Redo
    └──requires──> Stroke-level data model (each stroke is an addressable unit)
    └──requires──> Command stack (push on stroke-end, pop on undo)
    └──conflicts──> Blend-mode eraser (blend modes are non-reversible; eraser must store "erase stroke" as a first-class stroke entity to undo)

Eraser Tool
    └──requires──> Stroke rendering pipeline (to apply blend mode)
    └──enhances──> Stroke-accurate erase (requires stroke identity in data model)

Apple Pencil Pressure / Tilt
    └──requires──> Smooth pen stroke (variable width rendering already in pipeline)
    └──enhances──> Touch-count disambiguation (Pencil auto-detected via input device type)

Bookmark Navigation
    └──requires──> Custom camera system (to save/restore camera state)

Export (PNG/PDF)
    └──requires──> Off-screen Metal rendering to texture at output resolution
    └──requires──> Viewport culling (to know what to include in export bounds)

Layer System (deferred)
    └──requires──> Compositing render pipeline (render each layer to texture, composite)
    └──conflicts──> Blend-mode eraser approach (must change to per-layer alpha compositing)
    └──conflicts──> Single-texture rendering architecture

Collaboration (deferred)
    └──requires──> Persistent stroke data model (already needed for undo)
    └──requires──> CRDT/OT conflict resolution (new engineering domain)
    └──requires──> Server infrastructure (new operational domain)
```

### Dependency Notes

- **Undo/Redo requires stroke-level data model:** Strokes must be addressable units, not blobs of pixels. This is a data architecture decision that must happen in phase 1, not retrofitted.
- **Undo conflicts with blend-mode eraser:** If the eraser uses GPU blend modes to "paint over" strokes, undoing is impossible. The eraser must be stored as a first-class "erase stroke" entity in the data model.
- **Blend-mode eraser conflicts with Layer System:** A layer system requires per-layer compositing which breaks the blend-mode eraser approach. Deciding now to skip layers means the eraser approach is safe.
- **LOD simplification enhances Spatial Index:** R-tree spatial indexing tells you which strokes are in the viewport; LOD tells you how to simplify them at the current zoom level. Both work together.
- **Apple Pencil enhances Touch Disambiguation:** When Pencil is detected (UITouch.type == .pencil), the 1-finger-draw rule auto-upgrades — finger input becomes navigation only, Pencil draws.

---

## MVP Definition

### Launch With (v1)

Minimum viable product — validate the core infinite canvas drawing experience.

- [ ] Metal rendering at 60fps+ — without this, nothing else matters
- [ ] Infinite canvas with custom camera (pan + pinch-to-zoom) — the defining feature
- [ ] Smooth freehand pen stroke with pressure sensitivity — core drawing primitive
- [ ] Touch-count disambiguation (1 finger = draw, 2 fingers = navigate) — finger-first UX
- [ ] Apple Pencil coalesced touches (240Hz) — Pencil feels premium, not just "supported"
- [ ] Stroke eraser — drawing without erasing is a non-starter
- [ ] Undo / redo (two-finger tap / three-finger tap) — users will abandon without this
- [ ] Auto-save persistent canvas — work must survive app close
- [ ] 5-8 preset colors — enough to be useful, simple enough to ship
- [ ] Spatial indexing + LOD — performance must hold as canvas fills up

### Add After Validation (v1.x)

Add once core drawing loop is validated by users.

- [ ] Bookmarks — add when users report getting lost on large canvases
- [ ] Export to PNG/PDF — add when users ask to share or print work
- [ ] Canvas themes (dark, blueprint, etc.) — low effort, high delight, add once core is stable
- [ ] Multiple canvases / gallery — add when users need to manage more than one project
- [ ] Full color picker (HSL/RGB wheel + recent colors) — add when preset palette feels limiting
- [ ] Adaptive grid overlay — add for users who sketch notes and need alignment help

### Future Consideration (v2+)

Defer until product-market fit is established.

- [ ] Layer system — fundamental rendering architecture change; defer until use cases proven
- [ ] Text tool — different input paradigm; defer until drawing is excellent
- [ ] Vector editing / node manipulation — Concepts spent years on this; not MVP territory
- [ ] Collaboration / multiplayer — different product, different infrastructure
- [ ] AI shape recognition — opt-in only; complex to get right
- [ ] Brush engine expansion (pencil, marker, watercolor) — add after core pen is excellent
- [ ] Animation / time-lapse — Procreate's biggest 2024-2025 leap; out of scope for this app

---

## Feature Prioritization Matrix

| Feature | User Value | Implementation Cost | Priority |
|---------|------------|---------------------|----------|
| Metal rendering 60fps+ | HIGH | HIGH | P1 |
| Infinite canvas + camera | HIGH | HIGH | P1 |
| Smooth pen stroke | HIGH | HIGH | P1 |
| Touch-count disambiguation | HIGH | MEDIUM | P1 |
| Apple Pencil coalesced touches | HIGH | MEDIUM | P1 |
| Eraser tool | HIGH | MEDIUM | P1 |
| Undo / redo | HIGH | HIGH | P1 |
| Auto-save persistence | HIGH | HIGH | P1 |
| Preset color palette (8 colors) | MEDIUM | LOW | P1 |
| Spatial index + LOD | HIGH | HIGH | P1 |
| Bookmarks | MEDIUM | MEDIUM | P2 |
| Export to PNG/PDF | HIGH | MEDIUM | P2 |
| Canvas themes | MEDIUM | LOW | P2 |
| Multiple canvases / gallery | MEDIUM | HIGH | P2 |
| Full color picker | MEDIUM | MEDIUM | P2 |
| Grid overlay | LOW | LOW | P2 |
| Layer system | MEDIUM | HIGH | P3 |
| Text tool | MEDIUM | HIGH | P3 |
| Brush engine (pencil, marker) | MEDIUM | MEDIUM | P3 |
| Vector editing | LOW | HIGH | P3 |
| Collaboration | HIGH | HIGH | P3 |

**Priority key:**
- P1: Must have for launch
- P2: Should have, add when possible
- P3: Nice to have, future consideration

---

## Competitor Feature Analysis

| Feature | Endless Paper | Concepts | Procreate | Our Approach |
|---------|---------------|----------|-----------|--------------|
| Canvas type | Infinite (vector Fractile engine) | Infinite (vector) | Fixed canvas size (raster) | Infinite (Metal, triangle-strip raster strokes) |
| Drawing input | Finger + Apple Pencil | Finger + Apple Pencil | Finger + Apple Pencil | Finger (1-finger draw) + Apple Pencil |
| Touch navigation | 2-finger pan/zoom | 2-finger pan/zoom | 2-finger pan/zoom | 2-finger pan/zoom; auto-mode upgrade with Pencil |
| Undo/redo | Yes (gesture) | Yes (2-tap/3-tap) | Yes (2-tap gesture) | 2-finger tap undo / 3-finger tap redo |
| Pressure sensitivity | Yes (pen + brushes) | Yes (all tools) | Yes (industry benchmark) | Yes (Apple Pencil, width varies with pressure) |
| Palm rejection | Yes | Yes | Yes | Yes (UIKit automatic with PencilKit-style input) |
| Layer system | Yes (4 layers, revamped in v2) | Yes (unlimited) | Yes (advanced, blend modes) | No (deferred to v2) |
| Color system | Color wheel + palettes | COPIC + HSL + RGB | Advanced palettes + harmony | Preset palette v1, full picker v1.x |
| Undo depth | Unknown | Unknown | Unknown | Last ~100 strokes |
| Export | PNG, JPG, HEIC, PDF, video, website | PDF, JPG, PNG, PSD, SVG, DXF | PNG, JPG, PSD, PDF, GIF, MP4 | None v1 — PNG/PDF in v1.x |
| Bookmarks | Yes (hierarchical folders) | No (infinite pan implied) | No (canvas is finite) | Yes (camera state save/restore) — v1.x |
| Canvas themes | Yes (6 themes) | Grid/paper types only | Canvas color | Yes — v1.x (whiteboard, dark, blueprint) |
| Text tool | No | Yes | Yes | No — deferred to v2 |
| Shape recognition | No | Yes (optional) | QuickShape (hold) | No — explicitly anti-feature |
| Collaboration | No | No | No | No — explicitly deferred |
| Platform | iPad/iPhone | iOS, Android, Windows, ChromeOS | iPad/iPhone | iPad only (iPadOS 17+) |
| Price model | Free + IAP | Free + IAP/one-time | One-time $9.99 | TBD |

---

## Sources

- [Endless Paper official site](https://www.endlesspaper.app/) — feature list and manual
- [Endless Paper user manual](https://www.endlesspaper.app/manual.html) — detailed tool breakdown
- [Concepts feature list](https://concepts.app/en/features) — official feature catalog
- [Concepts vs Procreate comparison](https://concepts.app/en/concepts-vs-procreate/) — official comparison by Concepts team
- [MacStories review of Concepts](https://www.macstories.net/reviews/concepts-for-ipad-an-adaptable-infinite-canvas-to-suit-anyones-needs/) — third-party feature analysis
- [Procreate official site](https://procreate.com/procreate) — feature catalog
- [Procreate Wikipedia](https://en.wikipedia.org/wiki/Procreate_(software)) — feature history
- [Apple Freeform overview](https://www.apple.com/newsroom/2022/12/apple-launches-freeform-a-powerful-new-app-designed-for-creative-collaboration/) — Freeform feature set
- [Procreate Folio discussion: Endless Canvas](https://folio.procreate.com/discussions/3/6/61188) — user demand for infinite canvas
- [MPU Talk: Endless Paper vs Concepts](https://talk.macpowerusers.com/t/looking-for-help-choosing-between-endless-paper-vs-concepts/23016) — user perspective on trade-offs
- [Procreate undo gesture docs](https://help.procreate.com/articles/tvicQm-undo-and-redo) — gesture conventions
- [Concepts undo gesture docs](https://tophatch.helpshift.com/hc/en/3-concepts/faq/115-how-do-i-undo-or-redo-an-action/) — gesture conventions
- [MacRumors: Pencil pressure error at stroke start](https://forums.macrumors.com/threads/code-fix-pencil-pressure-error-at-start-of-stroke-in-3rd-party-apps-attn-art-note-app-devs.1938777/) — technical pitfall for pressure at stroke start

---

*Feature research for: Infinite canvas drawing app — iPadOS 17+*
*Researched: 2026-03-15*
