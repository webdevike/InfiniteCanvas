# Pitfalls Research

**Domain:** Metal-based iPad infinite canvas drawing app
**Researched:** 2026-03-15
**Confidence:** HIGH (most pitfalls verified via Apple Developer Forums, official docs, multiple developer sources)

---

## Critical Pitfalls

### Pitfall 1: Floating-Point Precision Loss at Extreme Zoom

**What goes wrong:**
Single-precision Float (7 decimal digits) is the GPU's native type. When world coordinates are passed directly to shaders, objects start jittering, snapping to grid positions, or rendering visibly misaligned when the camera is zoomed far in or far out. The artifact appears gradually — subtle wobble at 100x zoom, fully broken geometry at 10,000x.

**Why it happens:**
Developers start with `Float` everywhere because Metal shaders require it. World coordinates accumulate scale, and when a stroke centimeter away in world space gets multiplied by a 10,000x zoom factor before converting to screen space, you lose 4 digits of precision — enough for visible pixel-level errors.

**How to avoid:**
Store all world coordinates as `Double` (CPU/Swift side). Compute the camera-relative offset in `Double` on the CPU before uploading to the GPU. Upload only the camera-relative `Float` offset per vertex — the GPU never sees absolute world coordinates. The PROJECT.md correctly documents this as `Double (world) → Float (GPU)`. Do not shortcut it. The conversion must happen per-frame, not at stroke-creation time.

**Warning signs:**
- Strokes wobble or jitter when panning at high zoom levels
- Thin lines appear to shift by 1-2 pixels when the camera moves
- Geometry looks sharp when zoomed out but breaks when zoomed far in

**Phase to address:** Foundation phase (camera system + coordinate model). This decision must be made before any stroke rendering is implemented — retrofitting it later requires touching every vertex upload path.

---

### Pitfall 2: Blocking the Main Thread with Touch Processing

**What goes wrong:**
Touch events arrive on the main thread. If stroke mesh construction, Catmull-Rom evaluation, or SQLite writes happen synchronously on the main thread during touch handling, the app misses coalesced touch samples. The result is notched, angular strokes that look nothing like what the user drew — especially visible with Apple Pencil at 240Hz.

**Why it happens:**
It feels natural to process the touch immediately in `touchesMoved`. At low touch frequencies this works. At 240Hz (Apple Pencil on iPad Pro), the system coalesces samples between render frames. If `touchesMoved` is slow, iOS drops samples before they can be coalesced — they're gone permanently.

**How to avoid:**
- Call `coalescedTouches(for:)` immediately at the top of `touchesMoved` and copy out all sample points before doing anything else — coalesced touches are not guaranteed to persist after the handler returns.
- Defer mesh triangulation and GPU buffer writes to the render callback (`draw(in:)` on `MTKDelegate`), not in the touch callback.
- Keep touch handlers to: collect points, append to a ring buffer. Keep render callbacks to: consume ring buffer, build mesh, encode commands.

**Warning signs:**
- Apple Pencil strokes look choppy compared to finger strokes
- Stroke appears to "skip" segments when drawing fast
- CPU profiler shows >2ms spikes in `touchesMoved`

**Phase to address:** Input handling phase (before stroke rendering is considered "done"). Validate with Instruments Time Profiler during fast Pencil drawing.

---

### Pitfall 3: Ignoring Predicted Touches (or Discarding Them Wrong)

**What goes wrong:**
Predicted touches are drawn ahead of the actual touch position to reduce perceived latency. The common mistake is either (a) not implementing them at all, leaving 1-2 frames of visible lag, or (b) appending predicted points to the committed stroke path — which causes the stroke to "stutter back" as predictions are corrected by real samples.

**Why it happens:**
The correction protocol is non-obvious. Predicted points must be tracked separately, rendered each frame, and fully discarded when the next real touch arrives. Developers who append predictions to the main path find their stroke data corrupted with ghost segments.

**How to avoid:**
Maintain two separate point arrays: `committedPoints` (append coalesced samples) and `predictedPoints` (replace entirely each frame with `predictedTouches(for:)`). In the render loop, build the stroke mesh from `committedPoints + predictedPoints` but only persist `committedPoints` to the data model. On `touchesEnded`, clear `predictedPoints`.

**Warning signs:**
- Strokes visibly snap backward after fast movement
- Stroke path has small bumps or reversal artifacts at the leading tip
- The stroke "tail" looks jerky compared to the leading end

**Phase to address:** Input handling phase, same phase as coalesced touches. These must be implemented together.

---

### Pitfall 4: Continuous MTKView Rendering at Full Frame Rate

**What goes wrong:**
`MTKView` defaults to continuous rendering (calls `draw(in:)` at `preferredFramesPerSecond` even when nothing has changed). A drawing app that renders continuously at 120fps while idle burns GPU continuously, heats the device, drains battery, and may be throttled by iOS thermal management — ironically causing frame drops during actual drawing.

**Why it happens:**
Game-oriented Metal tutorials default to continuous rendering. Drawing apps are not games: the canvas is static 99% of the time. Developers copy the game pattern without realizing the cost.

**How to avoid:**
Set `mtkView.isPaused = true` and `mtkView.enableSetNeedsDisplay = true`. Call `mtkView.setNeedsDisplay()` only when: a touch event arrives, a pan/zoom gesture is in progress, or a stroke is being actively committed. This gives on-demand rendering — GPU work only happens when the display needs to update.

**Warning signs:**
- Device gets warm during idle (no drawing)
- Instruments GPU profiler shows constant frame submission
- Battery benchmark shows high drain vs. comparable apps

**Phase to address:** Rendering foundation phase. Set `isPaused = true` from day one — changing it later requires auditing every state change path that should trigger a redraw.

---

### Pitfall 5: Miter Joint Blowout on Sharp Stroke Angles

**What goes wrong:**
Variable-width stroke rendering uses triangle strips connecting sequential cross-section quads. At sharp angles (nearly 180-degree direction reversals — common in fast handwriting), the miter join formula produces a point that extends to infinity. The rendered result is a huge spike artifact that can fill the entire screen.

**Why it happens:**
The standard miter join formula `length = strokeWidth / sin(halfAngle)` diverges as the angle approaches 0. For handwriting with quick direction changes, angles under 20 degrees are common. The developer tests with smooth curves and never encounters the edge case until users report it.

**How to avoid:**
Implement a miter limit (e.g., `miterLimit = 4.0`). When the computed miter extension exceeds `miterLimit * strokeWidth`, fall back to a bevel join (flat cut across the outer corner). This is the standard SVG/Canvas2D behavior and should be the default. Alternatively, use round joins at all vertices — more GPU vertices but zero artifacts.

**Warning signs:**
- Large triangular spikes appear at sharp turn points in strokes
- Artifacts only appear during fast, scribbly drawing — not smooth curves
- The spike size scales with zoom level

**Phase to address:** Stroke rendering phase. Build with miter limit from the start; do not plan to "fix it later" since it requires reworking the triangulation logic.

---

### Pitfall 6: Triple Buffering Without Semaphore — Unbounded Latency

**What goes wrong:**
Metal requires triple buffering (3 in-flight command buffers) to keep the GPU fed. Without a semaphore capping frames-in-flight, the CPU races ahead of the GPU, queuing 5-10 frames before the GPU processes frame 1. The visible symptom is that touch input feels "mushy" — strokes appear correct but lag behind the stylus by 100-200ms.

**Why it happens:**
The GPU/CPU sync pattern is not obvious. Developers see the GPU is "keeping up" in benchmarks (all frames render eventually) but don't realize the pipeline depth is causing input lag.

**How to avoid:**
Use the canonical `DispatchSemaphore(value: 3)` pattern: wait on the semaphore at the start of `draw(in:)`, signal it in the command buffer completion handler. Keep `maxFramesInFlight = 3` or lower (`2` gives better latency at the cost of slightly lower GPU utilization). Prioritize latency over throughput for drawing.

**Warning signs:**
- Strokes look correct but feel "behind" the stylus
- The gap between stylus tip and stroke start grows during fast movement
- Instruments shows large CPU-GPU pipeline depth

**Phase to address:** Rendering foundation phase. This is a structural pattern — must be built in from the initial Metal setup.

---

### Pitfall 7: SwiftUI State Leaking into the MTKView Render Loop

**What goes wrong:**
`UIViewRepresentable` wraps the `MTKView`, but SwiftUI can recreate the coordinator or call `updateUIView` during rendering. If toolbar state (selected tool, color) is stored in `@State` and read directly by the `MTKDelegate`, race conditions occur: the renderer may see partially-updated tool state mid-stroke, causing strokes that switch tools mid-draw.

**Why it happens:**
SwiftUI's reactive model and Metal's render loop operate on different cadences. SwiftUI views are structs that get copied frequently. Passing a SwiftUI view struct to the coordinator is a common mistake documented in Apple Developer Forums — the coordinator holds a stale copy.

**How to avoid:**
- Store shared mutable state (current tool, color, camera) in an `ObservableObject` (e.g., `CanvasViewModel`) and pass a reference to the coordinator, not a value copy.
- Use `@Published` properties + Combine subscriptions, or actor isolation, for any state accessed from both the SwiftUI toolbar and the Metal render path.
- Do not read SwiftUI `@State` from inside `MTKDelegate.draw(in:)`.

**Warning signs:**
- Tool switches sometimes take effect mid-stroke
- State appears correct in the toolbar but the renderer lags behind
- Thread sanitizer (TSan) reports data races on tool state access

**Phase to address:** Architecture phase (before toolbar and rendering are connected). Define the state ownership model before building both sides.

---

### Pitfall 8: R-tree Bounding Box Stored as Float32 — Precision Mismatch

**What goes wrong:**
SQLite R*Tree stores min/max values as 32-bit floats internally. If world coordinates are `Double` (as they should be), inserting them into the R-tree truncates precision. Viewport queries near extreme canvas positions return incorrect results — strokes that should be visible are culled, or strokes outside the viewport are loaded.

**Why it happens:**
The documentation for SQLite R*Tree does not prominently warn that coordinate values are stored as `Float32` regardless of input type. Developers insert `Double` values and trust the index without verifying precision.

**How to avoid:**
Use `rtree_i32` (integer R-tree) instead of `rtree`, and multiply world coordinates by a fixed scale factor (e.g., 1,000,000) to convert to integer space before insertion. This preserves sub-millimeter precision across the practical canvas range. Alternatively, accept the limitation by only using the R-tree for coarse culling and validate exact intersection in Swift code before rendering.

**Warning signs:**
- Strokes near canvas edges or far from origin occasionally disappear or flicker during viewport pan
- Spatial query results are inconsistent at high zoom or extreme pan positions

**Phase to address:** Persistence phase (when R-tree is first introduced). The schema decision is hard to migrate later.

---

## Technical Debt Patterns

| Shortcut | Immediate Benefit | Long-term Cost | When Acceptable |
|----------|-------------------|----------------|-----------------|
| Use `Float` for world coordinates throughout | Simpler code, no conversion layer | Precision artifacts at high zoom; full coordinate system rewrite required | Never |
| Continuous MTKView rendering | Simpler render loop | Battery drain, thermal throttling, App Store rejection for background battery use | Never for a shipping app |
| Synchronous SQLite writes on touch handler | Simpler code flow | Main thread stalls, dropped touch samples at 240Hz | Never — use async writes |
| Store all strokes in memory, skip R-tree | Simpler initial implementation | Performance collapses past ~500 strokes; full persistence rewrite required | MVP only if canvas scope is artificially bounded |
| Skip miter limit, use simple line joins | Faster initial implementation | Visible spike artifacts in real-world handwriting | Never — implement miter limit before first user test |
| Read SwiftUI `@State` directly in render loop | No coordinator boilerplate | Race conditions, undefined behavior, data corruption | Never |
| Single command buffer (no triple buffering) | Simpler synchronization | GPU starvation or unbounded input latency | Prototyping only |

---

## Integration Gotchas

| Integration | Common Mistake | Correct Approach |
|-------------|----------------|------------------|
| Apple Pencil + UIGestureRecognizer | Using gesture recognizer subclasses without implementing `gestureRecognizer(_:shouldReceive:)` delegate — touch type is inaccessible inside gesture callbacks | Implement the delegate; check `UITouch.type == .pencil` before the recognizer claims the touch |
| SwiftUI + UIViewRepresentable + MTKView | Passing the SwiftUI View struct to Coordinator (stale copies) | Pass an `ObservableObject` reference; never pass `self` from a SwiftUI struct |
| SQLite R-tree + Double coordinates | Inserting Double world coords directly into standard `rtree` table | Use `rtree_i32` with scaled integer coordinates, or accept Float32 range and validate in Swift |
| ProMotion (120Hz) + MTKView | Setting `preferredFramesPerSecond = 60` on a 120Hz display causes jitter (12ms-20ms uneven cadence) | Set `preferredFramesPerSecond = 120` on Pro models, or use `CADisplayLink` with the display's native max rate |
| Metal + UIKit (UIScribbleInteraction) | Scribble activates on any editable UITextView placed near the canvas, hijacking Pencil input | Add `UIScribbleInteractionDelegate` to any overlay text views; disable scribble when canvas is active |

---

## Performance Traps

| Trap | Symptoms | Prevention | When It Breaks |
|------|----------|------------|----------------|
| Rebuilding entire stroke mesh on every touch event | Frame rate drops during active drawing; CPU profiler shows mesh construction in touch handler | Incremental mesh append: only triangulate new segments, not the full stroke | ~20 points into a stroke |
| Uploading unbounded vertex buffers | Memory spikes, GPU stalls on large strokes | Pre-allocate fixed-size ring buffers per stroke; split long strokes into segments | ~1,000 points per stroke |
| Querying R-tree on every render frame | Frame time grows linearly with canvas size | Cache query results; only re-query on viewport change (pan/zoom ends) | ~200 strokes in viewport |
| Drawing all strokes regardless of zoom LOD | GPU overdraw at zoom-out; frame time spikes | Apply RDP simplification per stroke keyed to current zoom level; cache simplified versions | Zoom out with >50 strokes on screen |
| Loading all strokes from SQLite at app launch | Cold start time >3s on complex canvases | Load only the initial viewport bounding box via R-tree query on startup | >500 strokes total |
| Metal `nextDrawable()` called before encoding is ready | GPU pipeline stalls, frame drops | Acquire drawable as late as possible — immediately before `endEncoding` | Any frame rate above 60fps |

---

## UX Pitfalls

| Pitfall | User Impact | Better Approach |
|---------|-------------|-----------------|
| Touch-count disambiguation with no grace period | Two-finger pan accidentally starts when second finger lands slightly after first during a stroke | Add a short grace window (~80ms): if a second touch arrives while drawing, cancel the stroke and begin pan rather than continuing a 1-finger stroke into a nav gesture |
| No palm rejection strategy | User's palm triggers accidental strokes while writing with Pencil | When a Pencil touch is active, reject all `UITouch.type == .direct` touches; re-enable finger drawing only after Pencil lifts |
| Zoom feels "snappy" rather than smooth because viewport doesn't interpolate | Pan/zoom feels mechanical compared to native apps | Use `CADisplayLink`-driven lerp to interpolate the camera to target position during pinch release |
| Canvas "pops" to new position when switching between drawing and navigating | Jarring visual discontinuity | Ensure camera state is fully committed before the first touch sample of a new gesture is applied |
| Status bar reappears on device rotation | Canvas fullscreen experience broken | Set `prefersStatusBarHidden` override at both view controller and scene level; test on rotation |
| Home indicator visible during drawing | Bottom of canvas obscured | Set `prefersHomeIndicatorAutoHidden = true`; home indicator fades after inactivity |

---

## "Looks Done But Isn't" Checklist

- [ ] **Coalesced touches:** The stroke demo works in testing because test strokes are slow. Verify that `coalescedTouches(for:)` is called and all intermediate samples are consumed — not just the primary `UITouch.location`.
- [ ] **Predicted touches:** Stroke looks smooth in testing but predictions were never implemented. Verify predicted points are rendered ahead of committed path and cleared on next real sample.
- [ ] **Miter limit:** Simple arcs in demos never trigger the bug. Verify by drawing rapid back-and-forth scribbles — spikes must not appear at reversal points.
- [ ] **Double-to-Float conversion:** Works at origin and 1x zoom. Verify strokes render correctly at 10,000x zoom after panning 1,000,000 world units from origin.
- [ ] **On-demand rendering:** `isPaused` is set but something calls `setNeedsDisplay` in a loop. Verify Instruments GPU trace shows zero draw calls when the app is idle for 5 seconds.
- [ ] **R-tree query correctness:** All strokes visible in viewport. Verify by drawing at extreme canvas positions (±1M world units) and zooming back — strokes must not disappear.
- [ ] **ProMotion frame cadence:** App looks smooth at 60fps in testing. Verify on actual iPad Pro — check Instruments for uneven frame times (12ms/20ms pattern is the failure mode).
- [ ] **Eraser blend mode:** Eraser visually appears to work. Verify that erased areas are actually transparent, not white — especially when viewing strokes over a non-white background.
- [ ] **SQLite persistence across app relaunch:** Strokes survive `Command+R` in Simulator. Verify on device with a full device restart, not just app relaunch.
- [ ] **Memory under long sessions:** No crash after 1 hour of drawing. Verify via Xcode memory graph that tile LRU cache is evicting and Metal buffers are not leaking per stroke.

---

## Recovery Strategies

| Pitfall | Recovery Cost | Recovery Steps |
|---------|---------------|----------------|
| Float world coordinates discovered post-launch | HIGH | Add Double coordinate layer; create coordinate migration path for existing SQLite stroke data; re-test all zoom levels |
| Continuous rendering in production app | LOW | Add `isPaused = true`, audit all paths that need `setNeedsDisplay`, submit App Store update |
| Main-thread SQLite writes causing drops | MEDIUM | Move writes to serial background queue; add thread assertion checks to catch regressions |
| R-tree float precision bugs discovered post-launch | MEDIUM | Migrate schema to `rtree_i32`; write one-time migration that re-inserts all stroke bounding boxes as scaled integers |
| No miter limit in production | LOW-MEDIUM | Patch triangulation function with miter limit check; existing stroke data is unaffected (re-renders on load) |
| SwiftUI/Metal race condition discovered in testing | MEDIUM | Refactor shared state into `ObservableObject`; add TSan run to CI |

---

## Pitfall-to-Phase Mapping

| Pitfall | Prevention Phase | Verification |
|---------|------------------|--------------|
| Double/Float coordinate precision | Foundation (camera + coordinate model) | Render strokes at zoom 10,000x after 1M world unit pan; no jitter |
| Main thread touch blocking | Input handling phase | Instruments Time Profiler: `touchesMoved` < 1ms at 240Hz input |
| Predicted touch discard protocol | Input handling phase | Fast scribble shows no backward snapping artifacts |
| Continuous rendering / battery drain | Rendering foundation | Instruments GPU: zero draw calls during 5s idle |
| Miter blowout | Stroke rendering phase | Rapid back-and-forth scribble: no spike artifacts at reversal points |
| Triple buffering / semaphore | Rendering foundation | Instruments: frames-in-flight never exceeds 3; no unbounded queue depth |
| SwiftUI state race | Architecture phase (before toolbar-renderer connection) | TSan enabled: zero data race reports during tool switching mid-stroke |
| R-tree Float32 precision | Persistence phase (schema design) | Spatial queries correct at ±1,000,000 world unit canvas extent |
| ProMotion jitter | Rendering foundation | Instruments Core Animation: frame times uniform (no 12ms/20ms alternation) |
| Palm rejection during Pencil use | Input handling phase | Intentional palm-on-screen during Pencil drawing: zero accidental strokes |

---

## Sources

- [Apple Developer Forums: Drawing app using Metal slows down](https://developer.apple.com/forums/thread/667466)
- [Apple Developer Forums: Touch latency triple buffering](https://developer.apple.com/forums/thread/16072)
- [Apple Developer Documentation: Minimizing latency with predicted touches](https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/handling_touches_in_your_view/minimizing_latency_with_predicted_touches)
- [Apple Developer Documentation: Getting high-fidelity input with coalesced touches](https://developer.apple.com/documentation/uikit/touches_presses_and_gestures/handling_touches_in_your_view/getting_high-fidelity_input_with_coalesced_touches)
- [Apple Metal Best Practices Guide: Triple Buffering](https://developer.apple.com/library/archive/documentation/3DDrawing/Conceptual/MTLBestPracticesGuide/TripleBuffering.html)
- [Apple Metal Best Practices Guide: Frame Rate](https://developer.apple.com/library/archive/documentation/3DDrawing/Conceptual/MTLBestPracticesGuide/FrameRate.html)
- [Apple Developer Documentation: Synchronizing CPU and GPU work](https://developer.apple.com/documentation/metal/resource_synchronization/synchronizing_cpu_and_gpu_work)
- [Apple Developer Forums: MTKView isPaused and enableSetNeedsDisplay](https://developer.apple.com/forums/thread/105252)
- [Apple Developer Forums: State loops in UIViewRepresentable](https://developer.apple.com/forums/thread/672430)
- [Matt DesLauriers: Drawing Lines is Hard (triangle strip mesh pitfalls)](https://mattdesl.svbtle.com/drawing-lines-is-hard)
- [Godot Engine: Emulating Double Precision on the GPU](https://godotengine.org/article/emulating-double-precision-gpu-render-large-worlds/)
- [SQLite R*Tree Module documentation](https://www.sqlite.org/rtree.html)
- [Casual Programmer: iPad Dev Notes on Touch, Mouse, and Pencil](https://casualprogrammer.com/blog/2024/02-13-ipad_dev_notes_touch.html)
- [Apple Developer Forums: ProMotion MTKView stutter](https://developer.apple.com/forums/thread/733033)
- [Russ Bishop: UITouchType.Stylus](http://www.russbishop.net/uitouchtypestylus)

---
*Pitfalls research for: Metal-based iPad infinite canvas drawing app*
*Researched: 2026-03-15*
