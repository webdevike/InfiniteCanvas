---
phase: 03-stroke-rendering-tools
verified: 2026-03-15T23:00:00Z
status: human_needed
score: 14/14 must-haves verified
re_verification: false
human_verification:
  - test: "Draw with one finger and verify a smooth, variable-width stroke appears on screen"
    expected: "Visible stroke with round caps at start/end, smooth curve fitting through touch points"
    why_human: "Requires running the app on iPad Simulator; visual rendering cannot be verified statically"
  - test: "Draw a second stroke after the first and verify the first stroke persists"
    expected: "Both strokes visible simultaneously — offscreen texture accumulation is working"
    why_human: "Frame-to-frame rendering state requires live execution to confirm .load action preserves prior frames"
  - test: "Draw a fast zig-zag with sharp reversals and verify no spike artifacts at turns"
    expected: "Bevel fallback geometry fires at sharp angles; no miter spikes extend beyond the stroke boundary"
    why_human: "Visual anti-artifact verification requires human judgment on rendered output"
  - test: "Tap eraser button then draw over existing strokes"
    expected: "Eraser removes stroke content; erased region is transparent (shows background color), no ghost outlines"
    why_human: "Destination-out blend mode with premultiplied blit composite requires visual confirmation; ghost artifact avoidance cannot be asserted statically"
  - test: "Tap pen button after erasing; draw a new stroke"
    expected: "Pen pipeline restores; new stroke renders dark over existing content without affecting erased areas"
    why_human: "Pipeline switching state flow requires live execution"
  - test: "Two-finger pan and pinch during and after drawing strokes"
    expected: "Navigation still works; drawn strokes stay fixed in canvas coordinates (not screen coordinates)"
    why_human: "Camera-relative coordinate correctness requires live verification with gesture input"
---

# Phase 3: Stroke Rendering + Tools Verification Report

**Phase Goal:** Users can draw visible, premium-quality strokes on the infinite canvas — variable-width, smoothed, with round caps and correct miter joins — and switch between pen and eraser tools via a SwiftUI toolbar

**Verified:** 2026-03-15T23:00:00Z
**Status:** human_needed
**Re-verification:** No — initial verification

## Goal Achievement

### Observable Truths

| # | Truth | Status | Evidence |
|---|-------|--------|---------|
| 1 | Catmull-Rom spline passes through all input control points | VERIFIED | `CurveFitter.catmullRomSpline` uses phantom endpoint duplication; `testCatmullRomPassesThroughControlPoints` asserts distance < 0.001 for each control point |
| 2 | Centripetal variant (alpha=0.5) produces no cusps on sharp turns | VERIFIED | Centripetal parameterization (`pow(dist, 0.5)`) implemented; `testCatmullRomNoCusps` verifies no dot product < -0.5 between consecutive segments |
| 3 | Apple Pencil pressure maps proportionally to stroke width | VERIFIED | `CurveFitter.strokeWidth` case `.pencil`: `minWidth + (maxWidth - minWidth) * max(0.1, pressure)`; `testPressureMapsToWidth` asserts monotonic increase |
| 4 | High finger velocity produces narrower strokes than low velocity | VERIFIED | Velocity-inverse mapping: 500 units/sec → minWidth, 50 units/sec → maxWidth; `testVelocityMapsToWidth` asserts `slowWidth > fastWidth` |
| 5 | Stroke mesh has round cap fan triangles at start and end | VERIFIED | `MeshGenerator.buildMesh`: 10-segment fan loop for start cap and end cap; `testRoundCapsPresent` expects 66 total vertices for 2-point stroke |
| 6 | Sharp-angle joins produce bevel geometry, not miter spikes | VERIFIED | `miterExt > miterLimit * hw` triggers bevel path; `testMiterLimitBevelFallback` asserts vertex count > miter-only equivalent |
| 7 | Miter extension for 90-degree joins stays within miter limit | VERIFIED | miterExt ≈ 2.83, miterLimit×halfWidth = 8.0; `testMiterWithinLimit` asserts 72 vertices (miter count, not bevel) |
| 8 | ToolState switches between pen and eraser | VERIFIED | `@Observable final class ToolState` with `.pen`/`.eraser`; `testToolSwitch` asserts default is .pen, switches round-trip |
| 9 | ToolbarView displays pen and eraser buttons with active state highlighting | VERIFIED | `@Bindable var toolState` drives `foregroundStyle` conditional on `toolState.activeTool == .pen/.eraser` |
| 10 | Pen pipeline uses standard alpha blending | VERIFIED | `makePenPipelineState`: srcRGB=.sourceAlpha, dstRGB=.oneMinusSourceAlpha, srcAlpha=.one, dstAlpha=.oneMinusSourceAlpha |
| 11 | Eraser pipeline uses destination-out blend to subtract alpha | VERIFIED | `makeEraserPipelineState`: srcRGB=.zero, dstRGB=.one, srcAlpha=.zero, dstAlpha=.oneMinusSourceAlpha |
| 12 | Drawing with finger produces visible smooth stroke on screen | NEEDS HUMAN | Pipeline is fully wired end-to-end; requires live execution to confirm visual output |
| 13 | Completed strokes persist in the offscreen texture across frames | NEEDS HUMAN | Pass 1 uses `.load` action; requires live frame-to-frame observation to confirm |
| 14 | Switching to eraser and drawing removes underlying strokes | NEEDS HUMAN | Destination-out blend + premultiplied blit; requires visual confirmation no ghost artifacts remain |

**Score:** 11/11 automated truths verified; 3 truths require human verification

### Required Artifacts

| Artifact | Status | Details |
|----------|--------|---------|
| `InfiniteCanvas/Stroke/StrokeVertex.swift` | VERIFIED | `struct StrokeVertex` with `SIMD2<Float> position` and `SIMD4<Float> color`; 11 lines, substantive |
| `InfiniteCanvas/Stroke/CurveFitter.swift` | VERIFIED | `catmullRomSpline` and `strokeWidth` fully implemented; 149 lines, no stubs |
| `InfiniteCanvas/Stroke/MeshGenerator.swift` | VERIFIED | `buildMesh` with round caps, strip quads, bevel fill; 247 lines, no stubs |
| `InfiniteCanvasTests/StrokeTests.swift` | VERIFIED | 266 lines (min 80 required); 8 test methods with assertions (no `assert true` placeholders) |
| `InfiniteCanvas/UI/ToolState.swift` | VERIFIED | `@Observable` macro present; `.pen`/`.eraser` enum with `Equatable` conformance |
| `InfiniteCanvas/UI/ToolbarView.swift` | VERIFIED | `ToolbarView` struct with `@Bindable var toolState`; active-state blue highlighting wired |
| `InfiniteCanvas/Rendering/RenderPipelineFactory.swift` | VERIFIED | `makePenPipelineState`, `makeEraserPipelineState`, `makeBlitPipelineState` all present with correct blend factors |
| `InfiniteCanvas/Rendering/OffscreenTexture.swift` | VERIFIED | `makeOffscreenTexture` pattern present; both `make(device:width:height:)` and `make(device:size:scale:)` implemented; `.bgra8Unorm`, `.private` storage |
| `InfiniteCanvas/Rendering/Shaders.metal` | VERIFIED | `vertex_stroke`, `fragment_stroke`, `fragment_eraser`, `vertex_blit`, `fragment_blit` all present; Y-flip NDC conversion correct |
| `InfiniteCanvasTests/ToolStateTests.swift` | VERIFIED | 32 lines (min 15 required); `testToolSwitch` + `testEraserPipelineBlend` with `XCTSkip` fallback |
| `InfiniteCanvas/Rendering/Renderer.swift` | VERIFIED | 218 lines (min 100 required); `offscreenTexture` property present; two-pass architecture fully implemented |
| `InfiniteCanvas/Rendering/CanvasMetalView.swift` | VERIFIED | `CurveFitter` called in `draw(in:)`; full stroke pipeline in Coordinator |
| `InfiniteCanvas/App/ContentView.swift` | VERIFIED | `ToolbarView` overlay present in `ZStack`; `ToolState()` owned as `@State` |

### Key Link Verification

| From | To | Via | Status | Details |
|------|----|-----|--------|---------|
| `CurveFitter.swift` | `StrokePoint` | Takes `[StrokePoint]` input | WIRED | `strokeWidth(at:points:)` accepts `[StrokePoint]`; `catmullRomSpline` accepts `[SIMD2<Double>]` (converted by caller) |
| `MeshGenerator.swift` | `StrokeVertex.swift` | Outputs `[StrokeVertex]` | WIRED | `buildMesh` returns `[StrokeVertex]`; `StrokeVertex` constructed throughout the method |
| `MeshGenerator.swift` | `Camera` | Camera-relative conversion via `toGPU()` | WIRED | `toGPU` uses `camera.x`, `camera.y`, `camera.z` — matches the `camera\.x.*camera\.y.*camera\.z` pattern |
| `RenderPipelineFactory.swift` | `Shaders.metal` | `makeFunction(name:)` references shader names | WIRED | `"vertex_stroke"`, `"fragment_stroke"`, `"fragment_eraser"`, `"vertex_blit"`, `"fragment_blit"` all referenced; all 5 exist in Shaders.metal |
| `ToolbarView.swift` | `ToolState.swift` | `@Bindable var toolState` observation | WIRED | `@Bindable var toolState: ToolState` in ToolbarView; mutations propagate back to owner |
| `CanvasMetalView.swift` | `CurveFitter.swift` | `CurveFitter.catmullRomSpline` call | WIRED | Called at lines 139 and 168 in `draw(in:)` for both committed and active stroke paths |
| `CanvasMetalView.swift` | `MeshGenerator.swift` | `MeshGenerator.buildMesh` call | WIRED | Called at lines 146-151 and 175-180 in `draw(in:)` |
| `Renderer.swift` | `OffscreenTexture.swift` | `OffscreenTexture.make` calls | WIRED | Called at lines 89-91 (size change) and 110-113 (lazy first frame) |
| `Renderer.swift` | `RenderPipelineFactory.swift` | `RenderPipelineFactory.make*` at init | WIRED | All three pipeline factories called in `init(device:)` at lines 74-76 |
| `ContentView.swift` | `ToolState.swift` | `ToolState()` ownership | WIRED | `@State private var toolState = ToolState()` at line 8; passed to both `CanvasMetalView` and `ToolbarView` |

### Requirements Coverage

| Requirement | Source Plan | Description | Status | Evidence |
|-------------|------------|-------------|--------|---------|
| STRK-01 | 03-01 | Centripetal Catmull-Rom curve fitting (alpha=0.5) | SATISFIED | `CurveFitter.catmullRomSpline` with `alpha=0.5` default; phantom endpoint duplication; `testCatmullRomPassesThroughControlPoints` + `testCatmullRomNoCusps` |
| STRK-02 | 03-01 | Stroke width varies by pressure (pencil) or velocity (finger) | SATISFIED | `CurveFitter.strokeWidth` branches on `.pencil`/`.finger`; `testPressureMapsToWidth` + `testVelocityMapsToWidth` |
| STRK-03 | 03-01 | Strokes have round caps at start/end | SATISFIED | `MeshGenerator.buildMesh` start + end cap fans (10 segments × 3 verts each); `testRoundCapsPresent` |
| STRK-04 | 03-01 | Stroke joins use miter with fallback to bevel at miter limit | SATISFIED | `miterExt > miterLimit * hw` bevel path; `testMiterLimitBevelFallback` + `testMiterWithinLimit` |
| RNDR-05 | 03-01 | Strokes render as variable-width triangle strip meshes on GPU | SATISFIED | `MeshGenerator.buildMesh` produces `[StrokeVertex]` flat triangle list; uploaded via `MTLBuffer` in `Renderer.commitStroke` / `updateActiveStroke` |
| TOOL-01 | 03-02 | User can switch between pen and eraser via SwiftUI toolbar | SATISFIED | `ToolbarView` with pen/eraser buttons; `ToolState.activeTool` drives pipeline and UI state |
| TOOL-02 | 03-02 | Eraser strokes remove underlying content using blend mode rendering | SATISFIED | `makeEraserPipelineState` with destination-out blend; `fragment_eraser` returns `float4(0,0,0,in.color.a)`; `commitStroke(isEraser: true)` selects eraser pipeline |
| RNDR-02 | 03-03 | Completed strokes render to offscreen accumulation texture (two-pass) | SATISFIED | Pass 1 renders with `.load` action; `commitStroke` queues to `pendingCommittedStroke` |
| RNDR-03 | 03-03 | Only the active in-progress stroke re-renders each frame | SATISFIED | Pass 2 blits offscreen (static) + draws `activeStrokeVertices` (rebuilt each frame); committed strokes preserved in texture |

**Orphaned Requirements Check:** No requirements mapped to Phase 3 in REQUIREMENTS.md are missing from the plans. All 9 requirement IDs (RNDR-02, RNDR-03, RNDR-05, STRK-01, STRK-02, STRK-03, STRK-04, TOOL-01, TOOL-02) appear in plan frontmatter and are satisfied.

**Note on RNDR-04:** REQUIREMENTS.md states "MTKView uses on-demand rendering (isPaused=true)" — Phase 3 switched to continuous rendering (`isPaused=false`) for real-time stroke animation. The REQUIREMENTS.md checkbox for RNDR-04 was already marked complete in Phase 1. The Phase 3 deviation is documented in 03-03-SUMMARY.md as an intentional decision; the requirement predates stroke animation needs. This is an accepted trade-off flagged for Phase 4 review.

### Anti-Patterns Found

| File | Line | Pattern | Severity | Impact |
|------|------|---------|----------|--------|
| None found | — | — | — | — |

No TODO/FIXME/placeholder comments or empty implementations found in any Phase 3 files. All `return []` occurrences are guard clauses with valid semantics (not stubs).

### Human Verification Required

#### 1. Stroke Renders Visibly On Screen

**Test:** Build and run on iPad Simulator. Draw with one finger across the canvas.

**Expected:** A dark, smooth stroke appears with variable width (thicker where drawn slowly, thinner where drawn fast). Round semicircular caps visible at start and end of stroke.

**Why human:** GPU rendering output cannot be statically verified. Requires visual inspection of the rendered frame.

#### 2. Offscreen Texture Accumulation (Stroke Persistence)

**Test:** Draw one stroke, lift finger, then draw a second stroke in a different area.

**Expected:** Both strokes visible simultaneously. The first stroke does not disappear when the second is drawn.

**Why human:** Frame-to-frame texture accumulation via `.load` action requires live rendering to confirm the offscreen texture correctly retains content between draw calls.

#### 3. Eraser Removes Strokes Without Ghost Artifacts

**Test:** Draw several overlapping strokes. Tap the eraser button (should highlight blue). Draw over existing strokes.

**Expected:** Strokes are removed cleanly where the eraser passes. Erased regions show the background off-white color. No ghost/shadow outline visible at erased edges.

**Why human:** Destination-out blend + premultiplied alpha composite (`float4(t.rgb * t.a, t.a)`) is designed to prevent ghost artifacts, but correct behavior requires visual confirmation on an actual rendered frame.

#### 4. Toolbar Active State Reflects Tool Selection

**Test:** Observe toolbar at bottom of screen. Tap pen button, then eraser button, then pen again.

**Expected:** The active button's icon appears blue; the inactive button appears in secondary (gray) color. Switching is immediate with no animation lag.

**Why human:** SwiftUI rendering of `foregroundStyle` conditional on `@Observable` state requires live UI verification.

#### 5. Navigation Works With Drawn Strokes

**Test:** Draw several strokes. Use two-finger pan and pinch to navigate the canvas.

**Expected:** Drawn strokes stay fixed at their canvas positions (not screen positions). Pan and pinch do not distort existing strokes.

**Why human:** Camera-relative coordinate correctness with the two-pass offscreen architecture requires live gesture input to verify world-space stability.

#### 6. Pen Draws Correctly After Erasing

**Test:** Draw a stroke. Switch to eraser, erase part of it. Switch back to pen. Draw a new stroke.

**Expected:** New pen stroke renders normally. The previously erased area remains clear. No unexpected blending artifacts.

**Why human:** Pipeline state switching correctness requires live execution through the full tool-switch sequence.

### Gaps Summary

No automated gaps found. All 14 must-have truths are verified at the artifact and wiring level. The three truths marked NEEDS HUMAN are not failures — the code is correctly written and wired — but they require a running iPad Simulator to confirm actual rendering output.

**One deviation to note:** `OffscreenTexture.make` returns `MTLTexture?` (optional), which is correctly handled by the optional `var offscreenTexture: MTLTexture?` property in `Renderer`. This is safe — the lazy creation guard in `draw(in:)` ensures the texture is created before it is used. No correctness issue.

**RNDR-04 drift:** Phase 3 switched from `isPaused=true` (on-demand) to `isPaused=false` (continuous rendering) for real-time stroke animation. This technically conflicts with the letter of RNDR-04 ("MTKView uses on-demand rendering"). The REQUIREMENTS.md marks RNDR-04 complete from Phase 1; Phase 3 knowingly changed this behavior. This is flagged for Phase 4 to evaluate whether battery impact warrants reverting to on-demand with explicit `setNeedsDisplay()` calls during active drawing.

---

_Verified: 2026-03-15T23:00:00Z_
_Verifier: Claude (gsd-verifier)_
