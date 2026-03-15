# Phase 2: Input Pipeline - Research

**Researched:** 2026-03-15
**Domain:** UIKit touch handling — raw touch events, coalesced/predicted touches, Apple Pencil, gesture disambiguation
**Confidence:** HIGH

<user_constraints>
## User Constraints (from CONTEXT.md)

### Locked Decisions

All implementation decisions for this phase are at Claude's discretion. The following captures the intended approach based on requirements and Phase 1 architecture:

**Disambiguation Strategy**
- Use `touchesBegan` touch count to lock gesture type immediately: 1 finger = draw, 2+ fingers = navigate
- Apple Pencil (`.stylus` touch type) bypasses disambiguation entirely — draws immediately with zero delay
- Once a gesture type is locked at `touchesBegan`, it cannot change mid-gesture (INPT-03)
- Finger drawing may use a very short disambiguation window (~50ms) to detect if a second finger is arriving — Claude to determine if needed or if immediate lock is sufficient

**Touch Point Data Model**
- Each captured point carries: canvas-space (x, y) as Double, timestamp, pressure (0.0–1.0, finger defaults to a constant), touch type (finger vs pencil)
- Apple Pencil additionally captures: altitude angle, azimuth angle (for future tilt-based brush effects in v2)
- Velocity is derived from consecutive timestamps/positions, not stored per-point
- Points are converted from screen to canvas coordinates using `Camera.screenToCanvas()` at capture time

**Coalesced & Predicted Touches**
- Coalesced touches (`coalescedTouches(for:)`) processed on every `touchesMoved` for Apple Pencil 240Hz fidelity (INPT-05)
- Predicted touches (`predictedTouches(for:)`) held in a separate buffer, fully replaced (not appended) each frame (INPT-06, INPT-07)
- Predicted points are flushed before next real touch data arrives

**Visual Feedback (Phase 2 Testing)**
- Minimal debug visualization: simple polyline connecting captured points (thin 1px line, no smoothing or variable width)
- Debug visualization is behind a compile flag or debug-only toggle — not shipped to production
- Primary verification through unit tests proving coordinate conversion, disambiguation, and predicted touch replacement correctness

**Palm Rejection**
- When Apple Pencil is the active drawing instrument, ignore all `.direct` (finger) touches for drawing — fingers only trigger navigation gestures
- When drawing with finger (no Pencil), allow simultaneous two-finger navigation if second finger arrives after disambiguation lock
- UIKit's built-in palm rejection applies when Apple Pencil is connected

### Claude's Discretion

All implementation decisions for this phase are at Claude's discretion (as stated in CONTEXT.md).

### Deferred Ideas (OUT OF SCOPE)

None — discussion stayed within phase scope
</user_constraints>

<phase_requirements>
## Phase Requirements

| ID | Description | Research Support |
|----|-------------|-----------------|
| INPT-01 | Single-finger touch captures drawing input as stroke points in canvas coordinates | Custom UIView subclass with `touchesBegan/Moved/Ended`, `Camera.screenToCanvas()` conversion at capture time |
| INPT-02 | Two-finger touch triggers pan/zoom navigation (not drawing) | Existing `UIPanGestureRecognizer(minimumNumberOfTouches:2)` + `UIPinchGestureRecognizer` already wired; raw touches with 2+ count skip drawing |
| INPT-03 | Touch disambiguation locks at touchesBegan — 1 finger=draw, 2 fingers=navigate | `gestureType` enum stored at `touchesBegan`, never mutated mid-gesture |
| INPT-04 | Apple Pencil input bypasses disambiguation delay and draws immediately | `touch.type == .stylus` check at `touchesBegan` — zero delay path |
| INPT-05 | Coalesced touches are processed for Apple Pencil 240Hz fidelity | `event.coalescedTouches(for: touch)` called immediately in `touchesMoved` before any other work |
| INPT-06 | Predicted touches render speculatively for low-latency ink feel | `event.predictedTouches(for: touch)` read into separate `predictedPoints` array |
| INPT-07 | Predicted vertices are flushed before next real touch data arrives | `predictedPoints` array is fully replaced (assigned, not appended) at start of each `touchesMoved` |
</phase_requirements>

---

## Summary

Phase 2 builds the raw input capture layer that feeds into Phase 3's stroke pipeline. The implementation has three interlocking concerns: (1) receiving raw touch events at the highest fidelity the hardware offers, (2) disambiguating gesture intent at first touch without mid-gesture changes, and (3) producing a clean stream of canvas-coordinate `StrokePoint` values that Phase 3 can consume without knowing anything about UIKit.

The key architectural constraint is that `coalescedTouches(for:)` and `predictedTouches(for:)` are only accessible via `UIEvent` in `touchesBegan/Moved/Ended/Cancelled` — gesture recognizers do not expose them. This means the canvas view must receive raw touch events directly. Since `MTKView` does not override touch handling, the solution is to subclass `MTKView` (or create a transparent overlay `UIView`) so raw touch methods fire alongside the existing gesture recognizers. All four standard `touches*` methods must be overridden.

The disambiguation strategy is simple and instant: count touches at `touchesBegan`, lock `gestureType` to `.draw` (1 finger or stylus) or `.navigate` (2+ fingers), and never revisit that decision. Apple Pencil (`.stylus`) is detected via `UITouch.type` and gets the `.draw` path immediately with no window. The ~50ms window considered in the CONTEXT.md is unnecessary — `touchesBegan` delivers all touches in the set simultaneously, so a count of 1 vs 2 is already deterministic at that moment.

**Primary recommendation:** Subclass `MTKView` as `CanvasTouchView`; override all four `touches*` methods there. Keep all input logic in `Input/InputHandler.swift` (pure Swift, no Metal imports), fed by the view. This separation makes coordinate conversion and disambiguation fully unit-testable without a GPU or simulator.

---

## Standard Stack

### Core
| API | Availability | Purpose | Why Standard |
|-----|-------------|---------|--------------|
| `UIView.touchesBegan(_:with:)` | iOS 2.0+ | Raw touch start, disambiguation lock | Only way to see touch count before gesture recognizers act |
| `UIView.touchesMoved(_:with:)` | iOS 2.0+ | Ongoing point capture | Only entry point for coalesced touch extraction |
| `UIView.touchesEnded(_:with:)` | iOS 2.0+ | Stroke commit | Finalizes the point sequence |
| `UIView.touchesCancelled(_:with:)` | iOS 2.0+ | Stroke discard (system interrupt) | Required to avoid ghost strokes on phone calls etc. |
| `UIEvent.coalescedTouches(for:)` | iOS 9.0+ | Extract all 240Hz Pencil samples | UIKit batches inter-frame touches here by default |
| `UIEvent.predictedTouches(for:)` | iOS 9.0+ | Speculative future points | OS predicts next 1–2 positions for ink feel |
| `UITouch.type` | iOS 9.0+ | `.direct` (finger) vs `.stylus` (Pencil) | Disambiguation and palm rejection |
| `UITouch.force` | iOS 9.0+ | Pressure (0.0–1.0, Pencil or 3D Touch) | Passed through to Phase 3 stroke width |
| `UITouch.altitudeAngle` | iOS 9.1+ | Pencil tilt (radians, π/2 = perpendicular) | Stored for v2 tilt brush effects |
| `UITouch.azimuthAngle(in:)` | iOS 9.1+ | Pencil rotation around axis | Stored for v2 tilt brush effects |
| `UITouch.preciseLocation(in:)` | iOS 9.1+ | Sub-pixel Pencil location | Use instead of `location(in:)` for Pencil touches |
| `UIGestureRecognizer.allowedTouchTypes` | iOS 9.0+ | Restrict gesture to finger or pencil | Already used in Phase 1 for pan/pinch |

### Supporting
| API | Availability | Purpose | When to Use |
|-----|-------------|---------|-------------|
| `UIGestureRecognizer.requiresExclusiveTouchType` | iOS 9.2+ | Prevent gesture from mixing touch types | Set `false` on pan/pinch to allow simultaneous finger + Pencil navigation |
| `UITouch.timestamp` | iOS 2.0+ | Point timestamp for velocity derivation | Already on every UITouch; no extra cost |
| `MTKView` subclassing | iOS 9.0+ | Override `touches*` on the Metal view | Avoids adding a separate overlay view |

### Alternatives Considered
| Instead of | Could Use | Tradeoff |
|------------|-----------|----------|
| MTKView subclass for raw touches | Transparent overlay UIView over MTKView | Overlay approach works but adds a view to the hierarchy and requires hit-test passthrough plumbing; subclassing MTKView is simpler |
| Immediate lock at `touchesBegan` | 50ms timer to detect second finger | Timer approach adds latency for single-finger drawing; `touchesBegan` delivers all simultaneous touches in the set at once, so count is deterministic — no timer needed |
| `UITouch.preciseLocation(in:)` | `UITouch.location(in:)` | `location(in:)` returns ~1pt granularity; `preciseLocation(in:)` returns sub-pixel for Apple Pencil — always use precise for Pencil touches |

**Installation:** No packages. All APIs are UIKit system framework.

---

## Architecture Patterns

### Recommended Project Structure
```
InfiniteCanvas/
├── App/                        # (existing)
├── Model/                      # (existing — Camera.swift)
├── Rendering/                  # (existing — Renderer, CanvasMetalView)
└── Input/                      # (empty — Phase 2 files go here)
    ├── StrokePoint.swift        # Value type: canvas-coord point with metadata
    ├── InputHandler.swift       # Pure Swift — disambiguation logic, point buffer mgmt
    └── CanvasTouchView.swift    # MTKView subclass — bridges UIKit touches → InputHandler
```

### Pattern 1: MTKView Subclass for Raw Touch Access
**What:** Subclass `MTKView` as `CanvasTouchView`. Override all four `touches*` methods. Forward calls to `InputHandler`. Use `CanvasTouchView` in `CanvasMetalView.makeUIView` instead of plain `MTKView`.
**When to use:** Anytime raw `UIEvent` access (coalesced, predicted) is needed alongside gesture recognizers on the same view.

```swift
// Source: UIKit documentation pattern — MTKView inherits UIView's responder chain
final class CanvasTouchView: MTKView {
    weak var inputHandler: InputHandler?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let event else { return }
        inputHandler?.touchesBegan(touch, event: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let event else { return }
        inputHandler?.touchesMoved(touch, event: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let event else { return }
        inputHandler?.touchesEnded(touch, event: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = touches.first, let event else { return }
        inputHandler?.touchesCancelled(touch, event: event)
    }
}
```

### Pattern 2: Instant Disambiguation at touchesBegan
**What:** At `touchesBegan`, inspect `event.allTouches?.count` (or `touches.count` for touches beginning simultaneously) and lock `gestureType`. Never mutate it until the gesture ends.
**When to use:** Any drawing app with 1-finger-draw / 2-finger-navigate.

```swift
// Source: UIKit touch handling docs, Apple TouchCanvas sample pattern
enum GestureType {
    case drawing
    case navigating
    case undetermined  // only valid before touchesBegan completes
}

// In InputHandler.touchesBegan:
let touchCount = event.allTouches?.filter { $0.phase != .ended && $0.phase != .cancelled }.count ?? touches.count
let isPencil = touch.type == .stylus

if isPencil {
    gestureType = .drawing          // Pencil: immediate, no count check needed
} else if touchCount >= 2 {
    gestureType = .navigating       // 2+ fingers: navigation
} else {
    gestureType = .drawing          // 1 finger: drawing
}
```

### Pattern 3: Coalesced Touch Extraction
**What:** In `touchesMoved`, call `event.coalescedTouches(for: touch)` immediately (before any other work) and iterate all returned touches to extract points. On Apple Pencil, this yields up to 4 intermediate samples between UIKit delivery ticks.
**When to use:** Every `touchesMoved` call — call it unconditionally, the returned array is never nil (returns the primary touch if no coalesced data exists).

```swift
// Source: Apple Developer Documentation — Getting high-fidelity input with coalesced touches
// https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/handling_touches_in_your_view/getting_high-fidelity_input_with_coalesced_touches
func touchesMoved(_ touch: UITouch, event: UIEvent) {
    guard gestureType == .drawing else { return }

    // CRITICAL: call coalescedTouches immediately, before any other work
    let coalescedTouches = event.coalescedTouches(for: touch) ?? [touch]

    for coalescedTouch in coalescedTouches {
        let canvasPoint = camera.screenToCanvas(
            coalescedTouch.type == .stylus
                ? coalescedTouch.preciseLocation(in: view)
                : coalescedTouch.location(in: view)
        )
        let point = StrokePoint(
            x: canvasPoint.x,
            y: canvasPoint.y,
            timestamp: coalescedTouch.timestamp,
            pressure: coalescedTouch.type == .stylus ? coalescedTouch.force : 0.5,
            touchType: coalescedTouch.type == .stylus ? .pencil : .finger,
            altitude: coalescedTouch.altitudeAngle,
            azimuth: coalescedTouch.azimuthAngle(in: view)
        )
        committedPoints.append(point)
    }

    // Replace predicted points (never append)
    predictedPoints = (event.predictedTouches(for: touch) ?? []).map { t in
        StrokePoint(from: t, camera: camera, view: view)
    }
}
```

### Pattern 4: Predicted Touch Replace Protocol
**What:** `predictedPoints` is a separate array that is fully replaced (not appended) on every `touchesMoved`. At the start of each `touchesMoved` call, the previous predictions are discarded — they are superseded by new real touch data plus new predictions.
**When to use:** Every drawing app using predicted touches. Getting this wrong permanently corrupts stroke geometry with ghost point artifacts.

```swift
// Correct: full replace each frame
predictedPoints = (event.predictedTouches(for: touch) ?? []).map { ... }

// WRONG — never do this:
predictedPoints.append(contentsOf: ...)  // accumulates stale predictions
```

### Pattern 5: StrokePoint Value Type
**What:** Pure Swift struct with no UIKit imports — carries all data Phase 3 needs.
**When to use:** All canvas coordinate points flowing out of the input layer.

```swift
// Source: design pattern — UIKit-free value type for testability
struct StrokePoint {
    let x: Double          // canvas-space (from Camera.screenToCanvas)
    let y: Double          // canvas-space (from Camera.screenToCanvas)
    let timestamp: TimeInterval
    let pressure: Float    // 0.0–1.0; finger = 0.5 constant
    let touchType: TouchType
    let altitude: Double   // radians; π/2 = perpendicular; finger = π/2
    let azimuth: Double    // radians; finger = 0.0

    enum TouchType { case finger, pencil }
}
```

### Anti-Patterns to Avoid
- **Using gesture recognizers instead of raw touches:** `UIPanGestureRecognizer` does not expose `coalescedTouches` or `predictedTouches` — the UIEvent is not accessible from gesture callbacks. Raw `touches*` methods are required.
- **Calling coalescedTouches after doing other work in touchesMoved:** The coalesced array is only valid during the `touchesMoved` call. Copy all values out immediately.
- **Appending predicted touches:** Predicted points represent the system's guess for THIS frame. On next frame, discard all of them entirely and replace with the new prediction. Never append across frames.
- **Using `location(in:)` for Pencil:** Always use `preciseLocation(in:)` for `.stylus` touches. `location(in:)` rounds to point granularity, discarding the sub-pixel Pencil data.
- **Storing UITouch or UIEvent references:** Both are recycled by UIKit after the event handler returns. Always copy values out (position, force, angles, timestamp) into a `StrokePoint` during the handler.
- **Mid-gesture type switching:** If a second finger arrives after `touchesBegan`, the gesture is already locked. Ignore it for drawing purposes — the existing pan/pinch gesture recognizers handle navigation independently.

---

## Don't Hand-Roll

| Problem | Don't Build | Use Instead | Why |
|---------|-------------|-------------|-----|
| Apple Pencil detection | Custom stylus heuristic | `UITouch.type == .stylus` | System property — accurate, no heuristic needed |
| Palm rejection | Finger-size / position heuristic | UIKit built-in palm rejection (active when Pencil connected) + `allowedTouchTypes` on gesture recognizers | UIKit does palm rejection automatically when Pencil is active; custom heuristics produce false positives |
| High-frequency sampling | Timer polling or CADisplayLink sampling | `event.coalescedTouches(for:)` in `touchesMoved` | The OS already batches intermediate samples here; polling would miss samples between delivery ticks |
| Predicted touch latency compensation | Custom Kalman filter or linear extrapolation | `event.predictedTouches(for:)` | OS uses device motion model for prediction — always better than app-level extrapolation |

**Key insight:** UIKit's touch pipeline is a system service. The app's job is to call the right APIs in the right order, not to reproduce the functionality those APIs already provide.

---

## Common Pitfalls

### Pitfall 1: Forgetting touchesCancelled
**What goes wrong:** System interruptions (phone call, Siri, notification interaction) cancel the active gesture. If `touchesCancelled` is not handled, the stroke buffer accumulates points forever and the gesture lock is never cleared.
**Why it happens:** Easy to forget — there is no visible failure during normal testing.
**How to avoid:** Implement `touchesCancelled` identically to `touchesEnded` for stroke commit purposes, or discard the in-progress stroke and reset state.
**Warning signs:** Strokes that continue after app backgrounding or after a notification appears.

### Pitfall 2: Main Thread Touch Processing Blocking Coalesced Sample Delivery
**What goes wrong:** If the main thread is blocked during `touchesMoved` (e.g., by synchronous work in `InputHandler`), UIKit cannot deliver the next coalesced batch. At 240Hz, the window between deliveries is 4ms. Any work exceeding this causes dropped samples that produce notched, angular strokes.
**Why it happens:** The UIEvent with coalesced touches is only valid during the `touchesMoved` call. If delivery is delayed, the samples for that tick are lost.
**How to avoid:** In `touchesMoved`, copy coalesced touch data into a lightweight `StrokePoint` array immediately. Defer all heavier work (mesh generation, rendering) to `Renderer.draw(in:)` which runs on the Metal frame callback, not the touch callback.
**Warning signs:** Strokes look smooth at 60Hz input but angular at 240Hz Pencil input.

### Pitfall 3: Touch Disambiguation Race with Second Finger
**What goes wrong:** User puts down one finger, immediately adds a second. If the view receives two separate `touchesBegan` calls (one per finger) rather than one call with both touches, and the handler only checks `touches.count` (not `event.allTouches`), the first call will lock `gestureType = .drawing`. The second finger then generates drawing points rather than triggering navigation.
**Why it happens:** iOS may call `touchesBegan` once with both touches simultaneously, or with a slight delay between them depending on hardware and touch timing.
**How to avoid:** In `touchesBegan`, check `event.allTouches?.filter { $0.phase == .began || $0.phase == .stationary || $0.phase == .moved }.count` to capture all active touches. Also handle the case where a second touch arrives via a second `touchesBegan` call while a drawing gesture is in progress — if `gestureType == .drawing` and a new touch arrives, cancel the stroke and switch to `.navigating`.
**Warning signs:** Two-finger gestures occasionally produce a short drawing stroke before triggering navigation.

### Pitfall 4: Predicted Touch Accumulation
**What goes wrong:** `predictedPoints.append(contentsOf: event.predictedTouches(...))` is used instead of full replacement. After several frames, `predictedPoints` contains hundreds of stale ghost positions that all render as part of the stroke, producing a jagged smear.
**Why it happens:** Append is the default mental model for building an array. The replace semantics are unintuitive.
**How to avoid:** Always write `predictedPoints = (event.predictedTouches(for: touch) ?? []).map { ... }` — assignment, not append.
**Warning signs:** Stroke tip shows a long trail or cloud of extra points that never disappear.

### Pitfall 5: Storing UITouch/UIEvent References Past the Handler
**What goes wrong:** `self.currentTouch = touch` stores a reference to the UITouch object. After `touchesMoved` returns, UIKit recycles the UITouch — accessing its properties later returns undefined or stale values.
**Why it happens:** UITouch looks like a normal object. It is actually pooled and reused by UIKit.
**How to avoid:** Copy all needed properties (`location`, `force`, `altitudeAngle`, `azimuthAngle`, `timestamp`, `type`) into a `StrokePoint` value type during the handler. Never store UITouch or UIEvent references beyond the handler scope.
**Warning signs:** Coordinates read outside the handler always return zero or the last valid value.

### Pitfall 6: Not Setting isMultipleTouchEnabled on CanvasTouchView
**What goes wrong:** `UIView.isMultipleTouchEnabled` defaults to `false`. With multi-touch disabled, only the first touch in any gesture is delivered to `touches*` methods. Two-finger gestures never appear in `touchesBegan`.
**Why it happens:** Default UIKit behavior hides this.
**How to avoid:** Set `canvasTouchView.isMultipleTouchEnabled = true` in `makeUIView`.
**Warning signs:** Two-finger pan/pinch works via gesture recognizers but `event.allTouches?.count` is always 1 in raw touch methods.

---

## Code Examples

### Complete InputHandler State Machine Skeleton
```swift
// Source: synthesized from Apple TouchCanvas sample + UIKit documentation patterns
final class InputHandler {
    private enum GestureType { case drawing, navigating, none }

    weak var camera: Camera?  // or pass via method — avoids retain cycle

    private(set) var committedPoints: [StrokePoint] = []
    private(set) var predictedPoints: [StrokePoint] = []
    private var gestureType: GestureType = .none

    func touchesBegan(_ touch: UITouch, event: UIEvent, in view: UIView) {
        let allTouchCount = event.allTouches?
            .filter { $0.phase != .ended && $0.phase != .cancelled }
            .count ?? 1

        if touch.type == .stylus {
            gestureType = .drawing
            committedPoints = []
            appendPoint(from: touch, in: view)
        } else if allTouchCount >= 2 {
            gestureType = .navigating
            committedPoints = []   // discard any partial stroke
        } else {
            gestureType = .drawing
            committedPoints = []
            appendPoint(from: touch, in: view)
        }
        predictedPoints = []
    }

    func touchesMoved(_ touch: UITouch, event: UIEvent, in view: UIView) {
        guard gestureType == .drawing else { return }

        // CRITICAL: copy coalesced data immediately
        let coalesced = event.coalescedTouches(for: touch) ?? [touch]
        for t in coalesced {
            appendPoint(from: t, in: view)
        }

        // Full replace, never append
        predictedPoints = (event.predictedTouches(for: touch) ?? []).map {
            makeStrokePoint(from: $0, in: view)
        }
    }

    func touchesEnded(_ touch: UITouch, event: UIEvent, in view: UIView) {
        guard gestureType == .drawing else {
            reset()
            return
        }
        appendPoint(from: touch, in: view)
        predictedPoints = []
        // Phase 3 will consume committedPoints here
        reset()
    }

    func touchesCancelled(_ touch: UITouch, event: UIEvent, in view: UIView) {
        committedPoints = []
        predictedPoints = []
        reset()
    }

    private func reset() {
        gestureType = .none
    }

    private func appendPoint(from touch: UITouch, in view: UIView) {
        committedPoints.append(makeStrokePoint(from: touch, in: view))
    }

    private func makeStrokePoint(from touch: UITouch, in view: UIView) -> StrokePoint {
        guard let cam = camera else { fatalError("InputHandler requires camera") }
        let screenPoint = touch.type == .stylus
            ? touch.preciseLocation(in: view)
            : touch.location(in: view)
        let canvasPoint = cam.screenToCanvas(screenPoint)
        return StrokePoint(
            x: canvasPoint.x,
            y: canvasPoint.y,
            timestamp: touch.timestamp,
            pressure: touch.type == .stylus ? Float(touch.force) : 0.5,
            touchType: touch.type == .stylus ? .pencil : .finger,
            altitude: touch.altitudeAngle,
            azimuth: touch.azimuthAngle(in: view)
        )
    }
}
```

### Second-Finger Mid-Gesture Handling
```swift
// In InputHandler.touchesBegan, handle second finger arriving during a drawing gesture:
if gestureType == .drawing && (event.allTouches?.count ?? 0) >= 2 {
    // Cancel in-progress stroke; switch to navigation
    committedPoints = []
    predictedPoints = []
    gestureType = .navigating
    return
}
```

### Debug Visualization Compile Flag
```swift
// In CanvasMetalView or a debug overlay:
#if DEBUG
// Draw thin 1px polyline through committedPoints + predictedPoints
// Predicted points: draw dashed or lighter color
#endif
```

---

## State of the Art

| Old Approach | Current Approach | When Changed | Impact |
|--------------|------------------|--------------|--------|
| `location(in:)` for all touches | `preciseLocation(in:)` for Pencil touches | iOS 9.1 (2015) | Sub-pixel Pencil accuracy |
| `CVDisplayLink` timer-based touch polling | `coalescedTouches(for:)` in `touchesMoved` | iOS 9.0 (2015) | All inter-frame samples delivered automatically |
| Manual latency compensation | `predictedTouches(for:)` | iOS 9.0 (2015) | OS-level prediction using device motion model |
| `UITouchType.pencil` | `UITouchType.stylus` | API naming — both refer to Apple Pencil | `.stylus` is the enum case name in Swift |
| `allowedTouchTypes` integer array | Still `allowedTouchTypes: [NSNumber]` | iOS 9.0 — no change | Wrap enum raw value: `NSNumber(value: UITouch.TouchType.direct.rawValue)` |

**Deprecated/outdated:**
- `UITouch.tapCount` for disambiguation: tap count is irrelevant for drawing — use `type` and `phase` instead.
- Checking `maximumPossibleForce` to normalize force: on Apple Pencil, `force` is already normalized 0–1; `maximumPossibleForce` is for 3D Touch normalization on iPhones.

---

## Open Questions

1. **Force value range for Apple Pencil 1 vs Pencil 2**
   - What we know: `UITouch.force` returns a value in the range 0.0–1.0 for Apple Pencil; `maximumPossibleForce` is 1.0 for Pencil (not variable like 3D Touch).
   - What's unclear: Whether force == 0.0 is realistically possible during normal drawing (hovering Pencil?) or always > 0 when touching.
   - Recommendation: Use force directly as pressure input to Phase 3 without normalization. Clamp to 0.1–1.0 range to prevent zero-width strokes.

2. **`gestureType` thread safety**
   - What we know: All `touches*` methods fire on the main thread. The `Renderer.draw(in:)` callback fires on a different thread (Metal's render thread).
   - What's unclear: Whether `InputHandler` state (committedPoints, predictedPoints) needs explicit thread protection if Renderer reads it during draw.
   - Recommendation: Pass point arrays to Renderer via a copy at stroke commit time (end of `touchesEnded`) rather than having Renderer read live input state directly. This removes the data race entirely without locks.

3. **Simultaneous Pencil drawing + two-finger navigation**
   - What we know: `requiresExclusiveTouchType = false` allows gesture recognizers to mix touch types. The existing pan/pinch gesture recognizers have `allowedTouchTypes = [.direct]` (finger only).
   - What's unclear: If user is drawing with Pencil and then places two fingers for navigation — should navigation engage? CONTEXT.md says "fingers only trigger navigation gestures" when Pencil is drawing.
   - Recommendation: Do not change existing gesture recognizer configuration. Navigation with fingers while Pencil is drawing is already blocked since pan/pinch require `.direct` touches only and the Pencil is `.stylus`. No extra handling needed.

---

## Validation Architecture

### Test Framework
| Property | Value |
|----------|-------|
| Framework | XCTest (Xcode built-in) |
| Config file | InfiniteCanvas.xcodeproj (no separate config file) |
| Quick run command | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/InputHandlerTests` |
| Full suite command | `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'` |

### Phase Requirements → Test Map

| Req ID | Behavior | Test Type | Automated Command | File Exists? |
|--------|----------|-----------|-------------------|-------------|
| INPT-01 | Single-finger touch produces StrokePoint in canvas coordinates | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testSingleFingerProducesDrawingPoints` | Wave 0 |
| INPT-02 | Two-finger touch produces no drawing points | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testTwoFingerProducesNoDrawingPoints` | Wave 0 |
| INPT-03 | Gesture lock immutable after touchesBegan | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testGestureTypeLockImmutable` | Wave 0 |
| INPT-04 | Pencil touch bypasses disambiguation, produces points immediately | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testPencilBypassesDisambiguation` | Wave 0 |
| INPT-05 | Coalesced touches all appear in committedPoints | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testCoalescedTouchesAllCaptured` | Wave 0 |
| INPT-06 | Predicted touches appear in predictedPoints buffer | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testPredictedTouchesPopulatedSeparately` | Wave 0 |
| INPT-07 | Predicted buffer replaced (not appended) each frame | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testPredictedTouchesReplacedNotAppended` | Wave 0 |
| INPT-01 | Canvas coordinate conversion correctness | unit | `xcodebuild test ... -only-testing:InfiniteCanvasTests/InputHandlerTests/testCoordinateConversionUsesCamera` | Wave 0 |

**Testing approach note:** `InputHandler` is pure Swift with no UIKit direct dependencies in its core logic — it receives `UITouch` and `UIEvent` objects but these can be avoided by designing a thin protocol/adapter layer. The cleanest testable design: `InputHandler` works on `RawTouchSample` (a plain struct) so tests can inject synthetic samples without a real UITouch. `CanvasTouchView` translates UITouch → RawTouchSample at the UIKit boundary.

```swift
// Testable design: InputHandler consumes this, not UITouch directly
struct RawTouchSample {
    let screenX: CGFloat
    let screenY: CGFloat
    let timestamp: TimeInterval
    let force: Float
    let touchType: StrokePoint.TouchType
    let altitude: Double
    let azimuth: Double
}
```

### Sampling Rate
- **Per task commit:** `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)' -only-testing:InfiniteCanvasTests/InputHandlerTests`
- **Per wave merge:** `xcodebuild test -scheme InfiniteCanvas -destination 'platform=iOS Simulator,name=iPad Pro 13-inch (M4)'`
- **Phase gate:** Full suite green before `/gsd:verify-work`

### Wave 0 Gaps
- [ ] `InfiniteCanvasTests/InputHandlerTests.swift` — covers INPT-01 through INPT-07 (all 8 test cases above)
- [ ] `InfiniteCanvas/Input/StrokePoint.swift` — data model
- [ ] `InfiniteCanvas/Input/InputHandler.swift` — pure Swift handler
- [ ] `InfiniteCanvas/Input/CanvasTouchView.swift` — MTKView subclass

---

## Sources

### Primary (HIGH confidence)
- Apple Developer Documentation: `UIEvent.coalescedTouches(for:)` — coalesced touch API, iOS 9.0+
  https://developer.apple.com/documentation/uikit/uievent/coalescedtouches(for:)
- Apple Developer Documentation: `UIEvent.predictedTouches(for:)` — predicted touch API, iOS 9.0+
  https://developer.apple.com/documentation/uikit/uievent/1613814-predictedtouches
- Apple Developer Documentation: Getting high-fidelity input with coalesced touches
  https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/handling_touches_in_your_view/getting_high-fidelity_input_with_coalesced_touches
- Apple Developer Documentation: Minimizing latency with predicted touches
  https://developer.apple.com/documentation/uikit/minimizing-latency-with-predicted-touches
- Apple Developer Documentation: Incorporating predicted touches into an app
  https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/handling_touches_in_your_view/minimizing_latency_with_predicted_touches/incorporating_predicted_touches_into_an_app
- Apple Developer Documentation: Leveraging touch input for drawing apps
  https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/leveraging_touch_input_for_drawing_apps
- Apple Developer Documentation: `UITouch.preciseLocation(in:)` — sub-pixel Pencil location
  https://developer.apple.com/documentation/uikit/uitouch/1618134-preciselocation
- Apple Developer Documentation: `UIGestureRecognizer.allowedTouchTypes` — touch type filtering
  https://developer.apple.com/documentation/uikit/uigesturerecognizer/1624223-allowedtouchtypes
- Apple Developer Documentation: `UIGestureRecognizer.requiresExclusiveTouchType`
  https://developer.apple.com/documentation/uikit/uigesturerecognizer/1649116-requiresexclusivetouchtype
- Project Research: `.planning/research/SUMMARY.md` — pitfall 2 (main thread blocking coalesced samples), pitfall 3 (predicted touch discard protocol), pitfall 7 (SwiftUI state boundary)
- Existing codebase: `CanvasMetalView.swift`, `Camera.swift` — established patterns reused directly

### Secondary (MEDIUM confidence)
- Swift by Sundell: Building iPad Pro features in Swift — `allowedTouchTypes` for Pencil gesture separation
  https://www.swiftbysundell.com/articles/building-ipad-pro-features-in-swift/
- Apple TouchCanvas sample (via robovm mirror) — canonical coalesced/predicted touch implementation pattern
  https://github.com/robovm/apple-ios-samples/blob/master/TouchCanvasUsingUITouchefficientlyandeffectively/TouchCanvas/ViewController.swift

### Tertiary (LOW confidence)
- FlexMonkey/AdvancedTouch — iOS 9-era coalesced touch demo confirming API behavior
  https://github.com/FlexMonkey/AdvancedTouch

---

## Metadata

**Confidence breakdown:**
- Standard stack: HIGH — all APIs are Apple first-party UIKit, iOS 9.0+, stable since introduction
- Architecture: HIGH — UIKit raw touch + MTKView subclass pattern is the only way to access coalesced/predicted touches; no alternatives
- Pitfalls: HIGH — coalesced call order, predicted replace semantics, UITouch pooling all documented in official Apple sources and project research; `isMultipleTouchEnabled` default is a known UIKit gotcha

**Research date:** 2026-03-15
**Valid until:** Stable — UIKit touch APIs have not changed since iOS 9.0; valid indefinitely unless Apple releases PencilKit-only future restriction
