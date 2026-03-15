# Phase 1: Foundation - Context

**Gathered:** 2026-03-15
**Status:** Ready for planning

<domain>
## Phase Boundary

Establish the Metal rendering scaffold, camera system with Double-precision world coordinates, on-demand rendering, and fullscreen iPad experience. No strokes, no input handling — just a navigable blank canvas that proves all irreversible architectural decisions are correct.

</domain>

<decisions>
## Implementation Decisions

### Metal Rendering Setup
- Use MTKView wrapped in UIViewRepresentable for SwiftUI hosting
- On-demand rendering: `isPaused = true`, `enableSetNeedsDisplay = true` — only render when camera changes
- Triple buffering with dispatch semaphore (value 3) to prevent CPU/GPU contention
- Pixel format: `.bgra8Unorm` for MVP (HDR deferred to v2)
- Clear color renders as a light off-white background to confirm Metal is working
- Investigate `CAMetalDisplayLink` (iOS 17+) for ProMotion-aware frame pacing as enhancement

### Camera System (tldraw-style)
- Camera struct with `x: Double, y: Double, z: Double` (z = zoom level, 1.0 = default)
- `screenToCanvas(_ point: CGPoint) -> CGPoint` — converts screen touch to world coordinates
- `canvasToScreen(_ point: CGPoint) -> CGPoint` — converts world to screen (for debug/UI)
- Camera-relative rendering: subtract camera position (Double), then cast to Float for GPU uniform
- No zoom limits — infinite zoom in both directions

### Gesture Navigation
- `UIPinchGestureRecognizer` for zoom — keep pinch center fixed on canvas
- `UIPanGestureRecognizer` with `minimumNumberOfTouches = 2` for pan
- Both gestures restricted to `allowedTouchTypes = [.direct]` (finger only — Pencil draws)
- Gestures attached to the UIKit view, not SwiftUI
- Pan math: `Camera(x: x - dx / z, y: y - dy / z, z: z)`
- Zoom math: keep pinch center fixed by adjusting x,y when z changes

### Coordinate Precision
- World coordinates always Double — never store world positions as Float
- GPU receives camera-relative Float32 via uniform buffer
- Camera uniform struct: `struct CameraUniforms { var offset: SIMD2<Float>; var zoom: Float }`
- Conversion at render time: `Float(worldX - camera.x)`, `Float(worldY - camera.y)`

### Fullscreen UX
- Hide status bar via `prefersStatusBarHidden = true` in hosting view controller
- Auto-hide home indicator via `prefersHomeIndicatorAutoHidden = true`
- No safe area insets — canvas fills entire screen edge-to-edge

### Xcode Project Structure
- Target: iPadOS 17.0+
- Swift package: no external dependencies
- Directory structure: `App/`, `Rendering/`, `Model/`, `Input/`
- Entry point: SwiftUI App with single ContentView hosting CanvasMetalView

### Claude's Discretion
- Exact Metal shader implementation for the clear/background pass
- MTKView delegate vs subclass approach
- Whether to use a separate Renderer class or integrate into the UIViewRepresentable coordinator
- Grid or dot pattern on canvas background (optional visual aid for navigation)

</decisions>

<specifics>
## Specific Ideas

- Camera model directly inspired by tldraw's `{ x, y, z }` approach (Steve Ruiz's blog post)
- "Endless Paper" is the primary UX reference — seamless, friction-free navigation
- The foundation must feel "rock solid" — no jitter, no drift, no frame drops at idle
- Research flagged: MTKView continuous rendering drains battery — on-demand is non-negotiable from day one

</specifics>

<code_context>
## Existing Code Insights

### Reusable Assets
- None — greenfield project, no existing code

### Established Patterns
- None yet — this phase establishes the foundational patterns all subsequent phases will follow

### Integration Points
- SwiftUI App entry point → ContentView → CanvasMetalView (UIViewRepresentable) → MTKView
- Camera struct will be consumed by all subsequent phases (input, rendering, persistence)
- Metal device and command queue created here, shared across entire rendering pipeline

</code_context>

<deferred>
## Deferred Ideas

- CAMetalDisplayLink for ProMotion adaptive frame rate — investigate in Phase 1 but not required for success criteria
- Debug overlay showing camera position/zoom and FPS counter — useful for development but not a requirement
- Canvas background patterns (grid, dots) — polish item for Phase 3 or later

</deferred>

---

*Phase: 01-foundation*
*Context gathered: 2026-03-15*
