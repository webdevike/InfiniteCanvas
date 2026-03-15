import Metal

/// Factory for creating persistent offscreen accumulation textures.
///
/// The offscreen texture accumulates committed strokes between frames.
/// Pixel format is LOCKED to bgra8Unorm to match the drawable pixel format.
///
/// Pattern follows 03-RESEARCH.md code example.
enum OffscreenTexture {

    /// Creates an offscreen texture at exact pixel dimensions.
    ///
    /// - Parameters:
    ///   - device: The Metal device to create the texture on.
    ///   - width: Texture width in pixels.
    ///   - height: Texture height in pixels.
    /// - Returns: A GPU-private bgra8Unorm texture usable as a render target and shader resource.
    static func make(device: MTLDevice, width: Int, height: Int) -> MTLTexture? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm,   // LOCKED: must match drawable
            width: width,
            height: height,
            mipmapped: false
        )
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private  // GPU-only, fastest

        return device.makeTexture(descriptor: descriptor)
    }

    /// Creates an offscreen texture from point-based size and display scale.
    ///
    /// Converts points to pixels by multiplying by the display scale factor.
    ///
    /// - Parameters:
    ///   - device: The Metal device to create the texture on.
    ///   - size: View size in points (e.g., from MTKView.bounds.size).
    ///   - scale: Display scale factor (e.g., UIScreen.main.nativeScale).
    /// - Returns: A GPU-private bgra8Unorm texture at the correct pixel resolution.
    static func make(device: MTLDevice, size: CGSize, scale: CGFloat) -> MTLTexture? {
        let width = max(1, Int(size.width * scale))
        let height = max(1, Int(size.height * scale))
        return make(device: device, width: width, height: height)
    }
}
