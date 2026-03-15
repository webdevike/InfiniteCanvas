# Project Research Summary

**Project:** InfiniteCanvas
**Domain:** Native iPad infinite canvas drawing app (Metal, SwiftUI, iPadOS 17+)
**Researched:** 2026-03-15
**Confidence:** HIGH

## Executive Summary

InfiniteCanvas is a native iPad drawing app built around an infinite canvas paradigm — the defining feature that competitors like Endless Paper and Concepts built their audiences on. The expert approach is unambiguous: Metal is the only rendering path that meets the 60–120fps bar users expect on ProMotion iPads, and it requires a specific architecture (two-pass offscreen texture accumulation + custom camera system) that must be established from day one. The entire stack is zero external dependencies — Swift 6.1, Metal, UIKit, and SQLite are all system frameworks. This means no package management, no compatibility concerns, and a codebase that compiles and ships with only Xcode.

The recommended build order follows a strict dependency graph: Camera and coordinate system first (pure math, no frameworks), then Metal rendering foundation, then touch input, then stroke geometry, then persistence. Skipping this order is the primary source of costly rewrites. The two decisions that are hardest to retrofit — storing world coordinates as `Double` (not `Float`) and using on-demand MTKView rendering (not continuous) — must both be made before the first stroke renders. Every other architectural choice flows naturally from these two.

The biggest risks are precision and latency. Float32 world coordinates produce visible jitter at high zoom and require a full coordinate rewrite to fix post-launch. Blocking the main thread during touch handling drops Apple Pencil's 240Hz coalesced samples, producing notched strokes that no amount of smoothing can recover. Both of these are cheap to prevent and expensive to fix. Treating the rendering loop, input pipeline, and persistence layer as separate concerns with clear protocol boundaries ensures each can be built, tested, and profiled independently.

## Key Findings

### Recommended Stack

The entire app is built on system frameworks: Swift 6.1 (strict concurrency enforced), Metal + MetalKit for GPU rendering, UIKit for touch input and MTKView hosting, SwiftUI for toolbar chrome only, and SQLite with the built-in R*Tree module for spatial persistence. There are no third-party dependencies. `CAMetalDisplayLink` (iOS 17+) replaces `CADisplayLink` for ProMotion-aware render loop timing on iPad Pro. Stroke smoothing uses centripetal Catmull-Rom implemented in ~30 lines of Swift — no library needed.

**Core technologies:**
- Swift 6.1 (Xcode 16.3+): Language — strict concurrency catches render/touch thread data races at compile time
- Metal + MTKView: GPU rendering — only option for 60–120fps with incremental stroke accumulation
- CAMetalDisplayLink: Render loop — ProMotion-aware frame pacing on iPad Pro (replaces CVDisplayLink-backed MTKView timer)
- UIKit (UIView subclass): Touch input — only way to access `coalescedTouches(for:)` and `predictedTouches(for:)` at full 240Hz Pencil resolution
- SwiftUI: Toolbar chrome only — clean integration via `UIViewRepresentable`; must not touch canvas rendering
- SQLite3 + R*Tree module: Persistence + spatial indexing — zero-dependency, ships on every iOS device, O(log n) viewport culling queries

See `/home/ike/code/InfiniteCanvas/.planning/research/STACK.md` for full alternatives analysis and version compatibility notes.

### Expected Features

Competitors Endless Paper, Concepts, and Procreate define user expectations for this category. Users will not tolerate missing undo, visible frame drops, or strokes that feel laggy. The infinite canvas itself and the premium Pencil experience are the core differentiators — these are what users specifically choose this category for.

**Must have (table stakes):**
- Metal rendering at 60fps+ — without this, nothing else matters; users notice immediately
- Infinite canvas with custom camera (pan + pinch-to-zoom) — the category-defining feature
- Smooth freehand pen stroke with pressure sensitivity — core drawing primitive
- Apple Pencil coalesced touches (240Hz) — separates "good" from "pro" quality
- Touch-count disambiguation (1 finger = draw, 2 fingers = navigate) — natural finger-first UX
- Eraser tool — drawing without erasing is a non-starter
- Undo / redo (two-finger tap / three-finger tap) — users abandon apps that lack this
- Auto-save persistent canvas — work must survive app close
- 5-8 preset colors — enough to be useful, simple enough to ship
- Spatial indexing (R-tree) + LOD — performance must hold as canvas accumulates strokes

**Should have (competitive differentiators):**
- Bookmarks / spatial navigation — users get lost on large canvases without anchors
- Export to PNG/PDF — users need to share work
- Canvas themes (dark, blueprint, warm) — low effort, high delight
- Multiple canvases / gallery — needed once users manage more than one project
- Full color picker (HSL/RGB wheel) — when preset palette feels limiting

**Defer (v2+):**
- Layer system — fundamental rendering architecture change; conflicts with blend-mode eraser approach
- Text tool — different input paradigm; pulls focus from drawing quality
- Vector editing — Concepts spent years on this; not this product's identity
- Collaboration / multiplayer — different product, different infrastructure domain
- AI shape recognition — explicit anti-feature; creates "fighting the app" moments

See `/home/ike/code/InfiniteCanvas/.planning/research/FEATURES.md` for full competitor analysis and dependency map.

### Architecture Approach

The architecture has five distinct layers with clean protocol boundaries: SwiftUI toolbar (tool state), UIKit CanvasView (touch capture and disambiguation), Stroke Pipeline (curve fitting + mesh generation), Metal Renderer (two-pass rendering with offscreen accumulation texture), and Data/Spatial Layer (SQLite + R*Tree + LRU cache). The key structural insight is that the Camera system is a pure Swift struct used by both input and rendering — it has no framework dependencies and can be unit-tested independently. The stroke pipeline (CurveFitter, MeshGenerator) is also pure Swift with no Metal imports, enabling CPU-side testing without a GPU.

**Major components:**
1. Camera (`struct Camera { x, y, z: Double }`) — world/screen coordinate transforms; ground truth for all spatial math
2. CanvasView (UIView subclass) — raw touch capture, coalesced/predicted touch extraction, 1/2-finger disambiguation
3. Stroke Pipeline (CurveFitter + MeshGenerator) — centripetal Catmull-Rom smoothing → triangle strip vertex buffers
4. Renderer (MTKViewDelegate) — two render passes: committed strokes → offscreen texture; offscreen + active stroke → drawable
5. StrokeStore (LRU cache + SQLite R*Tree) — viewport culling via R*Tree range query; background async persistence

The build order from ARCHITECTURE.md maps directly to phases: Camera → Metal rendering → Touch input → Stroke geometry → Persistence → LOD → SwiftUI toolbar. Each component is independently runnable and testable.

See `/home/ike/code/InfiniteCanvas/.planning/research/ARCHITECTURE.md` for full data flow diagrams and anti-pattern list.

### Critical Pitfalls

Eight critical pitfalls are documented, all with HIGH confidence from Apple developer forums and official docs.

1. **Float world coordinates** — Use `Double` for all world-space coordinates on the CPU. Convert to camera-relative `Float` immediately before GPU upload. This decision must be made in Phase 1 before any stroke rendering is implemented; retrofitting it post-launch is a full coordinate system rewrite.

2. **Blocking the main thread with touch processing** — Call `coalescedTouches(for:)` immediately at the top of `touchesMoved` and copy all samples before doing anything else. Defer mesh triangulation to the Metal render callback (`draw(in:)`), not the touch callback. Failure drops 240Hz Pencil samples permanently.

3. **Continuous MTKView rendering** — Set `mtkView.isPaused = true` and `mtkView.enableSetNeedsDisplay = true` from day one. Call `setNeedsDisplay()` only when something changes. Continuous rendering at 120fps while idle causes thermal throttling that ironically degrades drawing performance.

4. **No triple-buffer semaphore** — Use `DispatchSemaphore(value: 3)` pattern to cap frames-in-flight. Without it, the CPU races ahead of the GPU, producing correct-looking strokes with 100–200ms input lag. This structural pattern must be built into the initial Metal setup.

5. **Miter joint blowout** — Implement a miter limit (e.g., 4.0) from the start. Sharp-angle direction reversals common in handwriting cause the miter formula to diverge to infinity, producing full-screen spike artifacts. The standard behavior is bevel fallback when miter extension exceeds `miterLimit * strokeWidth`.

6. **R-tree Float32 precision** — SQLite's standard `rtree` stores coordinates as 32-bit floats internally. Use `rtree_i32` with scaled integer coordinates (multiply world coords by 1,000,000) or validate intersection results in Swift. Inserting `Double` world coordinates into a standard `rtree` produces incorrect culling at extreme canvas positions.

7. **SwiftUI state leaking into render loop** — Store shared mutable state in an `ObservableObject` reference type, not in SwiftUI `@State` values. The UIViewRepresentable coordinator must hold a reference to the model object; reading SwiftUI `@State` from inside `MTKDelegate.draw(in:)` produces race conditions.

8. **Predicted touch discard protocol** — Maintain separate `committedPoints` and `predictedPoints` arrays. Replace predicted points entirely each frame; never append them to the committed path. Incorrect flushing permanently corrupts stroke geometry with ghost segments.

See `/home/ike/code/InfiniteCanvas/.planning/research/PITFALLS.md` for the full "looks done but isn't" checklist and recovery cost estimates.

## Implications for Roadmap

Based on research, the architecture has a clear dependency graph that suggests 6 natural phases. The first two phases are entirely structural — no user-visible features — but they contain every irreversible decision. Skipping to features before the foundation is solid is the primary cause of costly rewrites in this domain.

### Phase 1: Foundation — Camera + Coordinate System + Metal Scaffold
**Rationale:** Camera transforms and the `Double`/`Float` coordinate boundary are the first architectural decisions that cannot be retrofitted. The R-tree Float32 precision decision (use `rtree_i32`) also belongs here since the schema is hard to migrate. This phase has no user-visible output but all subsequent phases depend on it.
**Delivers:** `Camera` struct with `screenToWorld`/`worldToScreen` transforms, basic MTKView + CAMetalDisplayLink setup, on-demand rendering configured, triple-buffer semaphore in place, SQLite schema with `rtree_i32` virtual table created.
**Avoids:** Float precision pitfall (Pitfall 1), continuous rendering pitfall (Pitfall 4), triple-buffer semaphore pitfall (Pitfall 6), R-tree precision pitfall (Pitfall 8).
**Research flag:** Standard patterns — well-documented Apple Metal setup. Skip deep research.

### Phase 2: Touch Input Pipeline
**Rationale:** Touch input must be architecturally correct before stroke rendering is built on top of it. Coalesced/predicted touch handling, touch-count disambiguation, and palm rejection are all easier to validate in isolation before the stroke pipeline consumes their output.
**Delivers:** CanvasView with `touchesBegan/Moved/Ended`, coalesced touch extraction at 240Hz, predicted touch separate buffer, 1-finger-draw/2-finger-navigate disambiguation, palm rejection (reject `.direct` touches when Pencil is active), ring buffer output to render callback.
**Avoids:** Main thread blocking pitfall (Pitfall 2), predicted touch corruption pitfall (Pitfall 3), touch grace period UX pitfall.
**Research flag:** Standard UIKit patterns. Skip deep research.

### Phase 3: Core Stroke Rendering
**Rationale:** Stroke pipeline and Metal two-pass rendering are co-dependent and should be built together. This is the highest-complexity phase and the core MVP value: strokes must feel premium before anything else matters. Miter limit must be built in from the start, not added later.
**Delivers:** Centripetal Catmull-Rom curve fitting, triangle strip mesh generation with miter limit, `MTLBuffer` pool, two-pass Metal rendering (offscreen accumulation texture + frame compositor), eraser as blend mode (`.destinationOut`), variable stroke width via Pencil pressure.
**Avoids:** Miter blowout pitfall (Pitfall 5), render-all-strokes anti-pattern.
**Research flag:** Triangle strip stroke mesh is a moderately documented pattern. Phase-level research recommended for the mesh generation + miter limit implementation details.

### Phase 4: Persistence + Spatial Indexing
**Rationale:** With the stroke model established, persistence can be added without disrupting the rendering pipeline. The stroke data model must treat eraser strokes as first-class entities now to support undo correctly — this is a dependency documented in FEATURES.md.
**Delivers:** SQLite persistence with `rtree_i32` bounding box index, async background writes (fire-and-forget from render thread), LRU in-memory cache, viewport culling via R-tree range query, LOD simplification via Douglas-Peucker at current zoom level, stroke-level undo/redo stack (persistent in SQLite with `deleted_at` approach), auto-save.
**Avoids:** Main-thread SQLite blocking, R-tree Float32 precision, loading all strokes at launch.
**Research flag:** Standard SQLite + R-tree patterns well-documented. Skip deep research. LOD integration with Metal render loop may benefit from targeted research.

### Phase 5: Complete MVP Polish
**Rationale:** With the rendering and persistence foundation proven, the remaining MVP features are UI concerns that can be layered on cleanly: color selection, toolbar, fullscreen UX, and pan/zoom inertia. SwiftUI/Metal state boundary must be implemented correctly here.
**Delivers:** SwiftUI toolbar (pen/eraser, 8 preset colors, stroke width), `ObservableObject` CanvasViewModel (no `@State` leakage into render loop), fullscreen canvas experience (`prefersStatusBarHidden`, `prefersHomeIndicatorAutoHidden`), pan/zoom camera interpolation (lerp on pinch release), pinch-to-zoom with UIPinchGestureRecognizer, ProMotion cadence verified.
**Avoids:** SwiftUI state race condition pitfall (Pitfall 7), ProMotion jitter, status bar reappearance on rotation.
**Research flag:** Standard SwiftUI/UIKit integration patterns. Skip deep research.

### Phase 6: Post-MVP Enhancements (v1.x)
**Rationale:** These features add significant user value but have no blocking dependencies on each other. Prioritize by user feedback after MVP launch.
**Delivers:** Bookmarks (camera state save/restore), export to PNG/PDF (off-thread GPU readback via `MTLTexture.getBytes`), canvas themes (dark, blueprint, warm), multiple canvases / gallery view, full color picker (HSL/RGB wheel + recent colors), adaptive grid overlay.
**Avoids:** GPU readback on main thread (export must be async).
**Research flag:** Export via Metal texture readback may need targeted research. Other features are standard patterns.

### Phase Ordering Rationale

- **Camera before Metal:** Metal shaders need the camera-to-NDC transform. Building Camera first means the renderer has correct uniforms from frame one.
- **Touch before Stroke:** The stroke pipeline consumes touch output. Validating the input pipeline in isolation means stroke problems are stroke problems, not touch problems.
- **Stroke before Persistence:** The stroke model (point arrays, bounding boxes, eraser-as-stroke) must be finalized before the SQLite schema is written. Schema migrations after the fact are avoidable.
- **Undo in Phase 4 (not later):** Undo requires the eraser to be a first-class stroke entity. This conflicts with adding layers later, but since layers are deferred to v2+, the eraser-as-stroke approach is safe and must be established with the persistence layer.
- **LOD with Persistence (Phase 4):** LOD simplification is tied to the spatial indexing pipeline — both operate on the same stroke data at render time. Building them together avoids a second refactor pass.

### Research Flags

Phases likely needing deeper `/gsd:research-phase` during planning:
- **Phase 3 (Core Stroke Rendering):** Triangle strip mesh generation with miter limit is moderately documented but has known implementation traps (the "Drawing Lines is Hard" problem). Research the exact triangulation algorithm for variable-width strokes with bevel fallback before implementation.
- **Phase 6 (Export):** `MTLTexture.getBytes` for off-thread GPU readback has specific requirements around blitting to a shared-storage texture first. Research the correct async readback pattern before implementing.

Phases with standard patterns (skip research):
- **Phase 1:** Metal + CAMetalDisplayLink setup is thoroughly documented by Apple.
- **Phase 2:** UIKit touch handling and coalesced/predicted touch APIs have official Apple sample code.
- **Phase 4:** SQLite WAL mode + R-tree queries are fully documented at sqlite.org.
- **Phase 5:** UIViewRepresentable + ObservableObject patterns are well-established.

## Confidence Assessment

| Area | Confidence | Notes |
|------|------------|-------|
| Stack | HIGH | All recommendations are Apple first-party frameworks verified against official docs and WWDC sessions. Zero-dependency constraint is fully achievable. |
| Features | HIGH | Grounded in direct competitor analysis of Endless Paper, Concepts, Procreate. Feature expectations for the category are well-understood. |
| Architecture | HIGH | Core Metal/UIKit patterns from Apple docs and Apple developer forums with Apple engineer confirmation. R-tree spatial integration pattern is MEDIUM — less documented for this exact use case. |
| Pitfalls | HIGH | Most verified via Apple developer forums, Apple Best Practices Guides, and multiple independent developer sources. R-tree Float32 precision is the most niche finding but well-supported by SQLite documentation. |

**Overall confidence:** HIGH

### Gaps to Address

- **LOD simplification integration:** Douglas-Peucker epsilon tuning relative to zoom level is described conceptually but not benchmarked. During Phase 4, calibrate epsilon values empirically on device with 1,000+ stroke canvases.
- **Offscreen texture invalidation on undo:** The two-pass offscreen accumulation texture must be rebuilt when strokes are undone. The rebuild strategy (full re-render vs. dirty region tracking) depends on undo frequency and canvas size. Decide during Phase 4; document the choice.
- **Export region selection:** FEATURES.md defers export to v1.x but does not define how the user selects the export region on an infinite canvas. This UX decision should be explored before Phase 6 starts.
- **Multiple canvas data model:** Moving from a single persistent canvas to a multi-canvas gallery requires a migration for existing users. Plan the schema extension during Phase 6 requirements, not during implementation.

## Sources

### Primary (HIGH confidence)
- Apple Developer Documentation: MTKView, Metal rendering, CAMetalDisplayLink — stack and architecture foundation
- Apple Developer Documentation: coalesced touches, predicted touches, UITouch Pencil APIs — input pipeline
- Apple WWDC24: "Squeeze the most out of Apple Pencil" — Pencil Pro APIs
- Apple Metal Best Practices Guide: triple buffering, frame rate — critical pitfalls
- SQLite.org: R*Tree Module documentation — spatial indexing and `rtree_i32`
- Apple Developer Forums: Drawing app using Metal slows down (confirmed by Apple engineers) — offscreen texture pattern

### Secondary (MEDIUM confidence)
- Endless Paper, Concepts, Procreate feature analysis — competitor feature baseline
- Matt DesLauriers: "Drawing Lines is Hard" — triangle strip miter pitfalls
- tldraw camera system documentation — Double/Float coordinate model inspiration
- infinitecanvas.cc: camera lesson — camera math patterns
- Godot Engine: emulating double precision on GPU — precision boundary techniques

### Tertiary (LOW confidence)
- Point-Free: SQLiteData 1.0 — SwiftData limitations (third party, used to validate the "avoid SwiftData" recommendation)
- Casual Programmer: iPad Dev Notes — palm rejection and touch type checking (single source)

---
*Research completed: 2026-03-15*
*Ready for roadmap: yes*
