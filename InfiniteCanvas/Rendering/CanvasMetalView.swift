import SwiftUI
import MetalKit

/// UIViewRepresentable bridging SwiftUI to MTKView with gesture recognizers.
///
/// The Coordinator owns the Camera directly (NOT via SwiftUI @Binding) to avoid
/// SwiftUI state churn on the hot gesture path (research pitfall #4).
struct CanvasMetalView: UIViewRepresentable {

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MTKView {
        guard let device = MTLCreateSystemDefaultDevice() else {
            fatalError("Metal is not supported on this device")
        }

        let mtkView = MTKView(frame: .zero, device: device)

        // LOCKED: on-demand rendering
        mtkView.isPaused = true
        mtkView.enableSetNeedsDisplay = true

        // LOCKED: pixel format
        mtkView.colorPixelFormat = .bgra8Unorm

        // LOCKED: off-white clear color
        mtkView.clearColor = MTLClearColor(red: 0.98, green: 0.98, blue: 0.97, alpha: 1.0)

        // Set up renderer and delegate
        let coordinator = context.coordinator
        do {
            let renderer = try Renderer(device: device)
            coordinator.renderer = renderer
        } catch {
            fatalError("Failed to create Renderer: \(error)")
        }
        coordinator.mtkView = mtkView
        mtkView.delegate = coordinator

        // LOCKED: Pan gesture — two-finger, direct touch only (Pencil draws in Phase 2)
        let panGesture = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePan(_:)))
        panGesture.minimumNumberOfTouches = 2
        panGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        panGesture.delegate = coordinator
        mtkView.addGestureRecognizer(panGesture)

        // LOCKED: Pinch gesture — direct touch only
        let pinchGesture = UIPinchGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinchGesture.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        pinchGesture.delegate = coordinator
        mtkView.addGestureRecognizer(pinchGesture)

        // Initial render
        mtkView.setNeedsDisplay()

        return mtkView
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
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

        /// Weak reference to the MTKView for triggering on-demand renders.
        weak var mtkView: MTKView?

        // MARK: - Gesture Handlers

        @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view else { return }
            let delta = gesture.translation(in: view)
            camera = camera.applyPan(dx: Double(delta.x), dy: Double(delta.y))
            gesture.setTranslation(.zero, in: view) // Incremental deltas
            renderer.camera = camera
            mtkView?.setNeedsDisplay()
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            guard let view = gesture.view else { return }
            let pinchCenter = gesture.location(in: view)
            camera = camera.applyZoom(scale: Double(gesture.scale), center: pinchCenter)
            gesture.scale = 1.0 // Reset for incremental scale
            renderer.camera = camera
            mtkView?.setNeedsDisplay()
        }

        // MARK: - UIGestureRecognizerDelegate

        /// CRITICAL: Allows pan + pinch simultaneously (research pitfall #6).
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return true
        }

        // MARK: - MTKViewDelegate (forwarding to Renderer)

        func draw(in view: MTKView) {
            renderer?.draw(in: view)
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
            renderer?.mtkView(view, drawableSizeWillChange: size)
        }
    }
}
