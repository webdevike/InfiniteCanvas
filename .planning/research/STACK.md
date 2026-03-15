# Stack Research

**Domain:** Native iPad drawing app — infinite canvas, Metal rendering, stylus input
**Researched:** 2026-03-15
**Confidence:** HIGH (system frameworks verified against Apple docs and current community practice)

## Recommended Stack

### Core Technologies

| Technology | Version | Purpose | Why Recommended |
|------------|---------|---------|-----------------|
| Swift | 6.1+ (Xcode 16.3+) | Language | The only first-class language for Apple platforms. Swift 6 strict concurrency catches data races at compile time — critical when a render thread and a touch-input thread share stroke data. |
| SwiftUI | iPadOS 17+ | Toolbar, tool picker, overlaid UI chrome | Declarative, integrates cleanly with UIKit canvas via `UIViewRepresentable`. Use only for static chrome — not for the canvas itself. |
| UIKit (MTKView via UIViewRepresentable) | iPadOS 17+ | Canvas host and touch routing | UIKit is the only way to get `touchesMoved` with coalesced + predicted touch arrays, which Metal needs. SwiftUI's gesture system loses the raw `UIEvent` needed for Pencil coalesced touches. |
| MetalKit (MTKView) | iPadOS 17+ | GPU render loop, drawable management | MTKView owns the `CAMetalLayer`, manages triple-buffered drawables, and calls the delegate on every vsync. It is the canonical "screen" for a Metal drawing app. |
| Metal (framework) | iPadOS 17+ | GPU rendering pipeline | Only option for pro-level drawing perf. Core Graphics redraws the entire context on each stroke update; Metal renders incrementally to an offscreen texture and blits per frame. Required for 60–120 fps on a large canvas. |
| CAMetalDisplayLink | iOS 17+ | Render loop timing for ProMotion | Introduced in iOS 17 to replace `CADisplayLink` + MTKView delegate for Metal apps. Provides correct frame pacing on ProMotion (120Hz) and adaptive refresh rate displays. Use this over MTKView's built-in timer when targeting iPad Pro. |

### Persistence & Spatial Indexing

| Technology | Version | Purpose | Why Recommended |
|------------|---------|---------|-----------------|
| SQLite (built-in) | iOS system (3.39+) | Stroke storage, metadata | Zero-dependency. Ships on every iOS device. Supports WAL mode for concurrent reads while writing. The project constraint is "zero external dependencies" — SQLite meets it. |
| SQLite R*Tree module (built-in) | iOS system | Spatial index for viewport culling | Ships as part of iOS's embedded SQLite. Enables O(log n) bounding-box queries: `SELECT stroke_id WHERE minX <= ? AND maxX >= ? AND minY <= ? AND maxY >= ?`. Eliminates full-table scans when loading visible strokes. No CocoaPods, no SPM package needed. |

### Input Handling

| Technology | Version | Purpose | Why Recommended |
|------------|---------|---------|-----------------|
| UITouch + UIEvent coalesced/predicted touches | UIKit (iOS 9+, fully mature) | High-fidelity drawing input | `coalescedTouches(for:)` delivers up to 240Hz Pencil samples that UIKit would otherwise squash to 60Hz. `predictedTouches(for:)` extends the stroke 1 frame ahead for a zero-latency feel. These are the only APIs that surface full Pencil resolution. |
| UITouch.force / altitudeAngle / azimuthAngle | UIKit (iOS 9.1+) | Pressure, tilt, orientation | Standard Pencil 1 and 2 properties. Force drives variable stroke width. Altitude drives taper. Available on all Apple Pencil generations. |
| UITouch.rollAngle | UIKit (iOS 17.5+, Pencil Pro only) | Barrel roll for shaped brushes | New in Pencil Pro (2024). Exposed on both `UITouch` and `UIHoverGestureRecognizer`. Optional enhancement — not required for MVP. |
| UIPinchGestureRecognizer + UIPanGestureRecognizer | UIKit | Two-finger pan and pinch-to-zoom | Standard gesture recognizers with `gestureRecognizer(_:shouldRecognizeSimultaneouslyWith:)` returning `true`. Simpler than raw touch counting, and UIKit handles cancellation and interruption correctly. |

### Rendering Architecture Components

| Technology | Version | Purpose | Why Recommended |
|------------|---------|---------|-----------------|
| MTLTexture (offscreen canvas texture) | Metal | Persistent drawing surface | Render committed strokes to a single retained `MTLTexture`. Each frame: blit texture → drawable, then draw only the active (in-progress) stroke on top. Avoids re-rendering all strokes every frame. This pattern is confirmed by Apple's own forum guidance for drawing apps. |
| MTLBuffer (triangle strip mesh) | Metal | Per-stroke vertex data | Triangle strips are GPU-efficient for variable-width strokes. Each stroke becomes a flat ribbon: two vertices per control point at ±(normal × halfWidth). Indexed and non-indexed both viable; non-indexed is simpler for dynamic geometry. |
| MSL (Metal Shading Language) | Metal | Vertex + fragment shaders | Required. Vertex shader applies the camera transform (world → NDC). Fragment shader handles stroke color and blend modes (eraser uses `.destinationOut`). |
| Double (world coords) → Float (GPU) | Swift / Metal | Coordinate precision | World space uses `Double` (15 significant digits) to prevent jitter at extreme zoom. Camera-relative coords converted to `Float` before upload to GPU buffers. This is the tldraw camera model adapted for Metal. |

### Stroke Math

| Technology | Version | Purpose | Why Recommended |
|------------|---------|---------|-----------------|
| Centripetal Catmull-Rom (CPU, Swift) | — | Stroke smoothing | Passes through all input points (no overshoot), naturally handles non-uniform point spacing from variable Pencil speed, eliminates cusps. The centripetal variant is superior to uniform Catmull-Rom for drawing because it avoids self-intersections at sharp turns. No external library needed — ~30 lines of Swift. |
| R-tree bounding box (in-memory, runtime) | — | Viewport culling during render | Build a lightweight in-memory spatial structure from loaded strokes for frame-by-frame culling. SQLite R*Tree handles persistence; a simple sorted array or quadtree handles runtime queries. Only strokes whose bounding box intersects the viewport frustum are submitted to the GPU. |

### Development Tools

| Tool | Purpose | Notes |
|------|---------|-------|
| Xcode 16.3+ | Build, debug, profile | Required for Swift 6.1 and iOS 17 SDK. Use the Metal Debugger (GPU Frame Capture) to inspect render passes and texture state. |
| Instruments — Metal System Trace | GPU frame timing, command buffer latency | The primary profiling tool. Look for "CPU stalls waiting for drawable" — that signals buffer exhaustion (triple-buffer semaphore not held properly). |
| Instruments — Core Animation | FPS and hitch detection | Verifies 60/120Hz cadence. A Metal drawing app should have zero hitches on ProMotion once the offscreen-texture pattern is in place. |
| Instruments — Allocations | MTLBuffer and MTLTexture memory growth | Infinite canvases accumulate GPU memory if stroke buffers aren't evicted. Use this to verify the LRU tile cache is working. |
| Simulator (iPad Pro) | Quick iteration on layout and SwiftUI chrome | Metal rendering is functional in Simulator on Apple Silicon Macs but performance is not representative. Always profile on device. |

## Installation

This project has zero external dependencies by design. Everything ships with Xcode and the iOS SDK.

```bash
# No package manager setup required.
# All frameworks are system frameworks:
#   import Metal
#   import MetalKit
#   import UIKit
#   import SwiftUI
#   import QuartzCore   # for CAMetalDisplayLink
#   import SQLite3      # C API for SQLite + R*Tree
```

If direct SQLite C API feels verbose, GRDB.swift 7.x is a well-maintained thin wrapper (latest: 7.10.0, Feb 2026, requires Swift 6.1). However, GRDB does not provide first-class R*Tree query builder support — raw SQL strings are still needed for spatial queries. Given the project's zero-dependency constraint, stick with `SQLite3` directly.

## Alternatives Considered

| Category | Recommended | Alternative | When to Use Alternative |
|----------|-------------|-------------|-------------------------|
| Rendering | Metal (MTKView) | PencilKit (PKCanvasView) | PencilKit is correct for note-taking apps, journaling apps, or anything that just needs "pen on paper." It is a walled garden: you cannot customize the rendering pipeline, add custom blend modes, or implement infinite zoom with a custom camera. PencilKit's canvas coordinate space is bounded and does not support arbitrary zoom. |
| Rendering | Metal (MTKView) | Core Graphics (CALayer/UIView) | Core Graphics redraws the entire display context on every stroke update. Fine for static diagrams, unacceptable for continuous drawing at scale. Performance degrades linearly with canvas complexity. |
| Rendering | Metal (MTKView) | SwiftUI Canvas | SwiftUI Canvas is Metal-backed but the API does not expose the render loop, command buffers, or texture management. You cannot implement an offscreen canvas accumulation texture or custom blend modes. Good for charts and static graphics, not for drawing apps. |
| Render loop | CAMetalDisplayLink | MTKView built-in timer | MTKView's internal timer is backed by `CVDisplayLink` which does not adapt correctly to ProMotion variable refresh rates. `CAMetalDisplayLink` (iOS 17+) is the Apple-recommended replacement for ProMotion-aware frame pacing. |
| Persistence | SQLite (direct) | SwiftData | SwiftData as of 2025 is slower than Core Data, does not expose R*Tree or FTS5, performs automatic background saves that can silently fail, and is still not stable across iOS versions. Not appropriate for binary BLOB stroke data with spatial indexing requirements. |
| Persistence | SQLite (direct) | Core Data | Core Data is mature but its abstraction layer prevents direct R*Tree queries. The ORM overhead is unnecessary when the data model is simple (stroke_id, bounding_box, BLOB points). |
| Persistence | SQLite (direct) | GRDB.swift | GRDB is an excellent library (7.10.0, actively maintained). If the zero-dependency constraint is relaxed, GRDB improves safety with typed record protocols and async/await query support. R*Tree queries still require raw SQL. |
| Stroke smoothing | Centripetal Catmull-Rom | Cubic Bézier | Bézier requires manual control point computation and does not pass through input points. Catmull-Rom interpolates through all points, which is correct behavior for "draw where the finger went." |
| Input | UITouch raw + coalesced | UIGestureRecognizer only | Gesture recognizers do not expose `UIEvent.coalescedTouches` — you lose 240Hz Pencil samples. For drawing, raw `touchesMoved` is required; gesture recognizers are used alongside for pan/pinch navigation only. |

## What NOT to Use

| Avoid | Why | Use Instead |
|-------|-----|-------------|
| PencilKit (PKCanvasView) | Bounded canvas coordinate space, no access to Metal pipeline, no custom blend modes, no infinite zoom without complete reimplementation. Its "infinite paper" feel is faked with a large but finite canvas. | Metal (MTKView) with custom camera |
| SwiftUI Canvas for drawing | No render loop control, no command buffer access, no offscreen texture accumulation. Redraws entire canvas on every `setNeedsDisplay`. | MTKView via UIViewRepresentable |
| UIScrollView for pan/zoom | UIScrollView wraps content in a finite scroll area. "Infinite" zoom requires `zoomScale` to go past min/max, which UIScrollView clamps. Custom camera math is required. | Custom `CameraState { x, y, zoom }` with UIPinchGestureRecognizer |
| SwiftData for stroke persistence | No R*Tree support, no direct BLOB column control, performance regressions in 2024–2025, silent save failures. Not appropriate for spatial data. | SQLite3 directly with R*Tree module |
| Core Graphics for stroke rendering | Stateless redraw model. Every new point causes a full redraw of all strokes. O(n) render cost per touch event. | Metal offscreen texture accumulation (render new stroke segment only) |
| MaLiang (GitHub: Harley-xk/MaLiang) | Last commit December 2020. Abandoned. Would be a maintenance liability and likely incompatible with Swift 6 and iOS 17 APIs without significant patching. | Custom Metal pipeline (the project is simple enough; MaLiang added no unique value for this use case anyway) |
| vger (GitHub: audulus/vger) | Active (last push Dec 2025, 316 stars) but designed for vector UI rendering (Audulus synth), not stroke-based drawing. Its fragment-shader-only approach is efficient for resolution-independent shapes but adds unnecessary abstraction for triangle-strip stroke meshes. | Custom Metal pipeline |

## Stack Patterns by Variant

**If targeting only Apple Pencil (no finger drawing):**
- Set `MTKView.allowedTouchTypes = [.pencil]`
- Can remove touch-count disambiguation logic
- Still need predicted/coalesced touches for Pencil latency

**If adding undo/redo (stretch goal):**
- Store strokes as an append-only log in SQLite with a `deleted_at` timestamp
- Do NOT use in-memory stacks — they evaporate on app termination
- Replay from log on undo; mark as deleted on redo

**If adding export (stretch goal):**
- Render the canvas texture region to a `CGImage` via `MTLTexture.getBytes`
- Convert to `UIImage` for share sheet
- Do not attempt this on the main thread — GPU readback blocks

**If relaxing zero-dependency constraint:**
- GRDB.swift 7.10.0 (requires Swift 6.1 / Xcode 16.3) is the only external library worth adding
- Adds typed record protocols and `async`/`await` database access
- R*Tree spatial queries still need raw SQL strings

## Version Compatibility

| Component | Minimum OS | Notes |
|-----------|------------|-------|
| CAMetalDisplayLink | iOS 17.0 / iPadOS 17.0 | New in iOS 17. Below this, fall back to `CADisplayLink`. Project targets iPadOS 17+, so this is fine. |
| UITouch.rollAngle (Pencil Pro) | iPadOS 17.5 | Requires Apple Pencil Pro hardware. Check `touch.type == .pencil` and guard `#available(iPadOS 17.5, *)`. |
| SQLite R*Tree | iOS system (all versions) | Part of iOS's embedded SQLite. No version gate needed for iPadOS 17+. |
| Swift 6 strict concurrency | Xcode 16+ | Enable with `SWIFT_STRICT_CONCURRENCY = complete` in build settings. Render thread and touch thread must be carefully isolated. Metal command buffers are not `Sendable` — create and commit within same actor context. |

## Sources

- Apple Developer Documentation: [Using Metal to draw a view's contents](https://developer.apple.com/documentation/metal/using-metal-to-draw-a-view's-contents) — MTKView patterns
- Apple Developer Documentation: [CAMetalDisplayLink](https://developer.apple.com/documentation/quartzcore/cametaldisplaylink) — ProMotion-aware render loop (iOS 17+)
- Apple Developer Documentation: [Getting high-fidelity input with coalesced touches](https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/handling_touches_in_your_view/getting_high-fidelity_input_with_coalesced_touches) — 240Hz Pencil samples
- Apple Developer Documentation: [Minimizing latency with predicted touches](https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/handling_touches_in_your_view/minimizing_latency_with_predicted_touches) — draw-ahead prediction
- Apple WWDC24: [Squeeze the most out of Apple Pencil](https://developer.apple.com/videos/play/wwdc2024/10214/) — Pencil Pro APIs (rollAngle, squeeze)
- Apple WWDC21: [Optimize for variable refresh rate displays](https://developer.apple.com/videos/play/wwdc2021/10147/) — ProMotion frame pacing
- SQLite.org: [The SQLite R*Tree Module](https://www.sqlite.org/rtree.html) — spatial indexing built into iOS SQLite — HIGH confidence
- Apple Developer Forums: [Drawing app using Metal slows down](https://developer.apple.com/forums/thread/667466) — offscreen texture accumulation pattern confirmed by Apple engineers
- GitHub: [groue/GRDB.swift](https://github.com/groue/GRDB.swift) — v7.10.0, Feb 2026, actively maintained — HIGH confidence
- GitHub: [Harley-xk/MaLiang](https://github.com/Harley-xk/MaLiang) — last push Dec 2020, effectively abandoned — verified
- GitHub: [audulus/vger](https://github.com/audulus/vger) — last push Dec 2025, active but wrong use case for stroke drawing — verified
- Wikipedia: [Centripetal Catmull-Rom spline](https://en.wikipedia.org/wiki/Centripetal_Catmull%E2%80%93Rom_spline) — algorithm properties — HIGH confidence
- Point-Free: [SQLiteData 1.0](https://www.pointfree.co/blog/posts/184-sqlitedata-1-0-an-alternative-to-swiftdata-with-cloudkit-sync-and-sharing) — SwiftData limitations confirmed — MEDIUM confidence (third party)
- Swift.org: [Swift 6.2 Released](https://www.swift.org/blog/swift-6.2-released/) — concurrency model — HIGH confidence

---
*Stack research for: Native iPad infinite canvas drawing app (Metal, SwiftUI, iPadOS 17+)*
*Researched: 2026-03-15*
