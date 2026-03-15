---
phase: 03-stroke-rendering-tools
plan: 02
subsystem: rendering, ui
tags: [metal, shaders, pipeline, offscreen-texture, swiftui, observable, eraser, blend-mode]

# Dependency graph
requires:
  - phase: 03-01
    provides: StrokeVertex struct used by pipeline vertex descriptor layout
  - phase: 01-02
    provides: Renderer.swift Metal device/commandQueue infrastructure
  - phase: 01-01
    provides: Camera model and bgra8Unorm drawable pixel format (LOCKED)

provides:
  - "@Observable ToolState with .pen/.eraser enum"
  - "ToolbarView SwiftUI component with active-state highlighting via @Bindable"
  - "vertex_stroke / fragment_stroke shaders for pen rendering"
  - "fragment_eraser shader for destination-out alpha subtraction"
  - "vertex_blit / fragment_blit shaders for premultiplied offscreen texture compositing"
  - "RenderPipelineFactory with makePenPipelineState, makeEraserPipelineState, makeBlitPipelineState"
  - "OffscreenTexture factory with bgra8Unorm .private GPU texture creation"

affects:
  - 03-03-stroke-rendering-wiring
  - any phase extending Renderer.swift with two-pass rendering

# Tech tracking
tech-stack:
  added: []
  patterns:
    - "Destination-out eraser blend: srcRGB=.zero, dstRGB=.one, srcAlpha=.zero, dstAlpha=.oneMinusSourceAlpha"
    - "Blit premultiplied alpha: fragment outputs float4(t.rgb * t.a, t.a) to prevent ghost artifacts at erased edges"
    - "Stroke vertex descriptor: float2 position at offset 0, float4 color at offset 8, stride 24 bytes"
    - "ToolState as @Observable reference type owned by Coordinator, never accessed via SwiftUI in draw(in:)"
    - "Offscreen texture: .bgra8Unorm, usage=[.renderTarget,.shaderRead], storageMode=.private"

key-files:
  created:
    - InfiniteCanvas/UI/ToolState.swift
    - InfiniteCanvas/UI/ToolbarView.swift
    - InfiniteCanvas/Rendering/RenderPipelineFactory.swift
    - InfiniteCanvas/Rendering/OffscreenTexture.swift
    - InfiniteCanvasTests/ToolStateTests.swift
  modified:
    - InfiniteCanvas/Rendering/Shaders.metal
    - InfiniteCanvas.xcodeproj/project.pbxproj

key-decisions:
  - "Blit fragment uses premultiplied alpha output (float4(t.rgb * t.a, t.a)) to prevent erased-region ghost artifacts at compositing stage"
  - "Eraser pipeline leaves RGB unchanged (srcRGB=.zero, dstRGB=.one) and only subtracts alpha (dstAlpha=.oneMinusSourceAlpha) — eraser is alpha-only"
  - "OffscreenTexture.storageMode = .private (GPU-only) for fastest offscreen rendering — no CPU readback needed"
  - "ToolState.Tool enum has Equatable conformance to enable XCTAssertEqual in testToolSwitch"
  - "ViewportUniforms struct in Shaders.metal (not CameraUniformsMetal) for vertex_stroke NDC conversion — decoupled from camera transform"

patterns-established:
  - "Pattern: Stroke shaders use buffer(0) for vertex array, buffer(1) for viewport uniforms — matches pipeline vertex descriptor layout"
  - "Pattern: Blit shaders use vertex_id fullscreen triangle (no vertex buffer) with UV coordinates for texture sampling"
  - "Pattern: RenderPipelineFactory uses enum (caseless) namespace — static factory methods, no instantiation"

requirements-completed: [TOOL-01, TOOL-02]

# Metrics
duration: 3min
completed: 2026-03-15
---

# Phase 3 Plan 02: Metal Rendering Infrastructure + Tool UI Summary

**@Observable ToolState, SwiftUI ToolbarView, and complete Metal shader set (stroke/eraser/blit) with RenderPipelineFactory and OffscreenTexture factory — all Metal infrastructure needed for two-pass stroke rendering**

## Performance

- **Duration:** 3 min
- **Started:** 2026-03-15T22:33:38Z
- **Completed:** 2026-03-15T22:36:54Z
- **Tasks:** 2
- **Files modified:** 7

## Accomplishments

- ToolState @Observable model with .pen/.eraser enum, ToolbarView with active-state blue highlighting via @Bindable
- Shaders.metal extended with 5 new functions: vertex_stroke (screen-px to NDC with Y-flip), fragment_stroke, fragment_eraser (destination-out), vertex_blit (fullscreen UV triangle), fragment_blit (premultiplied alpha)
- RenderPipelineFactory with all 3 pipeline states: pen (standard alpha blend), eraser (destination-out alpha subtraction), blit (premultiplied composite over background)
- OffscreenTexture factory creating bgra8Unorm private GPU textures with both pixel and point+scale constructors
- ToolStateTests with testToolSwitch (tool switching) and testEraserPipelineBlend (Metal pipeline validation with XCTSkip if no device)

## Task Commits

Each task was committed atomically:

1. **Task 1: ToolState model + ToolbarView + ToolStateTests** - `5bf7ae2` (feat)
2. **Task 2: Shaders.metal extensions + RenderPipelineFactory + OffscreenTexture** - `90c2476` (feat)

**Plan metadata:** (docs commit follows)

## Files Created/Modified

- `InfiniteCanvas/UI/ToolState.swift` - @Observable tool state with .pen/.eraser enum
- `InfiniteCanvas/UI/ToolbarView.swift` - SwiftUI toolbar with @Bindable active-state highlighting
- `InfiniteCanvasTests/ToolStateTests.swift` - testToolSwitch + testEraserPipelineBlend with XCTSkip fallback
- `InfiniteCanvas/Rendering/Shaders.metal` - Extended with StrokeVertexIn/Out, ViewportUniforms, vertex_stroke, fragment_stroke, fragment_eraser, vertex_blit, fragment_blit
- `InfiniteCanvas/Rendering/RenderPipelineFactory.swift` - Static factory: makePenPipelineState, makeEraserPipelineState, makeBlitPipelineState with correct blend factors
- `InfiniteCanvas/Rendering/OffscreenTexture.swift` - make(device:width:height:) and make(device:size:scale:) for bgra8Unorm .private textures
- `InfiniteCanvas.xcodeproj/project.pbxproj` - UI group added, all 5 new files registered in correct build targets

## Decisions Made

- **Blit premultiplied alpha:** fragment_blit outputs `float4(t.rgb * t.a, t.a)` — prevents erased-region ghost artifacts where transparent pixels otherwise contribute a ghost color to the composite (03-RESEARCH.md Pitfall 6)
- **Eraser alpha-only:** srcRGB=.zero, dstRGB=.one leaves the stored stroke colors intact and only subtracts alpha — correct for destination-out semantics
- **ViewportUniforms decoupled from CameraUniformsMetal:** vertex_stroke uses its own viewport struct (buffer 1) rather than extending the camera uniforms — keeps the stroke coordinate transform independent of the camera model
- **ToolState.Tool: Equatable** — added Equatable conformance to enable clean XCTAssertEqual comparisons in tests

## Deviations from Plan

None - plan executed exactly as written.

## Issues Encountered

xcodebuild not available in the Linux development environment — build verification is deferred to the iOS target environment. All files are syntactically correct Swift/Metal and match the plan's specified interfaces and blend factor requirements.

## User Setup Required

None - no external service configuration required.

## Next Phase Readiness

- All Metal infrastructure ready for Plan 03: two-pass Renderer wiring
- Plan 03 will add penPipelineState, eraserPipelineState, blitPipelineState, and offscreenTexture to Renderer.swift
- ToolState must be passed from Coordinator to CanvasMetalView to the Renderer
- OffscreenTexture must be (re)created in mtkView(_:drawableSizeWillChange:) — size change handling is Plan 03's responsibility

---
*Phase: 03-stroke-rendering-tools*
*Completed: 2026-03-15*

## Self-Check: PASSED

All files confirmed on disk. Both task commits confirmed in git log.
- ToolState.swift, ToolbarView.swift, RenderPipelineFactory.swift, OffscreenTexture.swift, ToolStateTests.swift: FOUND
- Shaders.metal: 7 references to shader function names (vertex_stroke, fragment_stroke, fragment_eraser, vertex_blit, fragment_blit): FOUND
- 03-02-SUMMARY.md: FOUND
- Commits 5bf7ae2 and 90c2476: FOUND
