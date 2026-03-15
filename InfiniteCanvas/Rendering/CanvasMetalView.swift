import SwiftUI
import MetalKit

/// UIViewRepresentable bridging SwiftUI to CanvasTouchView (MTKView subclass)
/// with gesture recognizers and input handling.
///
/// The Coordinator owns the Camera directly (NOT via SwiftUI @Binding) to avoid
/// SwiftUI state churn on the hot gesture path (research pitfall #4).
struct CanvasMetalView: UIViewRepresentable {

    /// Tool selection state — drives pen vs eraser pipeline selection.
    let toolState: ToolState

    func makeCoordinator() -> Coordinator {
        Coordinator(toolState: toolState)
    }

    func makeUIView(context: Context) -> CanvasTouchView {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is not supported on this device")
        }

        let canvasTouchView = CanvasTouchView(frame: .zero, device: device)

        // LOCKED: on-demand rendering
        canvasTouchView.isPaused = false          // continuous rendering for stroke animation
        canvasTouchView.enableSetNeedsDisplay = false

        // LOCKED: pixel format
        canvasTouchView.colorPixelFormat = .bgra8Unorm

        // LOCKED: off-white clear color
        canvasTouchView.clearColor = MTLClearColor(red: 0.98, green: 0.98, blue: 0.97, alpha: 1.0)

        // CRITICAL: enable multi-touch delivery to touches* methods
        // UIView defaults to false which blocks multi-touch events entirely.
        canvasTouchView.isMultipleTouchEnabled = true

        // Set up renderer and delegate
        let coordinator = context.coordinator
        do {
            let renderer = try Renderer(device: device)
            coordinator.renderer = renderer
        } catch {
            fatalError("Failed to create Renderer: \(error)")
        }
        coordinator.mtkView = canvasTouchView
        canvasTouchView.delegate = coordinator

        // Wire InputHandler: sync camera and attach to view
        coordinator.inputHandler.camera = coordinator.camera
        canvasTouchView.inputHandler = coordinator.inputHandler

        // LOCKED: Pan gesture — two-finger, direct touch only (Pencil draws in Phase 2)
        let panGesture = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePan(_:)))
        panGesture.minimumNumberOfTouches = 2
        panGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        panGesture.delegate = coordinator
        canvasTouchView.addGestureRecognizer(panGesture)

        // LOCKED: Pinch gesture — direct touch only
        let pinchGesture = UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinchGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pinchGesture.delegate = coordinator
        canvasTouchView.addGestureRecognizer(pinchGesture)

        return canvasTouchView
    }

    func updateUIView(_ uiView: CanvasTouchView, context: Context) {
        // Only trigger re-render if explicitly needed.
        // Camera mutations happen directly in the Coordinator via gestures,
        // so we avoid spurious renders from SwiftUI state changes.
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, MTKViewDelegate, UIGestureRecognizerDelegate {

        /// Camera owned directly by Coordinator — NOT via SwiftUI @Binding for hot path performance.
        var camera: Camera = Camera(x: 0, y: 0, z: 1.0)

        /// The Metal renderer.
        var renderer: Renderer!

        /// The input handler for touch-to-stroke conversion.
        let inputHandler = InputHandler(camera: Camera(x: 0, y: 0, z: 1.0))

        /// Tool selection state for pen/eraser pipeline selection.
        let toolState: ToolState

        /// Weak reference to the CanvasTouchView for triggering on-demand renders.
        weak var mtkView: CanvasTouchView?

        init(toolState: ToolState) {
            self.toolState = toolState
        }

        // MARK: - Gesture Handlers

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let delta = gesture.translation(in: view)
            camera = camera.applyPan(dx: Double(delta.x), dy: Double(delta.y))
            gesture.setTranslation(.zero, in: view) // Incremental deltas
            renderer.camera = camera
            // Keep InputHandler camera in sync for accurate coordinate conversion
            inputHandler.camera = camera
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view else { return }
            let pinchCenter = gesture.location(in: view)
            camera = camera.applyZoom(scale: Double(gesture.scale), center: pinchCenter)
            gesture.scale = 1.0 // Reset for incremental scale
            renderer.camera = camera
            // Keep InputHandler camera in sync for accurate coordinate conversion
            inputHandler.camera = camera
        }

        // MARK: - UIGestureRecognizerDelegate

        /// CRITICAL: Allows pan + pinch simultaneously (research pitfall #6).
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return true
        }

        // MARK: - MTKViewDelegate

        func draw(in view: MTKView) {
            // Step 1: Check for completed stroke and commit to offscreen texture
            if let completedPoints = inputHandler.consumeCompletedStroke() {
                if completedPoints.count >= 2 {
                    let positions = completedPoints.map { SIMD2<Double>($0.x, $0.y) }
                    let widths = (0..<completedPoints.count).map {
                        CurveFitter.strokeWidth(at: $0, points: completedPoints)
                    }
                    let smoothed = CurveFitter.catmullRomSpline(points: positions)
                    let smoothedWidths = interpolateWidths(
                        original: widths,
                        originalCount: positions.count,
                        smoothedCount: smoothed.count
                    )
                    let color = SIMD4<Float>(0.1, 0.1, 0.1, 1.0)
                    let vertices = MeshGenerator.buildMesh(
                        points: smoothed,
                        widths: smoothedWidths,
                        camera: camera,
                        color: color
                    )
                    renderer?.commitStroke(vertices: vertices,
                                           isEraser: toolState.activeTool == .eraser)
                }
                renderer?.clearActiveStroke()
            }

            // Step 2: Build active stroke preview from current in-progress input
            let committed = inputHandler.committedPoints
            let predicted = inputHandler.predictedPoints
            let allPoints = committed + predicted

            if allPoints.count >= 2 {
                let positions = allPoints.map { SIMD2<Double>($0.x, $0.y) }
                let widths = (0..<allPoints.count).map {
                    CurveFitter.strokeWidth(at: $0, points: allPoints)
                }
                let smoothed = CurveFitter.catmullRomSpline(points: positions)
                let smoothedWidths = interpolateWidths(
                    original: widths,
                    originalCount: positions.count,
                    smoothedCount: smoothed.count
                )
                let color = SIMD4<Float>(0.1, 0.1, 0.1, 1.0)
                let vertices = MeshGenerator.buildMesh(
                    points: smoothed,
                    widths: smoothedWidths,
                    camera: camera,
                    color: color
                )
                renderer?.updateActiveStroke(vertices: vertices)
            } else {
                renderer?.clearActiveStroke()
            }

            // Step 3: Render frame
            renderer?.draw(in: view)
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            renderer?.mtkView(view, drawableSizeWillChange: size)
        }

        // MARK: - Private helpers

        /// Linear interpolation of widths from original point count to smoothed point count.
        ///
        /// CurveFitter produces many more points than the original input; this maps
        /// original per-point widths onto the smoothed curve proportionally.
        private func interpolateWidths(original: [Float], originalCount: Int, smoothedCount: Int) -> [Float] {
            guard smoothedCount > 0, originalCount > 0 else { return [] }
            return (0..<smoothedCount).map { i in
                let t = Float(i) / max(1, Float(smoothedCount - 1))
                let srcIdx = t * Float(originalCount - 1)
                let lo = Int(srcIdx)
                let hi = min(lo + 1, originalCount - 1)
                let frac = srcIdx - Float(lo)
                return original[lo] * (1 - frac) + original[hi] * frac
            }
        }
    }
}
