# Architecture Research

**Domain:** Metal-based infinite canvas drawing app (iPadOS)
**Researched:** 2026-03-15
**Confidence:** HIGH (core Metal/UIKit patterns from Apple docs; MEDIUM for spatial indexing integration patterns)

## Standard Architecture

### System Overview

```
┌─────────────────────────────────────────────────────────────────────┐
│                         UI Layer (SwiftUI)                           │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────────────────┐   │
│  │   Toolbar    │  │  Tool State  │  │  UIViewRepresentable     │   │
│  │  (pen/erase) │  │  (ObsObject) │  │  (CanvasView bridge)     │   │
│  └──────────────┘  └──────────────┘  └────────────┬─────────────┘   │
└───────────────────────────────────────────────────┼─────────────────┘
                                                    │
┌───────────────────────────────────────────────────▼─────────────────┐
│                      Input Layer (UIKit)                             │
│  ┌────────────────────────────────────────────────────────────────┐  │
│  │              CanvasView (UIView subclass)                       │  │
│  │  touchesBegan / touchesMoved / touchesEnded (override)         │  │
│  │  ┌──────────────────────┐  ┌──────────────────────────────┐    │  │
│  │  │  Touch Disambiguator  │  │  Apple Pencil Handler        │    │  │
│  │  │  (1 finger = draw,   │  │  (coalescedTouches,          │    │  │
│  │  │   2 fingers = nav)   │  │   predictedTouches, 240Hz)   │    │  │
│  │  └──────────┬───────────┘  └──────────────┬───────────────┘    │  │
│  └─────────────┼────────────────────────────────┼──────────────────┘  │
└────────────────┼────────────────────────────────┼────────────────────┘
                 │                                │
     Draw Intent │                    Navigate Intent
                 │                                │
┌────────────────▼────────────────┐  ┌────────────▼────────────────────┐
│       Stroke Pipeline           │  │        Camera System             │
│  ┌──────────────────────────┐   │  │  ┌──────────────────────────┐   │
│  │  Point Accumulator       │   │  │  │  Camera { x, y, z }      │   │
│  │  (raw touch → world pts) │   │  │  │  (Double world coords)   │   │
│  └──────────┬───────────────┘   │  │  └──────────┬───────────────┘   │
│             │                   │  │             │                    │
│  ┌──────────▼───────────────┐   │  │  screenToWorld(point)           │
│  │  Centripetal Catmull-Rom │   │  │  worldToScreen(point)           │
│  │  Curve Fitter            │   │  │             │                    │
│  └──────────┬───────────────┘   │  └─────────────┼────────────────────┘
│             │                   │                │
│  ┌──────────▼───────────────┐   │                │
│  │  Triangle Strip Mesh     │   │                │
│  │  Generator               │   │                │
│  │  (variable-width quads)  │   │                │
│  └──────────┬───────────────┘   │                │
└─────────────┼───────────────────┘                │
              │                                    │
┌─────────────▼────────────────────────────────────▼────────────────────┐
│                     Rendering Engine (Metal / MTKView)                 │
│  ┌────────────────────────────────────────────────────────────────┐    │
│  │                   Renderer (MTKViewDelegate)                    │    │
│  │  ┌─────────────────────┐      ┌─────────────────────────────┐  │    │
│  │  │  Offscreen Canvas   │      │   Frame Compositor          │  │    │
│  │  │  Texture            │  →   │   (canvas tex → drawable)   │  │    │
│  │  │  (accumulated draws)│      │   + active stroke overlay   │  │    │
│  │  └─────────────────────┘      └─────────────────────────────┘  │    │
│  │                                                                  │    │
│  │  Render Pass 1: New stroke geometry → offscreen texture         │    │
│  │  Render Pass 2: offscreen texture + in-flight stroke → screen   │    │
│  └────────────────────────────────────────────────────────────────┘    │
│                                                                         │
│  MTLBuffer pool  │  Pipeline states  │  Uniform buffer (camera matrix) │
└─────────────────────────────────────────────────────────────────────────┘
              │
┌─────────────▼─────────────────────────────────────────────────────────┐
│                     Data & Spatial Layer                               │
│  ┌────────────────────────────────────────────────────────────────┐    │
│  │  StrokeStore                                                    │    │
│  │  ┌───────────────────┐    ┌──────────────────────────────────┐ │    │
│  │  │  In-Memory Cache  │    │  SQLite + R*Tree virtual table   │ │    │
│  │  │  (LRU, hot tiles) │    │  rtree(id, minX, maxX, minY, maxY│ │    │
│  │  └───────────────────┘    │  strokes(id, bbox, pointsBLOB)   │ │    │
│  │                           └──────────────────────────────────┘ │    │
│  └────────────────────────────────────────────────────────────────┘    │
│                                                                         │
│  ViewportCuller: R-tree range query → visible stroke IDs               │
│  LODSelector: zoom level → Douglas-Peucker epsilon → simplified mesh   │
└─────────────────────────────────────────────────────────────────────────┘
```

### Component Responsibilities

| Component | Responsibility | Implementation |
|-----------|----------------|----------------|
| SwiftUI Toolbar | Tool selection (pen/eraser), color, line width | `@StateObject` tool model, `View` protocol |
| UIViewRepresentable bridge | Embeds MTKView into SwiftUI hierarchy | `makeUIView` / `updateUIView` |
| CanvasView | Raw touch event capture, gesture disambiguation | `UIView` subclass, `touchesBegan/Moved/Ended` override |
| Touch Disambiguator | Route 1-finger to draw, 2-finger to navigate | Touch count check at `touchesBegan` |
| Apple Pencil Handler | Extract coalesced (240Hz) + predicted touches | `event.coalescedTouches(for:)` + `event.predictedTouches(for:)` |
| Camera | World↔screen coordinate transforms, pan/zoom state | `struct Camera { x, y, z: Double }` |
| Point Accumulator | Convert screen touch points to world coords | `screenToWorld(point, camera)` using Double arithmetic |
| Curve Fitter | Centripetal Catmull-Rom smoothing | CPU-side, produces smooth world-space point arrays |
| Mesh Generator | Build triangle strip vertex buffers from curve | CPU-side per stroke, uploads to `MTLBuffer` |
| Renderer | Metal command encoding, two-pass rendering | `MTKViewDelegate`, offscreen texture + compositor |
| Offscreen Canvas Texture | Accumulate committed (finished) strokes | `MTLTexture`, load action `.load`, store action `.store` |
| Frame Compositor | Combine committed texture with in-progress stroke | Second render pass per frame |
| ViewportCuller | Return stroke IDs inside current viewport AABB | R-tree range query: `SELECT id WHERE minX <= ... AND maxX >= ...` |
| StrokeStore | CRUD for strokes; in-memory LRU + SQLite persistence | SQLite R*Tree virtual table + raw BLOB point data |
| LOD Selector | Choose stroke resolution by zoom level | Douglas-Peucker simplification at configurable epsilon |

## Recommended Project Structure

```
InfiniteCanvas/
├── App/
│   ├── InfiniteCanvasApp.swift      # App entry point
│   └── ContentView.swift            # Root SwiftUI view
│
├── UI/
│   ├── ToolbarView.swift            # SwiftUI pen/eraser toolbar
│   ├── ToolState.swift              # @Observable tool model
│   └── CanvasContainerView.swift    # UIViewRepresentable bridge
│
├── Canvas/
│   ├── CanvasView.swift             # UIView: raw touch capture
│   ├── TouchDisambiguator.swift     # 1-finger vs 2-finger routing
│   └── ApplePencilHandler.swift     # Coalesced + predicted touch extraction
│
├── Camera/
│   ├── Camera.swift                 # Camera { x, y, z: Double } + transforms
│   └── CameraController.swift       # Pan/zoom gesture → camera mutation
│
├── Stroke/
│   ├── StrokePoint.swift            # { position: SIMD2<Double>, pressure, velocity }
│   ├── Stroke.swift                 # Completed stroke with AABB + point array
│   ├── CurveFitter.swift            # Centripetal Catmull-Rom implementation
│   ├── MeshGenerator.swift          # Triangle strip builder from curve points
│   └── LODSimplifier.swift          # Douglas-Peucker at zoom-level epsilon
│
├── Rendering/
│   ├── Renderer.swift               # MTKViewDelegate, two-pass render loop
│   ├── RenderPipeline.swift         # MTLRenderPipelineState setup
│   ├── OffscreenTexture.swift       # Accumulated committed strokes texture
│   ├── VertexBufferPool.swift       # Reusable MTLBuffer allocation
│   └── Shaders.metal                # Vertex + fragment shaders
│
├── Spatial/
│   ├── ViewportCuller.swift         # R-tree range query wrapper
│   └── StrokeStore.swift            # LRU memory cache + SQLite persistence
│
└── Persistence/
    ├── Database.swift               # SQLite setup, R*Tree DDL
    └── StrokeSerializer.swift       # BLOB encode/decode for stroke points
```

### Structure Rationale

- **Canvas/ vs Rendering/:** Touch input and GPU rendering are separated by a protocol boundary. `CanvasView` produces `StrokePoint` arrays; `Renderer` consumes `MTLBuffer`. Neither knows the other's implementation.
- **Camera/ standalone:** Camera transforms are pure math used by both input (screen→world) and rendering (world→GPU NDC). Isolated for testability.
- **Stroke/ as domain layer:** Stroke geometry lives between input and GPU. `CurveFitter` and `MeshGenerator` are CPU-side and pure — no Metal imports.
- **Spatial/:** Viewport culling and persistence are coupled (same data, different access patterns). Co-located but separated into focused types.

## Architectural Patterns

### Pattern 1: Two-Pass Rendering (Offscreen Accumulation)

**What:** Committed strokes render once to an offscreen texture that persists between frames. Each frame composites the offscreen texture with any in-flight stroke being drawn.

**When to use:** Any drawing app where most strokes are static between frames. Prevents re-rendering thousands of completed strokes every frame.

**Trade-offs:** Memory cost of one full-resolution offscreen texture (~32MB for 2732x2048 RGBA). Erasing requires invalidating part of the texture and re-rendering from the store.

**Example:**
```swift
// Render Pass 1: committed stroke → offscreen texture
let committedPass = MTLRenderPassDescriptor()
committedPass.colorAttachments[0].texture = offscreenTexture
committedPass.colorAttachments[0].loadAction = .load   // preserve prior strokes
committedPass.colorAttachments[0].storeAction = .store

// Render Pass 2: offscreen + in-flight stroke → drawable
let framePass = MTLRenderPassDescriptor()
framePass.colorAttachments[0].texture = drawable.texture
framePass.colorAttachments[0].loadAction = .clear
// blit offscreen texture, then draw active stroke on top
```

### Pattern 2: World Coordinates + Camera-Relative GPU Uniforms

**What:** All stroke points are stored and processed in Double-precision world space. Before uploading to the GPU, points are converted to camera-relative Float coordinates. The GPU never sees absolute world coordinates.

**When to use:** Any infinite canvas. Without this, Float32 precision (~7 decimal digits) causes visible jitter at high zoom levels. Double precision (15 digits) in world space eliminates this.

**Trade-offs:** CPU performs a coordinate transform per vertex before buffer upload. This is negligible for stroke counts in the thousands.

**Example:**
```swift
struct CameraUniforms {
    var viewProjection: float4x4  // camera-relative transform for GPU
}

// Convert world point to camera-relative float before GPU upload
func worldToGPU(_ worldPoint: SIMD2<Double>, camera: Camera) -> SIMD2<Float> {
    let relative = worldPoint - SIMD2<Double>(camera.x, camera.y)
    return SIMD2<Float>(Float(relative.x * camera.z), Float(relative.y * camera.z))
}
```

### Pattern 3: Touch Count Disambiguation at touchesBegan

**What:** At the first moment of contact, count active touches. 1 touch routes to the stroke pipeline; 2+ touches route to the camera controller. Once a gesture is classified, it stays in that mode until all fingers lift.

**When to use:** Any finger-first drawing app. The key insight: classify early and lock — don't try to dynamically re-route mid-gesture.

**Trade-offs:** A second finger added mid-stroke must cancel the stroke (or the current partial stroke is committed). This is the expected behavior (matches Procreate, Notability).

**Example:**
```swift
override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    let allTouches = event?.allTouches?.count ?? touches.count
    if currentMode == .idle {
        currentMode = allTouches == 1 ? .drawing : .navigating
    }
    // Once mode is set, additional fingers don't change it until touchesEnded
}
```

### Pattern 4: Predicted Touch Flush on Next Event

**What:** Predicted touches are appended to the active stroke mesh each frame to show a "lead" ahead of the finger. On the next `touchesMoved`, all previously predicted points are removed from the mesh before appending real + new predicted points.

**When to use:** Any drawing app prioritizing low-latency feel. Eliminates the perception of lag between finger and ink.

**Trade-offs:** Implementation complexity: must track which vertices are predicted vs confirmed in the buffer. Incorrect flushing causes visual artifacts (doubled or missing stroke segments).

**Example:**
```swift
// In touchesMoved handler:
// 1. Truncate vertex buffer back to lastConfirmedVertexCount
// 2. Append coalescedTouches(for:) → confirmed vertices
// 3. Append predictedTouches(for:) → predicted vertices (not saved to store)
// 4. Update lastConfirmedVertexCount = currentVertexCount - predictedCount
```

### Pattern 5: R-Tree Viewport Culling Before Rendering

**What:** Before each render, query the SQLite R*Tree with the current viewport AABB to get only stroke IDs that could be visible. Only those strokes are loaded and rendered.

**When to use:** Once the canvas has more than ~200 strokes. At thousands of strokes, O(n) iteration becomes the bottleneck.

**Trade-offs:** The R*Tree query is synchronous SQLite I/O. For very large canvases, this query should run on a background queue and results cached until the viewport changes significantly.

**Example:**
```sql
-- SQLite R*Tree range query for viewport culling
SELECT stroke_id FROM stroke_rtree
WHERE minX <= :viewportMaxX AND maxX >= :viewportMinX
  AND minY <= :viewportMaxY AND maxY >= :viewportMinY;
```

## Data Flow

### Drawing a Stroke (Hot Path)

```
Finger/Pencil contacts screen
    ↓
UIView.touchesBegan → TouchDisambiguator (mode = .drawing)
    ↓
UIView.touchesMoved → ApplePencilHandler
    ↓  coalescedTouches(for:) + predictedTouches(for:)
Point Accumulator → screenToWorld(point, camera) → [StrokePoint] (Double)
    ↓
CurveFitter → Catmull-Rom smooth [StrokePoint]
    ↓
MeshGenerator → triangle strip [Vertex] (Float, camera-relative)
    ↓
MTLBuffer upload (dynamic buffer, triple-buffered)
    ↓
MTKView draw(in:) called by Metal at 60-120fps
    ↓
Render Pass 2: offscreen texture + active mesh → drawable
    (user sees ink with zero committed overhead)

Finger lifts → touchesEnded
    ↓
Final curve fit + mesh generation → committed stroke mesh
    ↓
Render Pass 1: committed mesh → offscreen texture (persist)
    ↓
StrokeStore.insert(stroke):
    - Write BLOB to SQLite strokes table
    - Insert AABB into R*Tree virtual table
    - Add to LRU memory cache
```

### Navigating (Pan / Zoom)

```
2-finger gesture
    ↓
CameraController.handlePanZoom(gesture)
    ↓
Camera.x, Camera.y, Camera.z updated (Double)
    ↓
ViewportCuller.query(newViewportAABB) → [Stroke.ID]
    ↓
StrokeStore.load(ids) → strokes from LRU cache or SQLite
    ↓
All loaded strokes → re-mesh at current LOD (camera.z → epsilon)
    ↓
Offscreen texture invalidated / rebuilt from loaded strokes
    ↓
Renderer draws rebuilt texture in next frame
```

### Key Data Flows

1. **Touch → World coordinates:** Every raw touch point is immediately converted to Double world coordinates via `screenToWorld(point, camera)`. Screen coordinates are never stored in the stroke model.

2. **World coordinates → GPU:** At render time, world coords are transformed to camera-relative Floats. The GPU uniform buffer holds the camera matrix; the vertex buffer holds pre-transformed positions.

3. **Stroke completion → Persistence:** On `touchesEnded`, the stroke is finalized and written to SQLite in a background queue. The AABB (minX, maxX, minY, maxY) goes into the R*Tree; the full point array goes into a BLOB column. This is fire-and-forget from the render thread's perspective.

4. **Viewport change → Visible set:** On camera update, the culler performs an R*Tree range query. Results delta against the current in-memory set: newly visible strokes are loaded (cache-first), no-longer-visible strokes are released from the LRU.

## Scaling Considerations

| Scale | Architecture Adjustments |
|-------|--------------------------|
| < 500 strokes | In-memory array suffices; R-tree and SQLite optional but recommended from day one |
| 500–10,000 strokes | R-tree culling becomes necessary; offscreen accumulation texture is critical |
| 10,000–100,000 strokes | Background SQLite reads required; tile-based memory management (load/unload spatial tiles); LOD simplification essential at low zoom |
| 100,000+ strokes | Consider tiled offscreen textures (re-render only dirty tiles); geometry instancing for repeated marks |

### Scaling Priorities

1. **First bottleneck:** Rendering all strokes every frame. Fix: two-pass offscreen accumulation (this is the design from day one).
2. **Second bottleneck:** Loading all strokes into memory. Fix: R-tree viewport culling with LRU cache — only visible strokes reside in memory.
3. **Third bottleneck:** Mesh generation CPU cost at extreme stroke counts. Fix: LOD simplification — fewer vertices at low zoom via Douglas-Peucker.

## Anti-Patterns

### Anti-Pattern 1: Store Stroke Points in Screen Space

**What people do:** Save touch points as pixel coordinates (x: CGFloat, y: CGFloat) relative to the view.

**Why it's wrong:** When the user pans or zooms, all screen-space strokes must be recalculated. Worse, precision loss accumulates over many zoom operations, causing strokes to drift or jitter.

**Do this instead:** Immediately convert to world coordinates (Double) in `touchesBegan`. Screen space is ephemeral; world space is the ground truth.

### Anti-Pattern 2: Render All Strokes Every Frame

**What people do:** Keep a flat array of strokes and iterate the full array in `draw(in:)`, encoding draw calls for every stroke.

**Why it's wrong:** Performance degrades linearly with stroke count. At ~500 strokes this becomes noticeable; at 5,000 it's unusable.

**Do this instead:** Use the offscreen accumulation texture. Committed strokes are drawn once and accumulated. Only the active stroke (one mesh) is re-drawn each frame.

### Anti-Pattern 3: UIScrollView for Infinite Canvas

**What people do:** Wrap the drawing surface in a `UIScrollView` for pan/zoom.

**Why it's wrong:** `UIScrollView` has a finite content size. It cannot represent infinite zoom-to-precision drawing because the content size would need to approach infinity. It also fights with custom gesture recognition for drawing.

**Do this instead:** Custom camera system with `{x, y, z}` triple (tldraw-style). Pan/zoom are pure mathematical transforms on the camera, not scroll positions.

### Anti-Pattern 4: Single Render Pass (No Offscreen Texture)

**What people do:** Clear the drawable each frame and re-render every stroke from vertex data.

**Why it's wrong:** Every stroke drawn since app launch is re-encoded and re-rasterized every frame, even if nothing changed. GPU load grows without bound.

**Do this instead:** Two-pass rendering. Offscreen texture accumulates committed strokes. Frame compositor blits the texture (one textured quad) plus renders the single in-progress stroke.

### Anti-Pattern 5: Blocking Main Thread for SQLite

**What people do:** Write stroke data to SQLite synchronously in `touchesEnded`, on the main thread.

**Why it's wrong:** SQLite writes (especially with R*Tree index maintenance) can take 1-5ms. On the main thread, this causes visible frame drops that feel like "ink stutter" at the end of every stroke.

**Do this instead:** Write to SQLite on a dedicated serial background queue. The stroke is already in memory (LRU cache) so it renders immediately; persistence is fire-and-forget.

## Integration Points

### Internal Boundaries

| Boundary | Communication | Notes |
|----------|---------------|-------|
| SwiftUI ↔ CanvasView | `UIViewRepresentable` + `@Observable` ToolState | Tool changes flow SwiftUI → Canvas via binding; no direct Metal knowledge in SwiftUI |
| CanvasView ↔ Renderer | Protocol: `StrokeDelegate` — `strokeUpdated(mesh: MTLBuffer)` | Input layer never imports Metal directly; passes typed buffer handles |
| Camera ↔ Renderer | Renderer reads Camera as value type; camera is not Metal-aware | Camera is a pure Swift struct; Renderer converts to `float4x4` uniform |
| Stroke Pipeline ↔ StrokeStore | `StrokeStore.insert(stroke: Stroke)` — synchronous cache write, async SQLite | Stroke pipeline is unblocked; persistence happens out-of-band |
| ViewportCuller ↔ Renderer | Culler provides `[Stroke.ID]` per frame; Renderer requests meshes for those IDs | Culling and rendering are decoupled; cache mediation happens in StrokeStore |

### Build Order Implications

The architecture has a clear dependency graph that maps directly to phase order:

```
1. Camera + coordinate transforms       (no dependencies — pure math)
2. MTKView + basic Metal rendering      (depends on Camera for uniforms)
3. Touch input + disambiguation         (depends on Camera for screenToWorld)
4. Stroke model + curve fitting         (depends on Touch for input points)
5. Mesh generation + GPU upload         (depends on Stroke + Rendering)
6. Offscreen accumulation texture       (depends on working Renderer)
7. Spatial indexing + persistence       (depends on Stroke model)
8. LOD simplification                   (depends on Spatial + Stroke)
9. SwiftUI toolbar integration          (depends on all canvas components)
```

This ordering means each phase is runnable and testable independently: Camera can be unit-tested without Metal; basic rendering validates the pipeline before strokes; strokes can be drawn before persistence exists.

## Sources

- [Apple Developer Documentation: Leveraging touch input for drawing apps](https://developer.apple.com/documentation/UIKit/leveraging-touch-input-for-drawing-apps)
- [Apple Developer Documentation: Getting high-fidelity input with coalesced touches](https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/handling_touches_in_your_view/getting_high-fidelity_input_with_coalesced_touches)
- [Apple Developer Documentation: Minimizing latency with predicted touches](https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/handling_touches_in_your_view/minimizing_latency_with_predicted_touches)
- [tldraw Camera System Documentation](https://tldraw.dev/sdk-features/camera)
- [tldraw Canvas Rendering Pipeline (DeepWiki)](https://deepwiki.com/tldraw/tldraw/3.1-canvas-rendering)
- [vger: Metal 2D rendering library (Swift Package Registry)](https://swiftpackageregistry.com/audulus/vger)
- [MaLiang: Metal drawing library for iOS (GitHub)](https://github.com/Harley-xk/MaLiang)
- [SQLite R*Tree Module](https://www.sqlite.org/rtree.html)
- [How to implement Drawing App on iOS using Metal (Medium)](https://medium.com/@aldammit/how-to-implement-drawing-app-on-ios-using-metal-27f07723bd32)
- [Steve Ruiz: Creating a Zoom UI](https://www.steveruiz.me/posts/zoom-ui)
- [Infinite Canvas Tutorial: Camera (infinitecanvas.cc)](https://infinitecanvas.cc/guide/lesson-004)
- [Apple Developer Forums: Drawing app using Metal slows down](https://developer.apple.com/forums/thread/667466)
- [UIGestureRecognizerRepresentable Protocol (Apple Docs)](https://developer.apple.com/documentation/swiftui/uigesturerecognizerrepresentable)

---
*Architecture research for: Metal-based infinite canvas drawing app (iPadOS)*
*Researched: 2026-03-15*
