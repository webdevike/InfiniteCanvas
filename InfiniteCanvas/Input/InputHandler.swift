import Foundation

/// Pure-Swift disambiguation and point-buffer logic for touch input.
///
/// `InputHandler` has zero UIKit imports — all UIKit interaction happens at
/// the call site (e.g. `CanvasMetalView.Coordinator`), which converts
/// `UITouch` objects into `RawTouchSample` values before passing them here.
///
/// ## Gesture disambiguation
/// - Apple Pencil (`.pencil`) bypasses disambiguation and draws immediately.
/// - A single-finger touch starts a drawing gesture.
/// - Two or more simultaneous fingers trigger a navigation gesture.
/// - Gesture type is locked at `touchesBegan` and cannot change mid-gesture,
///   **except** when a second finger arrives during an in-progress drawing
///   stroke — in that case the stroke is cancelled and the mode switches to
///   `.navigating`.
///
/// ## Point buffers
/// - `committedPoints` accumulates all drawing-quality samples (coalesced).
/// - `predictedPoints` holds the latest prediction frame; it is **replaced**
///   (not appended) on every `touchesMoved` call.
final class InputHandler {

    // MARK: - Public state

    var camera: Camera

    /// All committed drawing points for the current stroke (canvas-space).
    private(set) var committedPoints: [StrokePoint] = []

    /// The latest predicted points for the current frame (canvas-space).
    /// This array is fully replaced each frame, never appended.
    private(set) var predictedPoints: [StrokePoint] = []

    /// True when a stroke has just been completed and is ready to commit to the offscreen texture.
    /// Cleared by `consumeCompletedStroke()`.
    private(set) var strokeCompleted: Bool = false

    // MARK: - Private state

    private enum GestureType {
        case drawing
        case navigating
        case none
    }

    private var gestureType: GestureType = .none

    // MARK: - Init

    init(camera: Camera) {
        self.camera = camera
    }

    // MARK: - Touch event handlers

    /// Called when a new touch begins.
    ///
    /// - Parameters:
    ///   - sample: The primary touch that just began.
    ///   - allTouchCount: Total number of active touches (including this new one).
    func touchesBegan(sample: RawTouchSample, allTouchCount: Int) {
        if gestureType == .drawing && allTouchCount >= 2 {
            // Second finger arrived mid-stroke — cancel current stroke
            gestureType = .navigating
            committedPoints = []
            predictedPoints = []
            return
        }

        // Determine gesture type from scratch
        if sample.touchType == .pencil {
            gestureType = .drawing
        } else if allTouchCount >= 2 {
            gestureType = .navigating
            committedPoints = []
            predictedPoints = []
            return
        } else {
            gestureType = .drawing
        }

        // Clear predictions on new gesture start
        predictedPoints = []

        // Append the began point if we are drawing
        if gestureType == .drawing {
            committedPoints.append(makeStrokePoint(from: sample))
        }
    }

    /// Called when active touches move.
    ///
    /// - Parameters:
    ///   - coalescedSamples: High-resolution samples for this frame (all committed).
    ///   - predictedSamples: OS-predicted future samples (replaced each frame).
    func touchesMoved(coalescedSamples: [RawTouchSample], predictedSamples: [RawTouchSample]) {
        guard gestureType == .drawing else { return }

        for sample in coalescedSamples {
            committedPoints.append(makeStrokePoint(from: sample))
        }

        // Replace (not append) predicted points each frame
        predictedPoints = predictedSamples.map { makeStrokePoint(from: $0) }
    }

    /// Called when the touch sequence ends normally.
    func touchesEnded(sample: RawTouchSample) {
        if gestureType == .drawing {
            committedPoints.append(makeStrokePoint(from: sample))
            predictedPoints = []
            strokeCompleted = true  // Signal that this stroke is ready to commit
        }
        reset()
    }

    /// Called when the touch sequence is cancelled (e.g. system interruption).
    func touchesCancelled() {
        committedPoints = []
        predictedPoints = []
        strokeCompleted = false
        reset()
    }

    /// Consumes a completed stroke and returns its points for offscreen texture commit.
    ///
    /// Returns the completed points and clears `committedPoints`, `predictedPoints`, and
    /// `strokeCompleted`. Returns nil if no stroke was completed since last call.
    func consumeCompletedStroke() -> [StrokePoint]? {
        guard strokeCompleted else { return nil }
        strokeCompleted = false
        let points = committedPoints
        committedPoints = []
        predictedPoints = []
        return points
    }

    // MARK: - Private helpers

    private func reset() {
        gestureType = .none
    }

    /// Converts a `RawTouchSample` to a `StrokePoint` in canvas coordinates.
    private func makeStrokePoint(from sample: RawTouchSample) -> StrokePoint {
        let canvasPoint = camera.screenToCanvas(CGPoint(x: sample.screenX, y: sample.screenY))
        let pressure: Float = sample.touchType == .pencil ? sample.force : 0.5
        return StrokePoint(
            x: Double(canvasPoint.x),
            y: Double(canvasPoint.y),
            timestamp: sample.timestamp,
            pressure: pressure,
            touchType: sample.touchType,
            altitude: sample.altitude,
            azimuth: sample.azimuth
        )
    }
}
