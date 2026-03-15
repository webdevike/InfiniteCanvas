import Foundation

/// Double-precision camera representing the viewport into the infinite canvas.
///
/// Coordinate system follows the tldraw convention:
/// - `x`, `y`: world-space origin of the viewport (Double precision)
/// - `z`: zoom level (1.0 = default, >1 = zoomed in, <1 = zoomed out)
///
/// All world coordinates are stored as Double to prevent jitter at extreme
/// canvas positions. Conversion to Float happens only at the GPU boundary
/// (see `CameraUniforms`).
struct Camera: Equatable {
    var x: Double
    var y: Double
    var z: Double

    /// Converts a screen-space point to canvas (world) coordinates.
    ///
    /// Formula: `canvas = screen / zoom + origin`
    func screenToCanvas(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: Double(point.x) / z + x,
            y: Double(point.y) / z + y
        )
    }

    /// Converts a canvas (world) coordinate to screen-space.
    ///
    /// This is the exact inverse of `screenToCanvas`.
    /// Formula: `screen = (canvas - origin) * zoom`
    func canvasToScreen(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: (Double(point.x) - x) * z,
            y: (Double(point.y) - y) * z
        )
    }

    /// Applies a screen-space pan delta, returning a new camera.
    ///
    /// The delta is divided by zoom so that panning feels consistent
    /// regardless of zoom level.
    /// Formula: `Camera(x: x - dx/z, y: y - dy/z, z: z)`
    func applyPan(dx: Double, dy: Double) -> Camera {
        Camera(x: x - dx / z, y: y - dy / z, z: z)
    }

    /// Applies a zoom scale around a screen-space center point, returning a new camera.
    ///
    /// The world point under the pinch center remains fixed after the zoom.
    /// No zoom limits are enforced -- infinite zoom in both directions.
    func applyZoom(scale: Double, center: CGPoint) -> Camera {
        // 1. Find the world point under the pinch center before zooming
        let worldX = Double(center.x) / z + x
        let worldY = Double(center.y) / z + y

        // 2. Apply the new zoom level
        let newZ = z * scale

        // 3. Solve for new origin so that the same world point stays under the center
        //    worldX = center.x / newZ + newX  =>  newX = worldX - center.x / newZ
        let newX = worldX - Double(center.x) / newZ
        let newY = worldY - Double(center.y) / newZ

        return Camera(x: newX, y: newY, z: newZ)
    }
}
