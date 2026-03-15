import simd

/// GPU-side camera data. This struct is the ONLY place where Double-precision
/// world coordinates are converted to Float for the GPU.
///
/// Layout: `SIMD2<Float>` offset (8 bytes) + `Float` zoom (4 bytes) = 12 bytes,
/// padded to 16 bytes due to SIMD alignment requirements.
struct CameraUniforms {
    /// Camera origin cast from Double to Float for GPU upload.
    var offset: SIMD2<Float>

    /// Camera zoom level cast from Double to Float.
    var zoom: Float

    /// Creates GPU uniforms from a Double-precision Camera.
    ///
    /// This initializer is the single conversion boundary between the
    /// Double world-coordinate system and the Float GPU pipeline.
    init(camera: Camera) {
        self.offset = SIMD2<Float>(Float(camera.x), Float(camera.y))
        self.zoom = Float(camera.z)
    }
}
