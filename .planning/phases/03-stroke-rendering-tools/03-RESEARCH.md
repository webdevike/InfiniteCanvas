# Phase 3: Stroke Rendering + Tools - Research

**Researched:** 2026-03-15
**Domain:** Metal triangle-strip stroke mesh generation, Catmull-Rom curve fitting, two-pass offscreen rendering, eraser blend mode, SwiftUI toolbar integration
**Confidence:** HIGH (core patterns verified against Apple docs and project's own architecture research; miter limit math is well-established graphics theory; MEDIUM for specific eraser blend factor combination — cross-referenced from multiple Metal sources)

<phase_requirements>
## Phase Requirements

| ID | Description | Research Support |
|----|-------------|-----------------|
| RNDR-02 | Completed strokes render to an offscreen accumulation texture (two-pass rendering) | Two-pass Metal render pass pattern: committed strokes → offscreen `MTLTexture` (loadAction `.load`, storeAction `.store`); offscreen texture blitted + active stroke drawn → drawable each frame |
| RNDR-03 | Only the active in-progress stroke re-renders each frame | Offscreen texture accumulates committed strokes; each frame only re-encodes the single active stroke mesh on top of a blit of the offscreen texture |
| RNDR-05 | Strokes render as variable-width triangle strip meshes on GPU | Triangle strip: two vertices per spline sample at ±(perpendicular normal × halfWidth); one quad per segment; standard GPU drawing primitive for this problem domain |
| STRK-01 | Strokes smoothed with centripetal Catmull-Rom curve fitting (alpha=0.5) | ~30 lines of Swift; alpha=0.5 gives centripetal variant that avoids cusps and self-intersections; passes through all input points |
| STRK-02 | Stroke width varies by pressure (Apple Pencil) or velocity (finger) | `StrokePoint.pressure` already captured; velocity = distance/time between consecutive `StrokePoint` timestamps; map to halfWidth range (minWidth…maxWidth) |
| STRK-03 | Strokes have round caps at start/end | Fan triangles around the endpoint normal using N subdivisions (8–12 sufficient); or render a circle via fragment shader distance field |
| STRK-04 | Stroke joins use miter with fallback to bevel at miter limit | Miter length = halfWidth / sin(halfAngle); if > miterLimit × halfWidth, output two bevel triangles instead |
| TOOL-01 | User can switch between pen and eraser via SwiftUI toolbar | SwiftUI `HStack` with tool buttons; `@Observable` ToolState shared via reference to Coordinator; no SwiftUI state in render loop |
| TOOL-02 | Eraser strokes remove underlying content using blend mode rendering | Separate `MTLRenderPipelineState` with `blendingEnabled = true`, `sourceAlphaBlendFactor = .zero`, `destinationAlphaBlendFactor = .oneMinusSourceAlpha`, `rgbBlendOperation = .add`, `alphaBlendOperation = .add`; eraser writes to offscreen accumulation texture directly, reducing destination alpha |
</phase_requirements>

---

## Summary

Phase 3 delivers the core user-visible drawing experience: visible, premium-quality strokes on the infinite canvas. It has four interlocking concerns: (1) Catmull-Rom curve fitting to smooth raw `StrokePoint` arrays, (2) triangle-strip mesh generation from the smoothed curve with variable width and correct join geometry, (3) two-pass Metal rendering with an offscreen accumulation texture, and (4) a SwiftUI toolbar that safely connects tool state to the render pipeline.

The stroke mesh pipeline is CPU-side pure Swift: `CurveFitter` consumes `[StrokePoint]` and emits `[SIMD2<Double>]` curve samples; `MeshGenerator` converts those to `[StrokeVertex]` (Float, camera-relative) for GPU upload. This separation keeps both components unit-testable without a GPU. The Renderer gains an offscreen `MTLTexture` that persists between frames — completed strokes render once into it; each frame blits the texture plus the single in-progress stroke mesh. The eraser is a second `MTLRenderPipelineState` with a subtractive alpha blend that writes directly into the offscreen texture.

The highest implementation risk is the miter limit in the mesh generator. Sharp direction reversals (common in fast handwriting) cause the miter formula to diverge toward infinity, producing screen-filling spike artifacts. This must be built with a bevel fallback from the first commit — it cannot be patched on top of a simpler join implementation without reworking the triangulation. The SwiftUI toolbar is straightforward once the state boundary is respected: tool state lives in a reference-type `ToolState` (`@Observable`), owned by the Coordinator, never read from inside `draw(in:)` via SwiftUI mechanisms.

**Primary recommendation:** Build in this order — CurveFitter → MeshGenerator (with miter limit) → unit tests → offscreen texture → two-pass Renderer → eraser pipeline → SwiftUI toolbar. Test each in isolation before connecting to the next layer.

---

## Standard Stack

### Core
| Component | Source | Purpose | Why Standard |
|-----------|--------|---------|--------------|
| Centripetal Catmull-Rom (α=0.5) | Pure Swift, ~30 lines | Stroke smoothing | Passes through all control points; avoids cusps and self-intersections at sharp turns (uniform α=0 does not); no external library needed |
| Triangle strip mesh | Custom Swift `MeshGenerator` | Variable-width stroke geometry | Most GPU-efficient primitive for ribbon-like geometry; 2 vertices per segment, `drawPrimitives(type: .triangleStrip, ...)` |
| Miter + bevel join | Custom Swift in `MeshGenerator` | Stroke join geometry | Industry standard (matches SVG/Canvas2D behavior); bevel fallback when miter limit exceeded prevents infinite spikes |
| Fan cap geometry | Custom Swift in `MeshGenerator` | Round start/end caps | 8–12 fan triangles around the endpoint; simple, GPU-cheap |
| `MTLTexture` offscreen accumulation | Metal / system | Committed stroke persistence | Apple-confirmed pattern for drawing apps (Apple Developer Forums thread/667466): loadAction `.load`, storeAction `.store` |
| Two-pass render encoding | Metal command buffer | Separate committed vs active stroke rendering | Prevents re-encoding all strokes every frame; only in-progress stroke is re-rendered |
| Eraser blend pipeline state | Metal `MTLRenderPipelineState` | Remove pixels from offscreen texture | Subtractive alpha blend into the accumulation texture; separate pipeline from the pen pipeline |
| `@Observable` ToolState | SwiftUI / Observation framework | Tool selection shared between toolbar and renderer | Reference type; passed to Coordinator at setup; avoids SwiftUI `@State` leaking into render loop |

### Supporting
| Component | Source | Purpose | When to Use |
|-----------|--------|---------|-------------|
| `MTLBuffer` pool | Existing Renderer | Vertex buffer allocation | Reuse buffers across frames; pre-allocate for max expected vertex count per stroke |
| `SIMD2<Float>` vertices | simd framework | GPU vertex struct | Float precision is correct at GPU boundary after Double→Float camera-relative conversion |
| Velocity derivation | Computed from `StrokePoint.timestamp` + position | Finger width modulation | Distance between consecutive points divided by timestamp delta; clamp to avoid degenerate values |

### Alternatives Considered
| Instead of | Could Use | Tradeoff |
|------------|-----------|----------|
| Triangle strip join geometry | Round joins at every vertex | Round joins eliminate all miter artifacts but double the vertex count per join; acceptable alternative if miter limit implementation proves error-prone |
| Custom miter/bevel | Built-in `MTLStencilDescriptor` stencil ops | Stencil approaches can mask overdraw but don't solve the underlying spike geometry; custom miter math is simpler and correct |
| `@Observable` ToolState | Combine `PassthroughSubject` | Combine adds boilerplate; `@Observable` (iOS 17+, project target) is cleaner and avoids publisher subscription management |

**Installation:** No packages. System frameworks only: `Metal`, `MetalKit`, `simd`, `SwiftUI`.

---

## Architecture Patterns

### Recommended Project Structure (additions to existing)
```
InfiniteCanvas/
├── Stroke/                         # NEW — Phase 3 adds this group
│   ├── CurveFitter.swift           # Centripetal Catmull-Rom — pure Swift, no Metal
│   ├── MeshGenerator.swift         # Triangle strip builder — pure Swift, no Metal
│   └── StrokeVertex.swift          # GPU vertex struct (Float, camera-relative)
│
├── Rendering/                      # EXTENDS existing
│   ├── Renderer.swift              # Gains offscreen texture + two-pass encoding
│   ├── OffscreenTexture.swift      # NEW — manages persistent MTLTexture lifecycle
│   ├── RenderPipelineFactory.swift # NEW — creates pen + eraser pipeline states
│   └── Shaders.metal               # EXTENDS — adds stroke vertex + fragment shaders
│
├── UI/                             # NEW — Phase 3 adds this group
│   ├── ToolState.swift             # @Observable class: .pen / .eraser; owned by Coordinator
│   └── ToolbarView.swift           # SwiftUI HStack with tool buttons
│
└── App/
    └── ContentView.swift           # EXTENDS — wraps CanvasMetalView + ToolbarView
```

### Pattern 1: Centripetal Catmull-Rom Curve Fitting
**What:** Interpolate a smooth curve through all `StrokePoint` input samples. The centripetal variant (α=0.5) uses non-uniform parameterization based on the square root of chord length, preventing cusps and self-intersections at sharp turns.
**When to use:** After `touchesEnded` to fit the final committed stroke; incrementally during `touchesMoved` for the active stroke preview.

```swift
// Source: Wikipedia — Centripetal Catmull-Rom spline algorithm
// https://en.wikipedia.org/wiki/Centripetal_Catmull%E2%80%93Rom_spline
// alpha = 0.5 (centripetal), numSegments = interpolation density per span

func catmullRomSpline(p0: SIMD2<Double>, p1: SIMD2<Double>,
                      p2: SIMD2<Double>, p3: SIMD2<Double>,
                      alpha: Double = 0.5,
                      numSegments: Int = 10) -> [SIMD2<Double>] {
    func tj(_ ti: Double, _ pi: SIMD2<Double>, _ pj: SIMD2<Double>) -> Double {
        let d = pj - pi
        return pow(sqrt(d.x*d.x + d.y*d.y), alpha) + ti
    }
    let t0 = 0.0
    let t1 = tj(t0, p0, p1)
    let t2 = tj(t1, p1, p2)
    let t3 = tj(t2, p2, p3)

    var result: [SIMD2<Double>] = []
    for i in 0..<numSegments {
        let t = t1 + (t2 - t1) * Double(i) / Double(numSegments)
        let a1 = p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
        let a2 = p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
        let a3 = p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))
        let b1 = a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
        let b2 = a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))
        let c  = b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1))
        result.append(c)
    }
    return result
}
```

**Input requirement:** Catmull-Rom requires 4 points per span (p0, p1, p2, p3) where the curve is generated for the p1–p2 segment. For an N-point stroke, add phantom endpoints: duplicate the first and last point, giving N+2 points and N-1 spans.

### Pattern 2: Triangle Strip Mesh Generation with Miter + Bevel
**What:** Convert a sequence of smoothed curve samples with associated widths into a triangle strip ribbon. At each interior junction, compute a miter join; fall back to bevel if the miter extension would exceed the miter limit.
**When to use:** After CurveFitter emits the smooth curve; called per-frame for the active stroke, once-on-commit for completed strokes.

```swift
// Source: Graphics theory — "Drawing Lines is Hard" (Matt DesLauriers),
// standard SVG/Canvas2D miter limit formula.
// https://mattdesl.svbtle.com/drawing-lines-is-hard

struct StrokeVertex {
    var position: SIMD2<Float>  // camera-relative, GPU-ready
    var color: SIMD4<Float>
}

let miterLimit: Float = 4.0  // SVG default

func buildMesh(points: [SIMD2<Double>], widths: [Float],
               camera: Camera, color: SIMD4<Float>) -> [StrokeVertex] {
    guard points.count >= 2 else { return [] }
    var vertices: [StrokeVertex] = []

    func toGPU(_ p: SIMD2<Double>) -> SIMD2<Float> {
        // Camera-relative float conversion (the Double→Float boundary)
        let rel = p - SIMD2<Double>(camera.x, camera.y)
        return SIMD2<Float>(Float(rel.x * camera.z), Float(rel.y * camera.z))
    }

    func perp(_ d: SIMD2<Double>) -> SIMD2<Double> {
        let len = sqrt(d.x*d.x + d.y*d.y)
        guard len > 0 else { return SIMD2<Double>(0, 1) }
        return SIMD2<Double>(-d.y / len, d.x / len)
    }

    // Round start cap: fan triangles around p[0]
    // (see Pattern 4 for cap geometry)

    for i in 0..<(points.count - 1) {
        let p0 = points[i], p1 = points[i + 1]
        let halfW = widths[i] * 0.5
        let dir = p1 - p0
        let n = perp(dir)

        if i == 0 || i == points.count - 2 {
            // Endpoint: simple perpendicular offsets — no join needed
            let gpu0 = toGPU(p0)
            let gpuN = SIMD2<Float>(Float(n.x * Double(halfW)), Float(n.y * Double(halfW)))
            vertices.append(StrokeVertex(position: gpu0 + gpuN, color: color))
            vertices.append(StrokeVertex(position: gpu0 - gpuN, color: color))
        } else {
            // Interior join: compute miter
            let prevDir = points[i] - points[i - 1]
            let prevN = perp(prevDir)
            let miterDir = (n + prevN)
            let miterLen = miterDir.x*miterDir.x + miterDir.y*miterDir.y
            if miterLen > 0 {
                let miterScale = Float(2.0 / miterLen)
                let miterExt = halfW * miterScale
                if miterExt > miterLimit * halfW {
                    // Bevel fallback: two vertices per side
                    let gpuP = toGPU(p0)
                    let n1 = SIMD2<Float>(Float(prevN.x * Double(halfW)), Float(prevN.y * Double(halfW)))
                    let n2 = SIMD2<Float>(Float(n.x * Double(halfW)), Float(n.y * Double(halfW)))
                    vertices.append(StrokeVertex(position: gpuP + n1, color: color))
                    vertices.append(StrokeVertex(position: gpuP - n1, color: color))
                    vertices.append(StrokeVertex(position: gpuP + n2, color: color))
                    vertices.append(StrokeVertex(position: gpuP - n2, color: color))
                } else {
                    // Miter join
                    let gpuP = toGPU(p0)
                    let m = SIMD2<Float>(Float(miterDir.x / miterLen) * miterExt,
                                        Float(miterDir.y / miterLen) * miterExt)
                    vertices.append(StrokeVertex(position: gpuP + m, color: color))
                    vertices.append(StrokeVertex(position: gpuP - m, color: color))
                }
            }
        }
    }
    // Round end cap (mirror of start cap)
    return vertices
}
```

### Pattern 3: Two-Pass Offscreen Accumulation Rendering
**What:** The Renderer encodes two render passes per frame. Pass 1 draws only newly-completed stroke(s) into the persistent offscreen texture (loadAction `.load` preserves prior content). Pass 2 blits the offscreen texture to the drawable and draws the active in-progress stroke on top.
**When to use:** Every frame where the canvas is displayed.

```swift
// Source: Apple Developer Forums — "Drawing app using Metal slows down"
// https://developer.apple.com/forums/thread/667466
// Confirmed by Apple engineers as the correct pattern for drawing apps.

// --- Pass 1: Committed strokes → offscreen texture ---
let committedPass = MTLRenderPassDescriptor()
committedPass.colorAttachments[0].texture = offscreenTexture
committedPass.colorAttachments[0].loadAction = .load   // CRITICAL: preserve prior strokes
committedPass.colorAttachments[0].storeAction = .store

if let newStroke = pendingCommittedStroke {
    let enc = commandBuffer.makeRenderCommandEncoder(descriptor: committedPass)!
    enc.setRenderPipelineState(penPipelineState)
    enc.setVertexBuffer(newStroke.vertexBuffer, offset: 0, index: 0)
    enc.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride, index: 1)
    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: newStroke.vertexCount)
    enc.endEncoding()
    pendingCommittedStroke = nil
}

// --- Pass 2: Offscreen texture + active stroke → drawable ---
let framePass = view.currentRenderPassDescriptor!
framePass.colorAttachments[0].loadAction = .clear  // start fresh each frame

let enc2 = commandBuffer.makeRenderCommandEncoder(descriptor: framePass)!
// Blit offscreen texture (one textured full-screen quad)
enc2.setRenderPipelineState(blitPipelineState)
enc2.setFragmentTexture(offscreenTexture, index: 0)
enc2.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)  // oversized triangle

// Draw active stroke
if let active = activeStroke {
    enc2.setRenderPipelineState(penPipelineState)
    enc2.setVertexBuffer(active.vertexBuffer, offset: 0, index: 0)
    enc2.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride, index: 1)
    enc2.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: active.vertexCount)
}
enc2.endEncoding()
```

### Pattern 4: Round Cap Geometry
**What:** At the start and end of each stroke, render a fan of triangles centered on the endpoint to produce a smooth semicircular cap.
**When to use:** Appended to the triangle strip at stroke start and end by `MeshGenerator`.

```swift
// Source: Standard graphics technique — semicircle fan from endpoint
// N=10 fan triangles gives a smooth visual result at typical stroke widths.

func appendRoundCap(center: SIMD2<Double>, normal: SIMD2<Double>, halfWidth: Float,
                    flip: Bool, camera: Camera, color: SIMD4<Float>,
                    into vertices: inout [StrokeVertex]) {
    let fanCount = 10
    let startAngle: Double = flip ? .pi : 0
    let sweepDir: Double = flip ? -1 : 1
    let cx = Float(center.x - camera.x) * Float(camera.z)
    let cy = Float(center.y - camera.y) * Float(camera.z)
    let centerGPU = SIMD2<Float>(cx, cy)
    let hw = halfWidth

    for i in 0..<fanCount {
        let a0 = startAngle + sweepDir * .pi * Double(i) / Double(fanCount)
        let a1 = startAngle + sweepDir * .pi * Double(i + 1) / Double(fanCount)
        let v0 = SIMD2<Float>(Float(cos(a0)) * hw, Float(sin(a0)) * hw)
        let v1 = SIMD2<Float>(Float(cos(a1)) * hw, Float(sin(a1)) * hw)
        vertices.append(StrokeVertex(position: centerGPU, color: color))
        vertices.append(StrokeVertex(position: centerGPU + v0, color: color))
        vertices.append(StrokeVertex(position: centerGPU + v1, color: color))
    }
}
```

**Note:** Round caps use `.triangle` primitive type (not `.triangleStrip`) because the fan requires arbitrary connectivity. Encode caps in a separate draw call, or use an indexed buffer. Alternatively, render caps via a signed-distance circle in the fragment shader — zero extra vertices.

### Pattern 5: Eraser Pipeline State
**What:** A second `MTLRenderPipelineState` that writes to the offscreen accumulation texture with an alpha-subtracting blend mode. The eraser stroke renders into the offscreen texture in Pass 1, clearing destination alpha proportional to the eraser stroke's coverage.
**When to use:** When `ToolState.tool == .eraser` and a stroke is committed.

```swift
// Source: Metal blend mode theory + cross-referenced from Metal developer community
// The "destination out" blend equation in Metal terms:
//   result_alpha = src_alpha * 0 + dst_alpha * (1 - src_alpha)
//               = dst_alpha * (1 - src_alpha)
// This reduces destination alpha by the eraser stroke's alpha — full erase where
// eraser is opaque, partial erase where eraser is semi-transparent.

let eraserDescriptor = MTLRenderPipelineDescriptor()
eraserDescriptor.vertexFunction = library.makeFunction(name: "vertex_stroke")!
eraserDescriptor.fragmentFunction = library.makeFunction(name: "fragment_eraser")!
eraserDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
eraserDescriptor.colorAttachments[0].isBlendingEnabled = true
// RGB: leave color alone, just modify alpha
eraserDescriptor.colorAttachments[0].rgbBlendOperation = .add
eraserDescriptor.colorAttachments[0].sourceRGBBlendFactor = .zero
eraserDescriptor.colorAttachments[0].destinationRGBBlendFactor = .one
// Alpha: subtract eraser coverage from destination alpha
eraserDescriptor.colorAttachments[0].alphaBlendOperation = .add
eraserDescriptor.colorAttachments[0].sourceAlphaBlendFactor = .zero
eraserDescriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
```

**Fragment shader for eraser:**
```metal
// Returns white with alpha = eraser coverage (controls how much alpha is subtracted)
fragment float4 fragment_eraser(VertexOut in [[stage_in]]) {
    return float4(1.0, 1.0, 1.0, 1.0);  // full coverage eraser; fragment alpha drives blend
}
```

**Offscreen texture requirement:** The accumulation texture must have an alpha channel and the `MTKView.clearColor` alpha must be 0 (transparent) for the eraser to show the background through. Change `clearColor` from the current fully-opaque off-white to `MTLClearColor(red: 0.98, green: 0.98, blue: 0.97, alpha: 0.0)` on the **offscreen texture's** render pass, while the frame compositor fills the background on the drawable before blitting.

### Pattern 6: SwiftUI Toolbar — Safe State Boundary
**What:** Tool selection state lives in a `@Observable` reference type owned by the `Coordinator`. The SwiftUI toolbar observes this object to update its UI; the Coordinator reads it synchronously during `draw(in:)` without going through SwiftUI.
**When to use:** Any shared mutable state accessed by both SwiftUI and the Metal render loop.

```swift
// Source: Project PITFALLS.md pitfall #7 — SwiftUI state leaking into render loop
// @Observable requires iOS 17+ (project targets iPadOS 17+, so this is fine)

@Observable
final class ToolState {
    enum Tool { case pen, eraser }
    var activeTool: Tool = .pen
}

// In CanvasMetalView:
struct CanvasMetalView: UIViewRepresentable {
    @Bindable var toolState: ToolState  // observed by SwiftUI for toolbar UI

    func makeCoordinator() -> Coordinator {
        Coordinator(toolState: toolState)  // reference passed once at creation
    }
}

// In Coordinator.draw(in:):
let tool = toolState.activeTool  // safe: reference type, no SwiftUI @State read
let pipelineState = tool == .pen ? penPipelineState : eraserPipelineState
```

### Anti-Patterns to Avoid
- **Building the stroke mesh from scratch on every `touchesMoved`:** The mesh grows incrementally. Only triangulate new segments (from `lastCommittedIndex` onward), not the entire `committedPoints` array. Rebuilding from scratch causes O(n²) CPU work over the stroke lifetime.
- **Using `.clear` loadAction for the offscreen texture pass:** Setting `loadAction = .clear` on the offscreen texture wipes all prior strokes every frame. Must be `.load` to accumulate.
- **Storing world-space Float positions in `StrokeVertex`:** Vertices must be camera-relative Float. Convert in `MeshGenerator` at build time (not in the vertex shader) so the GPU never handles absolute world coordinates.
- **Miter limit without bevel fallback:** Implementing a miter limit that simply clamps (rather than switching to bevel geometry) produces flat spikes instead of smooth bevels.
- **Reading `ToolState` from `@State` in the render loop:** Even if it "works," it races. Pass the reference at `makeCoordinator` time.

---

## Don't Hand-Roll

| Problem | Don't Build | Use Instead | Why |
|---------|-------------|-------------|-----|
| Stroke smoothing | Custom Bézier with manual control points | Centripetal Catmull-Rom (built in ~30 Swift lines) | Catmull-Rom passes through all input points; Bézier requires separate control-point computation that introduces its own smoothing artifacts |
| Miter angle calculation | Custom angle-from-dot-product heuristic | Standard `miterLength = halfWidth / sin(halfAngle)` formula | The formula is exact; heuristics produce inconsistent join sizes across stroke widths |
| Velocity calculation | External physics library | Simple `distance(p[i], p[i-1]) / (t[i] - t[i-1])` | `StrokePoint.timestamp` already provides this; one-line formula is all that's needed |
| GPU blend state for eraser | Custom stencil-based masking | `MTLRenderPipelineState` with `isBlendingEnabled = true` and appropriate blend factors | Metal's fixed-function blend unit handles this at zero CPU cost; stencil adds unnecessary render pass complexity |
| Offscreen texture management | CADisplayLink-driven full-redraw | `loadAction = .load` on the accumulation texture render pass | The Apple-confirmed pattern for drawing apps; full-redraw costs O(n) per frame in stroke count |

**Key insight:** The stroke pipeline is custom code (no library can know this app's vertex layout, camera convention, or blend mode requirements), but the *algorithms* inside it (Catmull-Rom, miter formula) are pure math with exact formulations. Use the formulas, not novel approximations.

---

## Common Pitfalls

### Pitfall 1: Miter Joint Spike at Sharp Angles (CRITICAL)
**What goes wrong:** The miter extension formula `miterLength = halfWidth / sin(halfAngle)` diverges as the included angle approaches 0°. Sharp direction reversals in fast handwriting produce miter triangles that extend far off-screen, appearing as huge spikes.
**Why it happens:** Tests use smooth, slow curves. Fast scribbling produces near-180° reversals that never appear in test cases.
**How to avoid:** Compute miter extension FIRST; if it exceeds `miterLimit × halfWidth` (use 4.0 as the limit, same as SVG default), skip the miter and emit two bevel triangles (one from the previous segment's endpoint normal, one from the new segment's normal). This must be in the initial implementation — not added later.
**Warning signs:** Spike artifacts at sharp stroke turns; spikes visible only during fast drawing, not slow.

### Pitfall 2: Offscreen Texture loadAction = .clear
**What goes wrong:** All prior strokes disappear every frame. The canvas appears to "forget" completed strokes the moment the next frame renders.
**Why it happens:** `loadAction = .clear` is the Metal default for `MTLRenderPassDescriptor`; forgetting to set `.load` for the accumulation texture pass is an easy oversight.
**How to avoid:** Explicitly set `committedPass.colorAttachments[0].loadAction = .load` on the offscreen texture pass. Only the drawable's render pass (Pass 2) should use `.clear`.
**Warning signs:** Completed strokes disappear the moment a new touch begins.

### Pitfall 3: Rebuilding Entire Stroke Mesh on Every Touch Event
**What goes wrong:** CPU usage spikes linearly as a stroke grows longer. By 500 points, mesh construction during `touchesMoved` takes >16ms — dropping frames at 60fps.
**Why it happens:** The simplest mental model is to rebuild the full mesh each frame. It works for short strokes in testing.
**How to avoid:** Track `lastMeshedIndex` in the active stroke. Each call to the mesh builder starts from `lastMeshedIndex - 1` (overlap one point to ensure correct join geometry) and appends only new vertices. `lastMeshedIndex` advances after each build.
**Warning signs:** Frame rate drops proportional to stroke length; CPU profile shows `MeshGenerator` dominant during active drawing.

### Pitfall 4: Accumulation Texture Pixel Format Mismatch
**What goes wrong:** Offscreen texture pixel format doesn't match the drawable's format. Metal validation layer errors or incorrect rendering during the blit pass.
**Why it happens:** The drawable is `bgra8Unorm` (established in Phase 1 as a locked decision). Creating the offscreen texture with a different format (e.g., `rgba8Unorm`) causes descriptor incompatibility with the pen pipeline state.
**How to avoid:** Create the offscreen texture with `pixelFormat = .bgra8Unorm`, matching `CanvasMetalView.colorPixelFormat`. The eraser requires an alpha channel — `bgra8Unorm` has one. Set `MTKView.framebufferOnly = false` to allow reading from the drawable if ever needed for debugging.
**Warning signs:** Metal API validation errors mentioning pixel format mismatch; eraser draws black instead of erasing.

### Pitfall 5: Offscreen Texture Not Recreated on Drawable Size Change
**What goes wrong:** The offscreen texture was created at launch size. After a device rotation or split-screen resize, the drawable grows larger than the offscreen texture. The blit renders only a portion of the screen; the rest shows garbage or black.
**Why it happens:** `mtkView(_:drawableSizeWillChange:)` fires but the existing `Renderer` stub ignores it.
**How to avoid:** In `mtkView(_:drawableSizeWillChange:)`, recreate the offscreen texture at the new size and re-render all committed strokes into it. Since Phase 3 has no persistence layer yet, this means clearing the offscreen texture on resize (acceptable for Phase 3; Phase 4 will add proper re-render from persistent store).
**Warning signs:** Canvas appears cropped after device rotation; top/right portion of canvas shows black.

### Pitfall 6: Eraser Leaves Colored Pixels Where Alpha = 0
**What goes wrong:** Erased regions appear transparent when viewed over the offscreen texture, but show the stroke color (residual RGB) when composited over a colored background in Pass 2.
**Why it happens:** The eraser blend reduces alpha to 0 but leaves the RGB values intact. When the blit shader samples `texture.sample(s, uv)` and multiplies by alpha, it discards the color — but only if the blitter uses premultiplied-alpha compositing. If the blitter uses straight alpha, the leftover RGB becomes visible.
**How to avoid:** Use premultiplied alpha compositing in the blit shader: `float4 t = texture.sample(s, uv); return float4(t.rgb * t.a, t.a);`. Store strokes as premultiplied alpha in the offscreen texture.
**Warning signs:** Erased areas show a faint ghost of the stroke color when viewed over a colored background or when zoomed in.

### Pitfall 7: Active Stroke Not Cleared After Commit
**What goes wrong:** The committed stroke appears twice — once in the offscreen texture (correct) and once in the active-stroke draw call (stale reference). Double-drawn strokes appear darker or show blending artifacts.
**Why it happens:** After `touchesEnded`, the committed stroke is written to the offscreen texture, but `activeStroke` is not cleared before the next `draw(in:)` call.
**How to avoid:** In the flow from `touchesEnded` → commit to offscreen texture: set `activeStroke = nil` and `pendingCommittedStroke = completedStroke` in the same atomic update. The next `draw(in:)` encodes Pass 1 (once, with the pending stroke) then clears `pendingCommittedStroke`.
**Warning signs:** Completed strokes appear slightly darker than expected; Instruments shows an extra draw call per stroke after commit.

---

## Code Examples

### Width from Pressure and Velocity

```swift
// Source: Standard drawing app formula — project-specific calibration needed
let minWidth: Float = 1.5   // points, minimum stroke width
let maxWidth: Float = 12.0  // points, maximum stroke width

func strokeWidth(at index: Int, points: [StrokePoint]) -> Float {
    let point = points[index]
    if point.touchType == .pencil {
        // Pressure-driven: clamp force to prevent zero-width strokes
        let pressure = max(0.1, point.pressure)
        return minWidth + (maxWidth - minWidth) * pressure
    } else {
        // Velocity-driven: fast = thin, slow = wide
        guard index > 0 else { return (minWidth + maxWidth) * 0.5 }
        let prev = points[index - 1]
        let dx = point.x - prev.x
        let dy = point.y - prev.y
        let dt = max(0.001, point.timestamp - prev.timestamp)
        let velocity = sqrt(dx*dx + dy*dy) / dt
        // Empirical: velocity ~500 canvas units/sec = min width; ~50 = max width
        let normalizedVel = Float(min(1.0, velocity / 500.0))
        return maxWidth - (maxWidth - minWidth) * normalizedVel
    }
}
```

### Offscreen Texture Creation

```swift
// Source: Apple Metal documentation — MTLTextureDescriptor
// https://developer.apple.com/documentation/metal/mtltexturedescriptor

func makeOffscreenTexture(device: MTLDevice, size: CGSize, scale: CGFloat) -> MTLTexture {
    let descriptor = MTLTextureDescriptor()
    descriptor.width = Int(size.width * scale)
    descriptor.height = Int(size.height * scale)
    descriptor.pixelFormat = .bgra8Unorm  // LOCKED: match drawable format
    descriptor.usage = [.renderTarget, .shaderRead]
    descriptor.storageMode = .private  // GPU-only; fastest
    let texture = device.makeTexture(descriptor: descriptor)!
    return texture
}
```

### Pen Pipeline State

```swift
// Source: Metal framework documentation — MTLRenderPipelineDescriptor
// Standard alpha-blended pen stroke pipeline

func makePenPipelineState(device: MTLDevice, library: MTLLibrary) throws -> MTLRenderPipelineState {
    let descriptor = MTLRenderPipelineDescriptor()
    descriptor.vertexFunction = library.makeFunction(name: "vertex_stroke")
    descriptor.fragmentFunction = library.makeFunction(name: "fragment_stroke")
    descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
    descriptor.colorAttachments[0].isBlendingEnabled = true
    descriptor.colorAttachments[0].rgbBlendOperation = .add
    descriptor.colorAttachments[0].sourceRGBBlendFactor = .sourceAlpha
    descriptor.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
    descriptor.colorAttachments[0].alphaBlendOperation = .add
    descriptor.colorAttachments[0].sourceAlphaBlendFactor = .one
    descriptor.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
    return try device.makeRenderPipelineState(descriptor: descriptor)
}
```

### Metal Stroke Shaders (additions to Shaders.metal)

```metal
// Source: Project convention + standard Metal vertex/fragment pattern

struct StrokeVertexIn {
    float2 position [[attribute(0)]];
    float4 color    [[attribute(1)]];
};

struct StrokeVertexOut {
    float4 position [[position]];
    float4 color;
};

vertex StrokeVertexOut vertex_stroke(
    const device StrokeVertexIn* vertices [[buffer(0)]],
    uint vid [[vertex_id]]
) {
    StrokeVertexOut out;
    // Positions are already camera-relative Float — just promote to clip space
    // NDC: Metal uses [-1, 1] with Y up; screen Y is down, so negate Y
    float2 pos = vertices[vid].position;
    out.position = float4(pos.x, -pos.y, 0.0, 1.0);  // Y-flip for Metal NDC
    out.color = vertices[vid].color;
    return out;
}

fragment float4 fragment_stroke(StrokeVertexOut in [[stage_in]]) {
    return in.color;
}

fragment float4 fragment_eraser(StrokeVertexOut in [[stage_in]]) {
    // Alpha = 1 means full erase; the blend equation handles the rest
    return float4(0.0, 0.0, 0.0, in.color.a);
}
```

**NDC conversion note:** The current `vertex_fullscreen` shader works in pre-computed NDC. For stroke vertices that are in camera-relative screen pixels, the vertex shader must convert pixel coordinates to NDC: `ndcX = (pixelX / viewportWidth) * 2 - 1`, `ndcY = -(pixelY / viewportHeight) * 2 + 1`. The viewport dimensions are uploaded as part of `CameraUniforms` or a separate uniform.

### Toolbar SwiftUI View

```swift
// Source: Standard SwiftUI pattern + project conventions (no PencilKit)

struct ToolbarView: View {
    @Bindable var toolState: ToolState

    var body: some View {
        HStack(spacing: 16) {
            Button {
                toolState.activeTool = .pen
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(toolState.activeTool == .pen ? .blue : .secondary)
            }

            Button {
                toolState.activeTool = .eraser
            } label: {
                Image(systemName: "eraser")
                    .foregroundStyle(toolState.activeTool == .eraser ? .blue : .secondary)
            }
        }
        .padding(12)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
```

---

## State of the Art

| Old Approach | Current Approach | When Changed | Impact |
|--------------|------------------|--------------|--------|
| Redraw all strokes every frame | Offscreen accumulation texture (two-pass) | Long-standing Metal best practice; Apple forum confirmation 2021+ | O(1) frame cost regardless of stroke count |
| Uniform Catmull-Rom (α=0) | Centripetal Catmull-Rom (α=0.5) | Algorithm refinement well-known in graphics literature | Eliminates cusps and self-intersections at sharp turns |
| Simple perpendicular joins (no miter) | Miter join with bevel fallback | Graphics standard since PostScript era | Eliminates spike artifacts in fast handwriting |
| Separate erase-by-redraw | Blend-mode eraser into offscreen texture | Metal blend mode availability from day one | Real-time erase without re-rendering all strokes |
| `@ObservableObject` + `@Published` | `@Observable` macro (iOS 17+) | Swift 5.9 / iOS 17 (2023) | Simpler reference type without Combine boilerplate |

**Deprecated/outdated:**
- `CoreGraphics` eraser (white-paint on white background): incorrect for non-white backgrounds; invisible over any colored or textured surface.
- Stroke-as-Bézier with manual control points: Catmull-Rom is strictly superior for drawing because it interpolates through sampled points.

---

## Open Questions

1. **Incremental mesh build during active stroke**
   - What we know: Full rebuild is O(n); incremental from `lastMeshedIndex` is O(1) per touch event.
   - What's unclear: The overlap index (start from `lastMeshedIndex - 1` vs `lastMeshedIndex - 2`) needs empirical validation to ensure join geometry at the seam is correct.
   - Recommendation: Implement with 2-point overlap; if join seam is visible in testing, increase to 3.

2. **Width smoothing between consecutive samples**
   - What we know: Raw pressure/velocity values change rapidly between consecutive touch samples, causing jerky width variation.
   - What's unclear: Whether a simple exponential moving average (e.g., `smoothedWidth = 0.8 * prevWidth + 0.2 * rawWidth`) is sufficient or whether a more sophisticated Kalman filter is needed.
   - Recommendation: Start with EMA; tune the coefficient empirically with an Apple Pencil on a test device.

3. **NDC coordinate conversion in vertex shader**
   - What we know: Stroke vertices are camera-relative screen pixels; the vertex shader must convert to Metal NDC space. Viewport size must be uploaded as a uniform.
   - What's unclear: Whether to extend `CameraUniforms` with viewport size or create a separate `ViewportUniforms` struct.
   - Recommendation: Extend `CameraUniforms` with `SIMD2<Float> viewportSize`; this keeps the uniform upload to one `setVertexBytes` call per pass.

4. **Eraser rendering into offscreen texture vs. masking**
   - What we know: The blend-mode eraser writes to the offscreen accumulation texture; this works for Phase 3 since there is no persistence layer yet.
   - What's unclear: In Phase 4, when the offscreen texture must be rebuilt on undo/redo, the eraser strokes must be replayed in correct order. The eraser must be stored as a first-class stroke (type: eraser) rather than a destructive edit to the texture.
   - Recommendation: Store eraser strokes identically to pen strokes, with a `type: .eraser` flag. This is already the Phase 4 design (see SUMMARY.md); no action needed in Phase 3 other than not making the texture the source of truth for undo.

---

## Validation Architecture

### Test Framework
| Property | Value |
|----------|-------|
| Framework | XCTest (Xcode built-in) |
| Config file | InfiniteCanvas.xcodeproj (no separate config file) |
| Quick run command | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/StrokeTests` |
| Full suite command | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'` |

### Phase Requirements → Test Map

| Req ID | Behavior | Test Type | Automated Command | File Exists? |
|--------|----------|-----------|-------------------|-------------|
| STRK-01 | Catmull-Rom produces smooth curve through all input points | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testCatmullRomPassesThroughControlPoints` | Wave 0 |
| STRK-01 | Centripetal variant (alpha=0.5) produces no cusps on sharp turns | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testCatmullRomNoCusps` | Wave 0 |
| STRK-02 | Pencil pressure maps to stroke width proportionally | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testPressureMapsToWidth` | Wave 0 |
| STRK-02 | High finger velocity produces narrower stroke | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testVelocityMapsToWidth` | Wave 0 |
| STRK-03 | Mesh for 2-point stroke has round cap vertices at both ends | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testRoundCapsPresent` | Wave 0 |
| STRK-04 | Sharp-angle join (< 29°) produces bevel, not miter | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testMiterLimitBevelFallback` | Wave 0 |
| STRK-04 | Miter extension for 90° join is <= miterLimit × halfWidth | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testMiterWithinLimit` | Wave 0 |
| RNDR-05 | Triangle strip has 2 vertices per interior curve sample | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/StrokeTests/testTriangleStripVertexCount` | Wave 0 |
| RNDR-02 | Offscreen texture persists between frames (loadAction .load) | manual | Visual: completed strokes remain visible after new stroke begins | — |
| RNDR-03 | Only active stroke encoded in frame pass, not all strokes | manual | Instruments GPU trace shows 1 draw call for active stroke (not N) | — |
| TOOL-01 | Tool state switches between pen and eraser | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/ToolStateTests/testToolSwitch` | Wave 0 |
| TOOL-02 | Eraser pipeline uses correct blend factors | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/ToolStateTests/testEraserPipelineBlend` | Wave 0 |

**Testing approach note:** `CurveFitter` and `MeshGenerator` are pure Swift with no Metal imports — unit tests can inject synthetic `StrokePoint` arrays and assert on output vertex positions/counts without a GPU. `ToolState` is a pure Swift `@Observable` class — switchable in unit tests. Renderer and offscreen texture integration tests require a Metal device (`guard MTLCreateSystemDefaultDevice() != nil else { throw XCTSkip(...) }`).

### Sampling Rate
- **Per task commit:** `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/StrokeTests`
- **Per wave merge:** `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'`
- **Phase gate:** Full suite green before `/gsd:verify-work`

### Wave 0 Gaps
- [ ] `InfiniteCanvasTests/StrokeTests.swift` — covers STRK-01 through STRK-04 + RNDR-05 (7 test cases)
- [ ] `InfiniteCanvasTests/ToolStateTests.swift` — covers TOOL-01, TOOL-02 (2 test cases)
- [ ] `InfiniteCanvas/Stroke/CurveFitter.swift` — centripetal Catmull-Rom implementation
- [ ] `InfiniteCanvas/Stroke/MeshGenerator.swift` — triangle strip builder with miter limit
- [ ] `InfiniteCanvas/Stroke/StrokeVertex.swift` — GPU vertex struct
- [ ] `InfiniteCanvas/Rendering/OffscreenTexture.swift` — persistent MTLTexture lifecycle
- [ ] `InfiniteCanvas/Rendering/RenderPipelineFactory.swift` — pen + eraser pipeline states
- [ ] `InfiniteCanvas/UI/ToolState.swift` — @Observable tool model
- [ ] `InfiniteCanvas/UI/ToolbarView.swift` — SwiftUI toolbar

---

## Sources

### Primary (HIGH confidence)
- Apple Developer Forums — "Drawing app using Metal slows down" (thread/667466): Offscreen accumulation texture pattern confirmed by Apple engineers.
  https://developer.apple.com/forums/thread/667466
- Apple Developer Documentation — MTLRenderPassDescriptor, loadAction/storeAction:
  https://developer.apple.com/documentation/metal/customizing-render-pass-setup
- Apple Developer Documentation — MTLBlendFactor:
  https://developer.apple.com/documentation/metal/mtlblendfactor
- Apple Developer Documentation — MTLBlendOperation:
  https://developer.apple.com/documentation/metal/mtlblendoperation
- Wikipedia — Centripetal Catmull-Rom spline (algorithm definition, alpha parameter):
  https://en.wikipedia.org/wiki/Centripetal_Catmull%E2%80%93Rom_spline
- Project research — `.planning/research/SUMMARY.md`, `ARCHITECTURE.md`, `PITFALLS.md`: established architectural decisions (two-pass rendering, Double→Float boundary, miter blowout pitfall, SwiftUI state race pitfall).
- Existing codebase — `Renderer.swift`, `CameraUniforms.swift`, `Camera.swift`, `InputHandler.swift`, `StrokePoint.swift`, `CanvasTouchView.swift`: established conventions and extension points.

### Secondary (MEDIUM confidence)
- Matt DesLauriers: "Drawing Lines is Hard" — triangle strip mesh pitfalls and miter limit motivation:
  https://mattdesl.svbtle.com/drawing-lines-is-hard
- Metal by Example: "Translucency and Transparency in Metal" — blend factor reference:
  https://metalbyexample.com/translucency-and-transparency/
- Metal by Tutorials (Kodeco), Chapter 12 — Render Passes: multi-pass rendering patterns:
  https://www.kodeco.com/books/metal-by-tutorials/v4.0/chapters/12-render-passes
- SVG specification — stroke-miterlimit (defines miterLimit = 4.0 as the standard default and the bevel-fallback condition):
  https://developer.mozilla.org/en-US/docs/Web/SVG/Reference/Attribute/stroke-miterlimit

### Tertiary (LOW confidence — flagged for validation)
- arXiv 2405.00127 "GPU-Friendly Stroke Expansion" — Euler spiral approach for GPU stroke rendering. More sophisticated than this phase requires; confirms triangle-strip is the right baseline approach for simpler stroke geometry.
  https://arxiv.org/html/2405.00127v1
- Eraser blend factor combination (sourceAlpha=.zero, destinationAlpha=.oneMinusSourceAlpha) — cross-referenced from Metal community sources; consistent with the "destination out" compositing operator semantics. VALIDATE with a small Metal prototype before committing to this specific combination.

---

## Metadata

**Confidence breakdown:**
- Standard stack: HIGH — all Metal APIs are Apple first-party; Catmull-Rom is well-established math; triangle strip is the universal drawing primitive for this use case
- Architecture (two-pass, offscreen texture): HIGH — Apple engineer confirmation on Developer Forums; matches documented Metal best practices
- Miter limit formula: HIGH — exact formula from graphics theory, same as SVG/Canvas2D specification
- Eraser blend factors: MEDIUM — the specific combination is consistent with "destination out" Porter-Duff compositing semantics and multiple Metal community sources; should be validated early in implementation with a quick Metal prototype before building the full eraser pipeline
- Catmull-Rom incremental build: MEDIUM — overlap index (1 vs 2 points) needs empirical validation

**Research date:** 2026-03-15
**Valid until:** Stable — Metal APIs, Catmull-Rom algorithm, and triangle-strip geometry are not changing; eraser blend mode should be re-verified if Apple changes Metal blend behavior (unlikely)
