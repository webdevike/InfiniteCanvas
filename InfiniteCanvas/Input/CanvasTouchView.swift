import UIKit
import MetalKit

/// MTKView subclass that bridges UIKit raw touch events to `InputHandler`.
///
/// `CanvasTouchView` sits at the UIKit boundary — it extracts `RawTouchSample`
/// values from `UITouch`/`UIEvent` and forwards them to the pure-Swift
/// `InputHandler`, keeping all UIKit types confined to this class.
///
/// Key behaviours:
/// - Apple Pencil (`UITouch.TouchType.stylus`) uses `preciseLocation(in:)`.
/// - Finger (`UITouch.TouchType.direct`) uses `location(in:)`.
/// - `touchesMoved` extracts coalesced and predicted touches from `UIEvent`.
/// - `setNeedsDisplay()` is called after moved/ended/cancelled so on-demand
///   rendering fires after each input update.
final class CanvasTouchView: MTKView {

    // MARK: - Public

    /// The input handler to forward touch events to. Weak to avoid a retain cycle
    /// since the Coordinator owns both the view and the handler.
    weak var inputHandler: InputHandler?

    // MARK: - System gesture suppression

    /// Suppress iOS three-finger system gestures (undo/redo UI badge) so our
    /// custom three-finger tap recognizer receives the event uncontested.
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration {
        return .none
    }

    // MARK: - Touch overrides

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        let activeTouchCount = event?.allTouches?
            .filter { $0.phase != .ended && $0.phase != .cancelled }
            .count ?? 1

        for touch in touches {
            let sample = makeSample(from: touch)
            inputHandler?.touchesBegan(sample: sample, allTouchCount: activeTouchCount)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let coalesced = event?.coalescedTouches(for: touch) ?? [touch]
            let predicted = event?.predictedTouches(for: touch) ?? []

            let coalescedSamples = coalesced.map { makeSample(from: $0) }
            let predictedSamples = predicted.map { makeSample(from: $0) }

            inputHandler?.touchesMoved(
                coalescedSamples: coalescedSamples,
                predictedSamples: predictedSamples
            )
        }
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let sample = makeSample(from: touch)
            inputHandler?.touchesEnded(sample: sample)
        }
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        inputHandler?.touchesCancelled()
        setNeedsDisplay()
    }

    // MARK: - Private helpers

    /// Converts a `UITouch` into a `RawTouchSample`.
    ///
    /// Uses `preciseLocation(in:)` for Apple Pencil for sub-pixel accuracy,
    /// and `location(in:)` for finger touches.
    private func makeSample(from touch: UITouch) -> RawTouchSample {
        let isPencil = touch.type == .stylus
        let location = isPencil ? touch.preciseLocation(in: self) : touch.location(in: self)
        let force: Float = isPencil ? Float(touch.force) : 0.5
        let touchType: StrokePoint.TouchType = isPencil ? .pencil : .finger

        return RawTouchSample(
            screenX: location.x,
            screenY: location.y,
            timestamp: touch.timestamp,
            force: force,
            touchType: touchType,
            altitude: Double(touch.altitudeAngle),
            azimuth: Double(touch.azimuthAngle(in: self))
        )
    }
}
