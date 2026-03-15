import Metal

/// Static factory for creating Metal render pipeline states used in stroke rendering.
///
/// All pipelines use bgra8Unorm pixel format (LOCKED: must match drawable).
/// Three pipelines: pen (standard alpha blend), eraser (destination-out), blit (premultiplied composite).
///
/// Pattern follows 03-RESEARCH.md Pattern 5.
enum RenderPipelineFactory {

    // MARK: - Pen Pipeline

    /// Creates the pen render pipeline state.
    ///
    /// Standard alpha blending: src over dst.
    /// Blend equations:
    /// - RGB: src.rgb * src.a + dst.rgb * (1 - src.a)
    /// - Alpha: src.a * 1 + dst.a * (1 - src.a)
    static func makePenPipelineState(device: MTLDevice, library: MTLLibrary) throws -> MTLRenderPipelineState {
        guard let vertexFunction = library.makeFunction(name: "vertex_stroke"),
              let fragmentFunction = library.makeFunction(name: "fragment_stroke") else {
            throw RenderPipelineError.shaderFunctionNotFound
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.vertexDescriptor = makeStrokeVertexDescriptor()

        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        attachment.isBlendingEnabled = true
        attachment.sourceRGBBlendFactor = .sourceAlpha
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha

        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    // MARK: - Eraser Pipeline

    /// Creates the eraser render pipeline state.
    ///
    /// Destination-out blend for subtractive alpha into the offscreen texture.
    /// Blend equations:
    /// - RGB: src.rgb * 0 + dst.rgb * 1  →  dst.rgb unchanged (color untouched)
    /// - Alpha: src.a * 0 + dst.a * (1 - src.a)  →  dst alpha reduced by eraser coverage
    ///
    /// The fragment_eraser shader outputs float4(0, 0, 0, coverage) to drive the alpha subtraction.
    static func makeEraserPipelineState(device: MTLDevice, library: MTLLibrary) throws -> MTLRenderPipelineState {
        guard let vertexFunction = library.makeFunction(name: "vertex_stroke"),
              let fragmentFunction = library.makeFunction(name: "fragment_eraser") else {
            throw RenderPipelineError.shaderFunctionNotFound
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.vertexDescriptor = makeStrokeVertexDescriptor()

        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        attachment.isBlendingEnabled = true
        // Leave RGB color unchanged — eraser only subtracts alpha
        attachment.sourceRGBBlendFactor = .zero
        attachment.destinationRGBBlendFactor = .one
        // Subtract eraser coverage from destination alpha
        attachment.sourceAlphaBlendFactor = .zero
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha

        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    // MARK: - Blit Pipeline

    /// Creates the blit render pipeline state for compositing the offscreen texture.
    ///
    /// Premultiplied alpha blend over the background:
    /// - RGB: src.rgb * 1 + dst.rgb * (1 - src.a)
    /// - Alpha: src.a * 1 + dst.a * (1 - src.a)
    ///
    /// The fragment_blit shader pre-multiplies: output = float4(t.rgb * t.a, t.a),
    /// preventing erased-region ghost artifacts (03-RESEARCH.md Pitfall 6).
    static func makeBlitPipelineState(device: MTLDevice, library: MTLLibrary) throws -> MTLRenderPipelineState {
        guard let vertexFunction = library.makeFunction(name: "vertex_blit"),
              let fragmentFunction = library.makeFunction(name: "fragment_blit") else {
            throw RenderPipelineError.shaderFunctionNotFound
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        // No vertex descriptor needed — vertex_blit uses vertex_id, no input buffers

        let attachment = descriptor.colorAttachments[0]!
        attachment.pixelFormat = .bgra8Unorm
        attachment.isBlendingEnabled = true
        // Premultiplied alpha over background
        attachment.sourceRGBBlendFactor = .one
        attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
        attachment.sourceAlphaBlendFactor = .one
        attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha

        return try device.makeRenderPipelineState(descriptor: descriptor)
    }

    // MARK: - Vertex Descriptor

    /// Creates the vertex descriptor for StrokeVertexIn layout.
    ///
    /// Layout: [position: float2 (8 bytes)] [color: float4 (16 bytes)] = 24 bytes stride.
    /// Matches the Metal StrokeVertexIn struct in Shaders.metal.
    private static func makeStrokeVertexDescriptor() -> MTLVertexDescriptor {
        let descriptor = MTLVertexDescriptor()

        // Attribute 0: position (float2, 8 bytes at offset 0)
        descriptor.attributes[0].format = .float2
        descriptor.attributes[0].offset = 0
        descriptor.attributes[0].bufferIndex = 0

        // Attribute 1: color (float4, 16 bytes at offset 8)
        descriptor.attributes[1].format = .float4
        descriptor.attributes[1].offset = 8
        descriptor.attributes[1].bufferIndex = 0

        // Layout: stride = 24 bytes (MemoryLayout<StrokeVertex>.stride)
        descriptor.layouts[0].stride = 24

        return descriptor
    }
}

// MARK: - Errors

enum RenderPipelineError: Error {
    case shaderFunctionNotFound
}
