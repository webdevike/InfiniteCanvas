import Foundation

/// A canvas-space point captured from a touch or stylus input event.
///
/// All coordinates are in canvas (world) space — screen coordinates have
/// already been converted via `Camera.screenToCanvas()` before this struct
/// is created.
struct StrokePoint {
    let x: Double          // canvas-space
    let y: Double          // canvas-space
    let timestamp: TimeInterval
    let pressure: Float    // 0.0-1.0; finger = 0.5
    let touchType: TouchType
    let altitude: Double   // radians; pi/2 = perpendicular; finger = pi/2
    let azimuth: Double    // radians; finger = 0.0

    enum TouchType {
        case finger
        case pencil
    }
}

/// A raw touch sample from UIKit, designed as a testable boundary type.
///
/// `RawTouchSample` decouples `InputHandler` from UIKit's `UITouch` so that
/// unit tests can supply synthetic values without requiring a running
/// simulator or UIKit event loop.
struct RawTouchSample {
    let screenX: CGFloat
    let screenY: CGFloat
    let timestamp: TimeInterval
    let force: Float
    let touchType: StrokePoint.TouchType
    let altitude: Double
    let azimuth: Double
}
