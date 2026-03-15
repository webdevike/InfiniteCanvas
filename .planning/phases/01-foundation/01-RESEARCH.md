# Phase 1: Foundation - Research

**Researched:** 2026-03-15
**Domain:** Metal rendering scaffold, camera system, coordinate precision, fullscreen UX (iPadOS 17+)
**Confidence:** HIGH

<user_constraints>
## User Constraints (from CONTEXT.md)

### Locked Decisions

**Metal Rendering Setup**
- Use MTKView wrapped in UIViewRepresentable for SwiftUI hosting
- On-demand rendering: `isPaused = true`, `enableSetNeedsDisplay = true` — only render when camera changes
- Triple buffering with dispatch semaphore (value 3) to prevent CPU/GPU contention
- Pixel format: `.bgra8Unorm` for MVP (HDR deferred to v2)
- Clear color renders as a light off-white background to confirm Metal is working
- Investigate `CAMetalDisplayLink` (iOS 17+) for ProMotion-aware frame pacing as enhancement

**Camera System (tldraw-style)**
- Camera struct with `x: Double, y: Double, z: Double` (z = zoom level, 1.0 = default)
- `screenToCanvas(_ point: CGPoint) -> CGPoint` — converts screen touch to world coordinates
- `canvasToScreen(_ point: CGPoint) -> CGPoint` — converts world to screen (for debug/UI)
- Camera-relative rendering: subtract camera position (Double), then cast to Float for GPU uniform
- No zoom limits — infinite zoom in both directions

**Gesture Navigation**
- `UIPinchGestureRecognizer` for zoom — keep pinch center fixed on canvas
- `UIPanGestureRecognizer` with `minimumNumberOfTouches = 2` for pan
- Both gestures restricted to `allowedTouchTypes = [.direct]` (finger only — Pencil draws)
- Gestures attached to the UIKit view, not SwiftUI
- Pan math: `Camera(x: x - dx / z, y: y - dy / z, z: z)`
- Zoom math: keep pinch center fixed by adjusting x,y when z changes

**Coordinate Precision**
- World coordinates always Double — never store world positions as Float
- GPU receives camera-relative Float32 via uniform buffer
- Camera uniform struct: `struct CameraUniforms { var offset: SIMD2<Float>; var zoom: Float }`
- Conversion at render time: `Float(worldX - camera.x)`, `Float(worldY - camera.y)`

**Fullscreen UX**
- Hide status bar via `prefersStatusBarHidden = true` in hosting view controller
- Auto-hide home indicator via `prefersHomeIndicatorAutoHidden = true`
- No safe area insets — canvas fills entire screen edge-to-edge

**Xcode Project Structure**
- Target: iPadOS 17.0+
- Swift package: no external dependencies
- Directory structure: `App/`, `Rendering/`, `Model/`, `Input/`
- Entry point: SwiftUI App with single ContentView hosting CanvasMetalView

### Claude's Discretion
- Exact Metal shader implementation for the clear/background pass
- MTKView delegate vs subclass approach
- Whether to use a separate Renderer class or integrate into the UIViewRepresentable coordinator
- Grid or dot pattern on canvas background (optional visual aid for navigation)

### Deferred Ideas (OUT OF SCOPE)
- CAMetalDisplayLink for ProMotion adaptive frame rate — investigate in Phase 1 but not required for success criteria
- Debug overlay showing camera position/zoom and FPS counter — useful for development but not a requirement
- Canvas background patterns (grid, dots) — polish item for Phase 3 or later
</user_constraints>

<phase_requirements>
## Phase Requirements

| ID | Description | Research Support |
|----|-------------|-----------------|
| RNDR-01 | App launches with a Metal-backed full-screen canvas at 60fps+ on iPad | MTKView with on-demand rendering + triple-buffer semaphore pattern; clear color pass proves pipeline is live |
| RNDR-04 | MTKView uses on-demand rendering (isPaused=true) to preserve battery | `isPaused = true` + `enableSetNeedsDisplay = true` must be set at MTKView creation; call `setNeedsDisplay()` only when camera changes |
| CAM-01 | User can pan the canvas infinitely with two-finger drag | UIPanGestureRecognizer (minimumNumberOfTouches=2) on the UIView; pan math: subtract delta/zoom from camera x,y |
| CAM-02 | User can zoom in/out infinitely with pinch gesture (keeping pinch center fixed) | UIPinchGestureRecognizer on UIView; zoom math adjusts camera x,y to keep pinch anchor stable in world space |
| CAM-03 | Camera uses Double-precision world coordinates to prevent jitter at extreme zoom | Camera struct with x,y,z as Double; never downcast to Float until GPU uniform upload |
| CAM-04 | Camera transforms apply as GPU uniform with camera-relative Float coordinates | CameraUniforms struct with SIMD2<Float> offset + Float zoom uploaded via MTLBuffer each frame |
| UX-01 | App runs fullscreen with hidden status bar and auto-hidden home indicator | UIViewController subclass with prefersStatusBarHidden and prefersHomeIndicatorAutoHidden overrides; no safe area insets on canvas |
</phase_requirements>

---

## Summary

Phase 1 establishes the three components that are hardest to retrofit after strokes are implemented: the Double-precision camera system, on-demand Metal rendering, and the triple-buffer semaphore. All other phases consume the camera struct for coordinate transforms and the Metal device/command queue created here.

The architecture is a SwiftUI App that hosts a single UIViewRepresentable which creates and owns an MTKView. The Coordinator of the UIViewRepresentable conforms to MTKViewDelegate and holds the Renderer class. Camera is a pure Swift value type — a struct with Double-precision fields — that the Renderer converts to Float uniforms at draw time. Gestures (UIPinchGestureRecognizer, UIPanGestureRecognizer) are added to the UIKit view, not via SwiftUI, so they receive gesture callbacks on the main thread and mutate the camera, then call `setNeedsDisplay()` to trigger a render.

The key correctness insight for this phase: on-demand rendering is not a performance optimization — it is an architectural decision. Setting `isPaused = true` and `enableSetNeedsDisplay = true` at MTKView creation time means the render loop is demand-driven from day one. Switching to on-demand after strokes exist would require auditing every state-mutation path to find the correct place to call `setNeedsDisplay()`. Get it right at frame zero.

**Primary recommendation:** Implement Camera as a pure value type first, validate the coordinate transforms with unit tests, then add MTKView and have the renderer consume the camera via uniform buffer. The camera should be independently testable — no Metal imports in Camera.swift.

---

## Standard Stack

### Core

| Library | Version | Purpose | Why Standard |
|---------|---------|---------|--------------|
| Swift | 6.1+ (Xcode 16.3+) | Language | Strict concurrency enforcement — catches render/touch thread data races at compile time |
| Metal | iPadOS 17+ (system) | GPU rendering pipeline | Only option for 60–120fps with incremental rendering; Core Graphics redraws entirely on each update |
| MetalKit (MTKView) | iPadOS 17+ (system) | GPU render loop + drawable management | Canonical Metal view: manages CAMetalLayer, triple-buffered drawables, and calls delegate at vsync |
| UIKit | iPadOS 17+ (system) | MTKView hosting, gesture recognizers | Required to get raw UIEvent for Pencil input (Phase 2); also the only way to subclass UIViewController for status bar control |
| SwiftUI | iPadOS 17+ (system) | App entry point and view hierarchy | Hosts the UIViewRepresentable bridge; does not touch the rendering pipeline directly |
| QuartzCore | iPadOS 17+ (system) | CAMetalDisplayLink (ProMotion) | iOS 17 replacement for CADisplayLink-backed timer; provides correct ProMotion frame pacing |

### Supporting

| Library | Version | Purpose | When to Use |
|---------|---------|---------|-------------|
| CAMetalDisplayLink | iOS 17+ (system) | ProMotion-aware frame pacing | Worth investigating for Phase 1 as an enhancement over MTKView's built-in timer; not required for on-demand rendering |
| Instruments (Metal System Trace) | Xcode 16.3+ | GPU frame timing + hitch detection | Profile on device to verify no "CPU stall waiting for drawable" — signals triple-buffer semaphore working |
| Instruments (Core Animation) | Xcode 16.3+ | FPS + hitch detection | Confirm 60/120Hz cadence; zero hitches expected at idle with on-demand rendering |

### Alternatives Considered

| Instead of | Could Use | Tradeoff |
|------------|-----------|----------|
| MTKView + UIViewRepresentable | SwiftUI Canvas | SwiftUI Canvas has no render loop control, no command buffer access, no offscreen texture; redraws entirely on setNeedsDisplay |
| Custom Camera struct | UIScrollView zoom | UIScrollView cannot represent infinite zoom; clamps at min/max zoomScale |
| Direct UIKit gesture recognizers | SwiftUI gestures | SwiftUI gestures do not expose UIEvent; cannot get coalesced/predicted touches needed in Phase 2 |
| CAMetalDisplayLink | MTKView built-in timer | MTKView uses CVDisplayLink which does not adapt correctly to ProMotion variable refresh; CAMetalDisplayLink is the Apple-recommended replacement for iOS 17+ |

**Installation:**
```bash
# No package manager required — all system frameworks
import Metal
import MetalKit
import UIKit
import SwiftUI
import QuartzCore  # CAMetalDisplayLink
```

---

## Architecture Patterns

### Recommended Project Structure

```
InfiniteCanvas/
├── App/
│   ├── InfiniteCanvasApp.swift      # @main App entry point
│   └── ContentView.swift            # Root SwiftUI View hosting CanvasMetalView
│
├── Rendering/
│   ├── CanvasMetalView.swift        # UIViewRepresentable — bridges SwiftUI to MTKView
│   ├── Renderer.swift               # MTKViewDelegate — command encoding, uniform upload
│   └── Shaders.metal                # Vertex + fragment shaders for background clear pass
│
├── Model/
│   └── Camera.swift                 # struct Camera { x, y, z: Double } + transforms
│
└── Input/
    └── CameraController.swift       # Gesture recognizer callbacks → camera mutation
```

This is the Phase 1 slice of the full structure defined in ARCHITECTURE.md. Subsequent phases add `Canvas/`, `Stroke/`, `Spatial/`, and `Persistence/` directories.

### Pattern 1: UIViewRepresentable with Coordinator as MTKViewDelegate

**What:** The UIViewRepresentable struct creates the MTKView in `makeUIView`. Its Coordinator is a class (required — delegates must be reference types) that conforms to MTKViewDelegate. The Coordinator holds the Renderer instance.

**When to use:** Always — this is the only correct pattern. SwiftUI structs cannot be delegates. Storing the UIKit view in the struct causes retain cycles.

**Why delegate over subclass:** MTKView subclassing works but creates tighter coupling. The delegate pattern lets Renderer exist independently of the view hierarchy, which matters when the renderer needs to be shared or configured separately.

**Example:**
```swift
// Source: Apple Developer Documentation — UIViewRepresentable
struct CanvasMetalView: UIViewRepresentable {
    @Binding var camera: Camera

    func makeCoordinator() -> Coordinator {
        Coordinator(camera: camera)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView()
        view.device = MTLCreateSystemDefaultDevice()
        view.delegate = context.coordinator
        view.isPaused = true                      // LOCKED: on-demand rendering
        view.enableSetNeedsDisplay = true         // LOCKED: demand-driven
        view.colorPixelFormat = .bgra8Unorm       // LOCKED: MVP pixel format
        view.clearColor = MTLClearColor(red: 0.98, green: 0.98, blue: 0.97, alpha: 1.0)

        // Attach gesture recognizers to the UIKit view, not SwiftUI
        let pan = UIPanGestureRecognizer(target: context.coordinator,
                                         action: #selector(Coordinator.handlePan(_:)))
        pan.minimumNumberOfTouches = 2
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        view.addGestureRecognizer(pan)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator,
                                              action: #selector(Coordinator.handlePinch(_:)))
        pinch.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        view.addGestureRecognizer(pinch)

        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        context.coordinator.camera = camera
        uiView.setNeedsDisplay()
    }
}
```

### Pattern 2: Camera as Pure Value Type

**What:** Camera is a `struct` with `x, y, z: Double`. It has no Metal imports, no UIKit imports. All world↔screen transforms are pure math. The struct can be unit-tested without a device or simulator.

**When to use:** Phase 1 establishes this. All subsequent phases consume Camera; none of them should need to change the Camera type.

**Example:**
```swift
// Source: tldraw camera model, Apple coordinate transform conventions
struct Camera {
    var x: Double  // world origin of viewport left edge
    var y: Double  // world origin of viewport top edge
    var z: Double  // zoom level — 1.0 = 1:1 pixel, 2.0 = 2x magnified

    // Convert screen point (pixels) to world coordinates
    func screenToCanvas(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: Double(point.x) / z + x,
            y: Double(point.y) / z + y
        )
    }

    // Convert world point to screen coordinates
    func canvasToScreen(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: (Double(point.x) - x) * z,
            y: (Double(point.y) - y) * z
        )
    }
}
```

### Pattern 3: Camera Uniform Upload (Double → Float Boundary)

**What:** At render time — inside `draw(in:)` — the Renderer converts the camera's Double world coordinates to camera-relative Float values for the GPU uniform buffer. This is the only place the downcast happens.

**When to use:** Every frame that renders. The GPU never receives absolute world coordinates.

**Example:**
```swift
// Source: Godot Engine "emulating double precision on GPU" + Apple Metal Best Practices Guide
struct CameraUniforms {
    var offset: SIMD2<Float>  // camera origin in world space, cast to Float
    var zoom: Float           // camera.z cast to Float
}

// Inside Renderer.draw(in view: MTKView):
var uniforms = CameraUniforms(
    offset: SIMD2<Float>(Float(camera.x), Float(camera.y)),
    zoom: Float(camera.z)
)
// Upload via setVertexBytes or uniform MTLBuffer
commandEncoder.setVertexBytes(&uniforms,
                              length: MemoryLayout<CameraUniforms>.size,
                              index: 1)
```

### Pattern 4: Triple-Buffer Semaphore

**What:** A `DispatchSemaphore(value: 3)` is acquired at the start of each frame (inside `draw(in:)`) and released in the command buffer completion handler. This caps frames-in-flight at 3 — the number of drawables MTKView triple-buffers.

**When to use:** This must be in place at initial Metal setup. Adding it later is safe, but the symptom of missing it (100–200ms input lag from CPU racing ahead of GPU) is subtle enough that it's easy to ship broken.

**Example:**
```swift
// Source: Apple Metal Best Practices Guide — Avoid Queuing Too Much Work
private let frameSemaphore = DispatchSemaphore(value: 3)

func draw(in view: MTKView) {
    frameSemaphore.wait()  // acquire before creating command buffer

    guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }
    commandBuffer.addCompletedHandler { [weak self] _ in
        self?.frameSemaphore.signal()  // release when GPU finishes frame
    }

    // ... render pass encoding ...
    commandBuffer.present(drawable)
    commandBuffer.commit()
}
```

### Pattern 5: Pan and Zoom Math

**What:** The pan gesture adjusts camera x,y by the gesture translation divided by current zoom. The pinch gesture adjusts zoom, then recalculates camera x,y to keep the pinch center fixed in world space.

**When to use:** These are the canonical formulas from the tldraw camera model. They implement the "zoom around cursor" behavior users expect.

**Example:**
```swift
// Pan (UIPanGestureRecognizer):
@objc func handlePan(_ gesture: UIPanGestureRecognizer) {
    let delta = gesture.translation(in: gesture.view)
    camera = Camera(
        x: camera.x - Double(delta.x) / camera.z,
        y: camera.y - Double(delta.y) / camera.z,
        z: camera.z
    )
    gesture.setTranslation(.zero, in: gesture.view)
    mtkView.setNeedsDisplay()
}

// Zoom (UIPinchGestureRecognizer):
@objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
    let pinchCenter = gesture.location(in: gesture.view)
    let worldPinchX = Double(pinchCenter.x) / camera.z + camera.x
    let worldPinchY = Double(pinchCenter.y) / camera.z + camera.y

    let newZ = camera.z * Double(gesture.scale)
    gesture.scale = 1.0  // reset each callback

    // After zoom: world position of pinch center must remain at same screen position
    camera = Camera(
        x: worldPinchX - Double(pinchCenter.x) / newZ,
        y: worldPinchY - Double(pinchCenter.y) / newZ,
        z: newZ
    )
    mtkView.setNeedsDisplay()
}
```

### Pattern 6: Fullscreen UIViewController

**What:** The SwiftUI app's root `UIHostingController` (or a thin custom UIViewController subclass that hosts the SwiftUI content) overrides `prefersStatusBarHidden` and `prefersHomeIndicatorAutoHidden`. The canvas MTKView has `.contentInsetAdjustmentBehavior = .never` or is constrained to the full screen bounds.

**When to use:** Phase 1 — set this from launch. Retro-fitting fullscreen after other UI exists sometimes causes layout recalculations.

**Example:**
```swift
// Option A: Custom UIHostingController subclass
class FullscreenHostingController<Content: View>: UIHostingController<Content> {
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
}

// Option B: SceneDelegate / WindowGroup configuration (SwiftUI lifecycle)
// Use UIViewControllerRepresentable to present a UIViewController that
// returns true for prefersStatusBarHidden from within the SwiftUI hierarchy.
```

### Anti-Patterns to Avoid

- **Continuous rendering at MTKView creation:** Do not leave `isPaused = false` (the default) and forget to set `enableSetNeedsDisplay`. The app will render at 60–120fps forever, causing thermal throttling during idle canvas navigation.
- **Storing camera as Float:** Never do `var x: Float` in the Camera struct. Float32 gives ~7 decimal digits. At 100x zoom, a world coordinate of 10,000 units has only ~3 digits after the decimal — visible jitter. Double gives 15 digits.
- **Calling setNeedsDisplay() from SwiftUI state updates:** `updateUIView(_:context:)` is called on any SwiftUI state change. Only trigger `setNeedsDisplay()` when the camera actually changes, or add a debounce. Consider tracking camera identity and skipping the call if unchanged.
- **Attaching gestures to SwiftUI view:** UIKit gestures attached inside `makeUIView` receive UIKit events correctly. Wrapping them in SwiftUI `.gesture()` loses the UIEvent reference needed for coalesced touches in Phase 2.
- **Semaphore deadlock:** The `frameSemaphore.wait()` call blocks the main thread if all 3 drawables are in flight. In on-demand mode (iPaused=true) this should never happen — frames are only enqueued when setNeedsDisplay() is called. But if continuous rendering is accidentally enabled during debugging, the main thread can deadlock. Keep the semaphore wait close to command buffer creation, not at the start of any gesture handler.

---

## Don't Hand-Roll

| Problem | Don't Build | Use Instead | Why |
|---------|-------------|-------------|-----|
| Render loop timing | Custom CADisplayLink wrapper | MTKView delegate + `setNeedsDisplay()` | MTKView manages the CAMetalLayer, drawable triple-buffering, and vsync integration — the scaffolding alone is hundreds of lines if done manually |
| ProMotion frame pacing | Custom refresh rate detection | CAMetalDisplayLink (iOS 17+) | Variable refresh rate logic on ProMotion is non-trivial; Apple's link fires at the correct cadence automatically |
| Pixel format selection | Conditional logic across GPUs | `.bgra8Unorm` for MVP | Different pixel formats require different shader outputs; `.bgra8Unorm` is universally supported and sufficient until HDR is needed |
| Triple-buffer management | Manual drawable pool | MTKView + DispatchSemaphore(value:3) | MTKView already creates 3 drawables; the semaphore is a 5-line synchronization primitive — custom pooling adds risk with no benefit |
| Coordinate transform matrices | Building float4x4 from scratch | Direct SIMD2<Float> offset + Float zoom | For a 2D canvas with no rotation, a full 4x4 projection matrix is unnecessary overhead; the flat CameraUniforms approach is simpler and sufficient |

**Key insight:** Phase 1's rendering output is a blank colored canvas. The complexity is entirely in the scaffolding — drawable management, semaphore, on-demand trigger, fullscreen setup. Use Apple's MTKView machinery for all of it; write the minimal code on top.

---

## Common Pitfalls

### Pitfall 1: Float World Coordinates (Precision Jitter)

**What goes wrong:** Strokes jitter or jump at high zoom levels. Panning at 100x zoom causes visible position errors.
**Why it happens:** Float32 has ~7 significant digits. A world position of 50,000 units at 100x zoom leaves only 2 decimal digits of sub-pixel precision — visible to the user.
**How to avoid:** Declare Camera fields as `Double`. Never store a touch point, stroke point, or camera coordinate as Float on the CPU. Convert to Float only at GPU uniform upload, inside `draw(in:)`.
**Warning signs:** Any variable named `x: Float` or `position: CGFloat` in Camera.swift or anywhere that stores world coordinates.

### Pitfall 2: Continuous Rendering / Missing On-Demand Setup

**What goes wrong:** iPad gets warm during navigation or at idle. Battery drains noticeably. Thermals cause CPU/GPU throttling that ironically makes drawing feel sluggish.
**Why it happens:** MTKView default is `isPaused = false` — it renders at 60–120fps continuously whether anything changed or not.
**How to avoid:** Set `isPaused = true` and `enableSetNeedsDisplay = true` at MTKView creation in `makeUIView`. Call `mtkView.setNeedsDisplay()` at the end of each gesture callback that changes the camera.
**Warning signs:** The Instruments Core Animation template shows consistent 60fps frame commits even while not touching the screen.

### Pitfall 3: Missing Triple-Buffer Semaphore

**What goes wrong:** Strokes render correctly but drawing feels laggy (100–200ms behind the finger). Profiling shows no dropped frames.
**Why it happens:** The CPU submits command buffers faster than the GPU can execute them. Drawables are reused before the GPU finishes with them. The synchronization issue manifests as input lag, not visual corruption.
**How to avoid:** Add `DispatchSemaphore(value: 3)` at Phase 1 Renderer creation. Wait at the start of `draw(in:)`, signal in the command buffer completion handler.
**Warning signs:** Instruments Metal System Trace shows the GPU pipeline consistently running 2+ frames behind the CPU submission point.

### Pitfall 4: SwiftUI State Race in Render Loop

**What goes wrong:** Camera position appears to "snap" during rapid pan/zoom. Occasional wrong frames rendered.
**Why it happens:** `updateUIView(_:context:)` and `draw(in:)` can be called concurrently if camera is a SwiftUI `@State` value being mutated from gesture callbacks. The renderer reads the camera while SwiftUI is updating it.
**How to avoid:** The Coordinator should own the camera as a direct property, not mediated through SwiftUI `@Binding` for the hot path. Use the binding only for initial setup and any UI that needs to display camera values (e.g., a debug overlay). Gesture callbacks mutate `coordinator.camera` directly, then call `setNeedsDisplay()`.
**Warning signs:** The camera value read inside `draw(in:)` differs from the value written in the gesture handler — a data race that Swift 6 strict concurrency should flag at compile time if actors are used correctly.

### Pitfall 5: Pinch Zoom Without Fixed-Point Anchoring

**What goes wrong:** Pinch zoom works but the canvas "jumps" — the content under the pinch center drifts to a different position as the user zooms.
**Why it happens:** Naive implementation only changes `camera.z` without compensating `camera.x` and `camera.y`. The world point under the pinch center must remain at the same screen position after the zoom level changes.
**How to avoid:** The zoom formula in Pattern 5 above (worldPinchX/Y computation, then back-project after zoom) is the correct fix. Compute the world-space anchor before changing z, then recompute x,y after.
**Warning signs:** Zooming in on a specific point causes that point to move toward the top-left corner rather than staying under the fingers.

### Pitfall 6: Gesture Conflicts Between Pan and Pinch

**What goes wrong:** One gesture cancels the other. Pan starts, then user adds a second finger for pinch, and the pan gesture cancels entirely.
**Why it happens:** UIKit's default gesture exclusion logic: when a pan with 2+ fingers is active, a new pinch gesture tries to begin but UIKit decides to cancel one of them.
**How to avoid:** Implement `gestureRecognizer(_:shouldRecognizeSimultaneouslyWith:)` returning `true` so pan and pinch can be active at the same time. This is the standard pattern for interactive map/canvas navigation.
**Warning signs:** Two-finger drag works but as soon as the user spreads fingers, the drag cancels rather than becoming a combined pan+zoom.

---

## Code Examples

Verified patterns from existing research documentation and Apple conventions:

### Metal Shader — Background Clear Pass

```metal
// Source: Apple Metal Programming Guide — Basic Shaders
// Shaders.metal
#include <metal_stdlib>
using namespace metal;

struct VertexOut {
    float4 position [[position]];
    float2 texcoord;
};

// Full-screen triangle: 3 vertices cover entire viewport
vertex VertexOut vertex_fullscreen(uint vertexID [[vertex_id]]) {
    float2 positions[3] = {
        float2(-1.0, -1.0),
        float2( 3.0, -1.0),
        float2(-1.0,  3.0)
    };
    VertexOut out;
    out.position = float4(positions[vertexID], 0.0, 1.0);
    out.texcoord = (positions[vertexID] + 1.0) * 0.5;
    return out;
}

fragment float4 fragment_background(VertexOut in [[stage_in]]) {
    // Off-white background — confirms Metal pipeline is working
    return float4(0.98, 0.98, 0.97, 1.0);
}
```

### Renderer Draw Call — Minimal Phase 1 Pass

```swift
// Source: Apple Metal Best Practices Guide + Triple-Buffer pattern
func draw(in view: MTKView) {
    frameSemaphore.wait()

    guard
        let drawable = view.currentDrawable,
        let descriptor = view.currentRenderPassDescriptor,
        let commandBuffer = commandQueue.makeCommandBuffer()
    else {
        frameSemaphore.signal()
        return
    }

    commandBuffer.addCompletedHandler { [weak self] _ in
        self?.frameSemaphore.signal()
    }

    // Upload camera uniform
    var uniforms = CameraUniforms(
        offset: SIMD2<Float>(Float(camera.x), Float(camera.y)),
        zoom: Float(camera.z)
    )

    guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
        commandBuffer.commit()
        return
    }

    encoder.setRenderPipelineState(backgroundPipelineState)
    encoder.setVertexBytes(&uniforms,
                           length: MemoryLayout<CameraUniforms>.size,
                           index: 1)
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()

    commandBuffer.present(drawable)
    commandBuffer.commit()
}
```

### Fullscreen UIHostingController

```swift
// Source: Apple UIKit documentation — status bar and home indicator control
// App/InfiniteCanvasApp.swift
@main
struct InfiniteCanvasApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}

// Wrap with custom hosting controller in SceneDelegate or use UIViewControllerRepresentable
class FullscreenHostingController<V: View>: UIHostingController<V> {
    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var prefersPointerLocked: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Prevent safe area insets from affecting canvas layout
        additionalSafeAreaInsets = .zero
    }
}
```

### Camera Unit Test Pattern

```swift
// Camera.swift has zero framework imports — fully testable
import XCTest
@testable import InfiniteCanvas

final class CameraTests: XCTestCase {
    func testScreenToCanvasAtDefaultZoom() {
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let screenPoint = CGPoint(x: 100, y: 200)
        let worldPoint = camera.screenToCanvas(screenPoint)
        XCTAssertEqual(worldPoint.x, 100, accuracy: 1e-9)
        XCTAssertEqual(worldPoint.y, 200, accuracy: 1e-9)
    }

    func testScreenToCanvasAtHighZoom() {
        let camera = Camera(x: 5000, y: 5000, z: 100.0)
        let screenPoint = CGPoint(x: 512, y: 384)  // screen center on 1024x768 iPad
        let worldPoint = camera.screenToCanvas(screenPoint)
        // At 100x zoom, screen pixel = 0.01 world units
        XCTAssertEqual(worldPoint.x, 5000 + 512.0 / 100.0, accuracy: 1e-9)
    }

    func testRoundTrip() {
        let camera = Camera(x: 123.456, y: -789.012, z: 3.5)
        let worldPoint = CGPoint(x: 500, y: 300)
        let screen = camera.canvasToScreen(worldPoint)
        let back = camera.screenToCanvas(screen)
        XCTAssertEqual(back.x, worldPoint.x, accuracy: 1e-9)
        XCTAssertEqual(back.y, worldPoint.y, accuracy: 1e-9)
    }
}
```

---

## State of the Art

| Old Approach | Current Approach | When Changed | Impact |
|--------------|------------------|--------------|--------|
| CADisplayLink for render timing | CAMetalDisplayLink (iOS 17+) | WWDC 2023 / iOS 17 | Correct ProMotion frame pacing — CVDisplayLink-backed MTKView timer doesn't adapt to variable refresh rate |
| SwiftData for persistence | SQLite3 directly | SwiftData proved unstable in 2024–2025 | R*Tree spatial indexing, BLOB columns, WAL mode — all require direct SQLite access |
| Continuous MTKView rendering | On-demand: isPaused=true + setNeedsDisplay() | Best practice since Metal's inception, often ignored | Eliminating idle rendering prevents thermal throttling on ProMotion iPads |
| CGFloat world coordinates | Double world coordinates | Recognized as essential for zoom apps | Float32 precision causes visible jitter at extreme zoom; Double eliminates it |

**Deprecated/outdated:**
- `CADisplayLink` with `MTKView`: Superseded by `CAMetalDisplayLink` for iOS 17+ ProMotion. CAMetalDisplayLink is an enhancement, not a blocker — MTKView's built-in timer works correctly for on-demand rendering.
- `PencilKit (PKCanvasView)`: Correct for note-taking apps with bounded canvases. Wrong for infinite canvas with custom Metal rendering pipeline.

---

## Open Questions

1. **CAMetalDisplayLink integration with on-demand rendering**
   - What we know: CAMetalDisplayLink provides ProMotion-aware frame pacing when used instead of the MTKView built-in timer. It is an enhancement for Phase 1 per CONTEXT.md.
   - What's unclear: Whether CAMetalDisplayLink replaces or complements MTKView's `setNeedsDisplay()` mechanism for on-demand rendering. The two APIs may not compose cleanly.
   - Recommendation: Start with standard MTKView delegate + `isPaused=true` pattern (unambiguously correct). Investigate CAMetalDisplayLink as a follow-on task with explicit success criteria: ProMotion cadence verified in Instruments on a 120Hz iPad Pro.

2. **Swift 6 strict concurrency and Renderer/Camera sharing**
   - What we know: Camera is a value type (struct). Renderer is a class. MTKViewDelegate.draw(in:) is called on the Metal render thread. Gesture callbacks fire on the main thread.
   - What's unclear: The exact `@MainActor` / `nonisolated` annotation pattern needed for the Coordinator when it holds a Renderer that must be touched from the render thread.
   - Recommendation: Make Renderer a standalone class that is not Sendable. Gesture handlers write to a `@MainActor`-isolated camera property. Renderer reads the camera by capturing a copy at the start of `draw(in:)` — a single read from a value type, which is race-free.

---

## Validation Architecture

### Test Framework

| Property | Value |
|----------|-------|
| Framework | XCTest (built-in, Xcode 16.3+) |
| Config file | None — see Wave 0 |
| Quick run command | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/CameraTests` |
| Full suite command | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'` |

### Phase Requirements → Test Map

| Req ID | Behavior | Test Type | Automated Command | File Exists? |
|--------|----------|-----------|-------------------|-------------|
| RNDR-01 | App launches and Metal device is non-nil | smoke | `xcodebuild test ... -only-testing:InfiniteCanvasTests/RendererTests/testDeviceCreation` | Wave 0 |
| RNDR-04 | MTKView.isPaused == true and enableSetNeedsDisplay == true after setup | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/RendererTests/testOnDemandRenderingConfigured` | Wave 0 |
| CAM-01 | Pan gesture translates camera x,y correctly (delta/zoom formula) | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/CameraTests/testPanDeltaApplied` | Wave 0 |
| CAM-02 | Pinch zoom keeps world anchor fixed at pinch center | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/CameraTests/testZoomAnchorPreserved` | Wave 0 |
| CAM-03 | Camera fields are Double precision; no Float storage | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/CameraTests/testCameraFieldsAreDouble` | Wave 0 |
| CAM-04 | CameraUniforms struct encodes offset as SIMD2<Float> + zoom as Float | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/RendererTests/testUniformStructLayout` | Wave 0 |
| UX-01 | FullscreenHostingController returns true for prefersStatusBarHidden | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/FullscreenTests/testStatusBarHidden` | Wave 0 |

### Sampling Rate

- **Per task commit:** `xcodebuild test -scheme InfiniteCanvas -destination '...' -only-testing:InfiniteCanvasTests/CameraTests`
- **Per wave merge:** `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'`
- **Phase gate:** Full suite green before `/gsd:verify-work`

### Wave 0 Gaps

- [ ] `InfiniteCanvasTests/CameraTests.swift` — covers CAM-01, CAM-02, CAM-03, screenToCanvas/canvasToScreen roundtrip
- [ ] `InfiniteCanvasTests/RendererTests.swift` — covers RNDR-01, RNDR-04, CAM-04; requires a Metal device (Simulator-safe with guard)
- [ ] `InfiniteCanvasTests/FullscreenTests.swift` — covers UX-01; instantiates FullscreenHostingController and asserts properties
- [ ] Framework already present (XCTest ships with Xcode) — no install step needed
- [ ] Xcode project and scheme must exist before test commands can run — created in Wave 0 of the plan

---

## Sources

### Primary (HIGH confidence)

- Apple Developer Documentation: MTKView — isPaused, enableSetNeedsDisplay, delegate pattern; MTKViewDelegate.draw(in:)
- Apple Developer Documentation: CAMetalDisplayLink — iOS 17 ProMotion render loop timing
- Apple Metal Best Practices Guide — Triple buffering with DispatchSemaphore(value:3); drawable management
- Apple Developer Documentation: UIViewRepresentable — makeCoordinator, coordinator as UIKit delegate
- Apple Developer Documentation: UIViewController — prefersStatusBarHidden, prefersHomeIndicatorAutoHidden
- Apple Developer Documentation: UIPinchGestureRecognizer, UIPanGestureRecognizer — gesture setup and allowedTouchTypes
- Project research: `.planning/research/STACK.md` — full alternatives analysis and version compatibility (HIGH confidence, verified against Apple docs 2026-03-15)
- Project research: `.planning/research/ARCHITECTURE.md` — component diagram, data flow, anti-patterns (HIGH confidence, 2026-03-15)

### Secondary (MEDIUM confidence)

- tldraw Camera System Documentation (tldraw.dev/sdk-features/camera) — x,y,z camera model, pan/zoom formulas
- Steve Ruiz: "Creating a Zoom UI" (steveruiz.me) — pinch-center-fixed zoom algorithm
- infinitecanvas.cc Camera Lesson (infinitecanvas.cc/guide/lesson-004) — camera math validation
- Godot Engine: Emulating double precision on GPU — Double-to-Float boundary patterns
- Apple Developer Forums: "Drawing app using Metal slows down" — offscreen texture pattern confirmed by Apple engineers

### Tertiary (LOW confidence)

- WebSearch: MTKView delegate vs subclass pattern — consistent with Apple doc guidance but not directly from an authoritative Apple source specifically addressing the tradeoff for UIViewRepresentable usage

---

## Metadata

**Confidence breakdown:**
- Standard stack: HIGH — all system frameworks, zero external dependencies, verified against Apple docs
- Architecture: HIGH — patterns drawn directly from project ARCHITECTURE.md (researched 2026-03-15 from Apple docs and confirmed WWDC sessions)
- Camera math: HIGH — tldraw model and infinitecanvas.cc independently verify the same pan/zoom formulas
- Pitfalls: HIGH — Float precision pitfall, on-demand rendering, triple-buffer semaphore all documented in Apple Best Practices Guide and confirmed in Apple developer forums
- Fullscreen setup: HIGH — UIViewController override properties are stable API since iOS 7

**Research date:** 2026-03-15
**Valid until:** 2026-09-15 (stable platform APIs; check CAMetalDisplayLink additions if Xcode major version bumps)
