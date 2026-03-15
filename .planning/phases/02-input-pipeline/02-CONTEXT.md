# Phase 2: Input Pipeline - Context

**Gathered:** 2026-03-15
**Status:** Ready for planning

<domain>
## Phase Boundary

Capture all touch input correctly — finger drawing, two-finger navigation, Apple Pencil 240Hz coalesced samples, predicted touch buffering, and disambiguation. No stroke rendering — this phase produces a stream of canvas-coordinate points ready for Phase 3's stroke pipeline.

</domain>

<decisions>
## Implementation Decisions

### Claude's Discretion

All implementation decisions for this phase are at Claude's discretion. The following captures the intended approach based on requirements and Phase 1 architecture:

### Disambiguation Strategy
- Use `touchesBegan` touch count to lock gesture type immediately: 1 finger = draw, 2+ fingers = navigate
- Apple Pencil (`.stylus` touch type) bypasses disambiguation entirely — draws immediately with zero delay
- Once a gesture type is locked at `touchesBegan`, it cannot change mid-gesture (INPT-03)
- Finger drawing may use a very short disambiguation window (~50ms) to detect if a second finger is arriving — Claude to determine if needed or if immediate lock is sufficient

### Touch Point Data Model
- Each captured point carries: canvas-space (x, y) as Double, timestamp, pressure (0.0–1.0, finger defaults to a constant), touch type (finger vs pencil)
- Apple Pencil additionally captures: altitude angle, azimuth angle (for future tilt-based brush effects in v2)
- Velocity is derived from consecutive timestamps/positions, not stored per-point
- Points are converted from screen to canvas coordinates using `Camera.screenToCanvas()` at capture time

### Coalesced & Predicted Touches
- Coalesced touches (`coalescedTouches(for:)`) processed on every `touchesMoved` for Apple Pencil 240Hz fidelity (INPT-05)
- Predicted touches (`predictedTouches(for:)`) held in a separate buffer, fully replaced (not appended) each frame (INPT-06, INPT-07)
- Predicted points are flushed before next real touch data arrives

### Visual Feedback (Phase 2 Testing)
- Minimal debug visualization: simple polyline connecting captured points (thin 1px line, no smoothing or variable width)
- Debug visualization is behind a compile flag or debug-only toggle — not shipped to production
- Primary verification through unit tests proving coordinate conversion, disambiguation, and predicted touch replacement correctness

### Palm Rejection
- When Apple Pencil is the active drawing instrument, ignore all `.direct` (finger) touches for drawing — fingers only trigger navigation gestures
- When drawing with finger (no Pencil), allow simultaneous two-finger navigation if second finger arrives after disambiguation lock (existing pan/pinch gestures handle this via `minimumNumberOfTouches = 2`)
- UIKit's built-in palm rejection applies when Apple Pencil is connected

</decisions>

<specifics>
## Specific Ideas

No specific requirements — open to standard approaches. Key principle from Phase 1: "rock solid" input with no drift or ambiguity.

</specifics>

<code_context>
## Existing Code Insights

### Reusable Assets
- `Camera.screenToCanvas(_ point: CGPoint) -> CGPoint`: Ready to convert screen touches to world coordinates
- `CanvasMetalView.Coordinator`: Already owns Camera and handles gesture recognition — input handling extends this
- Existing `UIPanGestureRecognizer` (2-finger) and `UIPinchGestureRecognizer` already configured with `allowedTouchTypes = [.direct]`

### Established Patterns
- Coordinator owns Camera directly (not SwiftUI @Binding) for hot gesture path performance
- Incremental deltas with reset (`gesture.setTranslation(.zero)`, `gesture.scale = 1.0`)
- Simultaneous gesture recognition via `shouldRecognizeSimultaneouslyWith` returning true
- On-demand rendering: `mtkView.setNeedsDisplay()` called after state changes

### Integration Points
- `CanvasMetalView.Coordinator` is the natural home for `touchesBegan/Moved/Ended/Cancelled` overrides
- Need to either subclass or use a custom UIView to receive raw touch events (gesture recognizers alone insufficient for coalesced/predicted touches)
- `Input/` directory in project structure planned but empty — new files go here
- Touch point output feeds into Phase 3's stroke pipeline (not yet built)

</code_context>

<deferred>
## Deferred Ideas

None — discussion stayed within phase scope

</deferred>

---

*Phase: 02-input-pipeline*
*Context gathered: 2026-03-15*
