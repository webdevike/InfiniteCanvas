import simd

/// Namespace for viewport culling operations.
///
/// Determines whether a stroke's axis-aligned bounding box (AABB) is visible
/// given the current camera and viewport size. Two cull tests are applied:
/// 1. AABB overlap: the projected stroke rect must intersect [0, viewportSize].
/// 2. Sub-pixel: if the projected area is < 1.0 px², the stroke is invisible.
enum ViewportCuller {

    /// Returns `true` if the stroke AABB is visible in the current viewport.
    ///
    /// - Parameters:
    ///   - strokeMinX: World-space minimum X of the stroke bounding box.
    ///   - strokeMaxX: World-space maximum X of the stroke bounding box.
    ///   - strokeMinY: World-space minimum Y of the stroke bounding box.
    ///   - strokeMaxY: World-space maximum Y of the stroke bounding box.
    ///   - camera: Current camera (x/y = world-space origin, z = zoom level).
    ///   - viewportSize: Viewport dimensions in screen-space pixels.
    static func isVisible(
        strokeMinX: Double,
        strokeMaxX: Double,
        strokeMinY: Double,
        strokeMaxY: Double,
        camera: Camera,
        viewportSize: SIMD2<Float>
    ) -> Bool {
        // Project stroke AABB from world space to screen space.
        // screen = (world - camera.origin) * camera.zoom
        let screenMinX = (strokeMinX - camera.x) * camera.z
        let screenMaxX = (strokeMaxX - camera.x) * camera.z
        let screenMinY = (strokeMinY - camera.y) * camera.z
        let screenMaxY = (strokeMaxY - camera.y) * camera.z

        // Sub-pixel cull: if projected area < 1 px², stroke is invisible.
        let projectedWidth  = screenMaxX - screenMinX
        let projectedHeight = screenMaxY - screenMinY
        if projectedWidth * projectedHeight < 1.0 {
            return false
        }

        // AABB overlap test against [0, viewportSize].
        let vpW = Double(viewportSize.x)
        let vpH = Double(viewportSize.y)

        if screenMaxX < 0 || screenMinX > vpW { return false }
        if screenMaxY < 0 || screenMinY > vpH { return false }

        return true
    }
}
