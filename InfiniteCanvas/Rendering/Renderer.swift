import MetalKit

/// Metal renderer with two-pass offscreen accumulation architecture.
///
/// ## Architecture
/// - **Pass 1 (offscreen):** When a stroke is committed, it is rendered into the
///   offscreen texture with `.load` to preserve previously committed strokes.
/// - **Pass 2 (drawable):** Every frame clears the drawable, draws the background,
///   blits the offscreen texture, then draws the current in-progress active stroke.
/// - **Triple buffering:** `DispatchSemaphore(value: 3)` prevents CPU/GPU contention.
/// - **On-demand rendering:** Only draws when `setNeedsDisplay()` is called.
final class Renderer: NSObject, MTKViewDelegate {

    let device: MTLDevice
    let commandQueue: MTLCommandQueue

    // MARK: - Pipelines

    let backgroundPipelineState: MTLRenderPipelineState
    let penPipelineState: MTLRenderPipelineState
    let eraserPipelineState: MTLRenderPipelineState
    let blitPipelineState: MTLRenderPipelineState

    // MARK: - Offscreen accumulation texture

    /// Accumulates all committed strokes between frames.
    /// Recreated on drawable size change (strokes clear on rotation — acceptable for Phase 3).
    var offscreenTexture: MTLTexture?

    // MARK: - Per-frame stroke data

    /// A committed stroke waiting to be rendered into the offscreen texture this frame.
    /// Cleared after Pass 1 renders it.
    var pendingCommittedStroke: (vertexBuffer: MTLBuffer, vertexCount: Int, isEraser: Bool)?

    /// The current in-progress stroke vertices, rebuilt every frame from InputHandler.
    var activeStrokeVertices: (vertexBuffer: MTLBuffer, vertexCount: Int)?

    /// Current drawable viewport size in pixels.
    var viewportSize: SIMD2<Float> = .zero

    // MARK: - Shared state

    /// Camera state — updated by the gesture coordinator, read during draw.
    var camera: Camera = Camera(x: 0, y: 0, z: 1.0)

    /// LOCKED: Triple-buffer semaphore prevents CPU/GPU contention.
    private let frameSemaphore = DispatchSemaphore(value: 3)

    // MARK: - Init

    init(device: MTLDevice) throws {
        self.device = device

        guard let queue = device.makeCommandQueue() else {
            throw RendererError.commandQueueCreationFailed
        }
        self.commandQueue = queue

        let library = try device.makeDefaultLibrary(bundle: Bundle.main)

        // Background pipeline (fullscreen triangle, off-white fill)
        guard let vertexFunction = library.makeFunction(name: "vertex_fullscreen"),
              let fragmentFunction = library.makeFunction(name: "fragment_background") else {
            throw RendererError.shaderFunctionNotFound
        }
        let bgDescriptor = MTLRenderPipelineDescriptor()
        bgDescriptor.vertexFunction = vertexFunction
        bgDescriptor.fragmentFunction = fragmentFunction
        bgDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm // LOCKED
        self.backgroundPipelineState = try device.makeRenderPipelineState(descriptor: bgDescriptor)

        // Stroke pipelines (pen, eraser, blit)
        self.penPipelineState = try RenderPipelineFactory.makePenPipelineState(device: device, library: library)
        self.eraserPipelineState = try RenderPipelineFactory.makeEraserPipelineState(device: device, library: library)
        self.blitPipelineState = try RenderPipelineFactory.makeBlitPipelineState(device: device, library: library)

        // Do NOT create offscreen texture here — need drawable size first.

        super.init()
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        viewportSize = SIMD2<Float>(Float(size.width), Float(size.height))
        // Recreate offscreen texture at new size.
        // Note: this clears all committed strokes on resize (acceptable for Phase 3).
        offscreenTexture = OffscreenTexture.make(device: device,
                                                  width: Int(size.width),
                                                  height: Int(size.height))
    }

    func draw(in view: MTKView) {
        frameSemaphore.wait()

        guard let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            frameSemaphore.signal()
            return
        }

        commandBuffer.addCompletedHandler { [weak self] _ in
            self?.frameSemaphore.signal()
        }

        // Create offscreen texture lazily if nil (first frame before drawableSizeWillChange fires).
        if offscreenTexture == nil {
            let size = view.drawableSize
            offscreenTexture = OffscreenTexture.make(device: device,
                                                      width: Int(size.width),
                                                      height: Int(size.height))
            viewportSize = SIMD2<Float>(Float(size.width), Float(size.height))
        }

        // --- Pass 1: Committed stroke → offscreen texture ---
        if let pending = pendingCommittedStroke {
            let pass1 = MTLRenderPassDescriptor()
            pass1.colorAttachments[0].texture = offscreenTexture
            pass1.colorAttachments[0].loadAction = .load    // CRITICAL: preserve prior strokes
            pass1.colorAttachments[0].storeAction = .store

            if let enc1 = commandBuffer.makeRenderCommandEncoder(descriptor: pass1) {
                let pipeline = pending.isEraser ? eraserPipelineState : penPipelineState
                enc1.setRenderPipelineState(pipeline)
                enc1.setVertexBuffer(pending.vertexBuffer, offset: 0, index: 0)
                var vp = viewportSize
                enc1.setVertexBytes(&vp, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
                enc1.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: pending.vertexCount)
                enc1.endEncoding()
            }
            pendingCommittedStroke = nil
        }

        // --- Pass 2: Background + blit offscreen + active stroke → drawable ---
        guard let passDescriptor = view.currentRenderPassDescriptor else {
            commandBuffer.commit()
            return
        }
        passDescriptor.colorAttachments[0].loadAction = .clear

        guard let enc2 = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor) else {
            commandBuffer.commit()
            return
        }

        // 2a. Background (fullscreen triangle, off-white)
        var uniforms = CameraUniforms(camera: camera)
        enc2.setRenderPipelineState(backgroundPipelineState)
        enc2.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride, index: 1)
        enc2.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        // 2b. Blit accumulated offscreen texture over background
        if let offscreen = offscreenTexture {
            enc2.setRenderPipelineState(blitPipelineState)
            enc2.setFragmentTexture(offscreen, index: 0)
            enc2.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }

        // 2c. Active in-progress stroke on top
        if let active = activeStrokeVertices, active.vertexCount > 0 {
            enc2.setRenderPipelineState(penPipelineState)
            enc2.setVertexBuffer(active.vertexBuffer, offset: 0, index: 0)
            var vp = viewportSize
            enc2.setVertexBytes(&vp, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            enc2.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: active.vertexCount)
        }

        enc2.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: - Public API for Coordinator

    /// Queues a completed stroke to be rendered into the offscreen texture next frame.
    ///
    /// - Parameters:
    ///   - vertices: The triangulated mesh vertices for the stroke.
    ///   - isEraser: If true, the eraser pipeline is used (destination-out blend).
    func commitStroke(vertices: [StrokeVertex], isEraser: Bool) {
        guard !vertices.isEmpty else { return }
        let byteCount = vertices.count * MemoryLayout<StrokeVertex>.stride
        guard let buffer = device.makeBuffer(bytes: vertices,
                                             length: byteCount,
                                             options: .storageModeShared) else { return }
        pendingCommittedStroke = (vertexBuffer: buffer, vertexCount: vertices.count, isEraser: isEraser)
    }

    /// Updates the active in-progress stroke rendered on top of the offscreen texture.
    ///
    /// Called every frame during a stroke. Creates a new MTLBuffer from the vertices.
    ///
    /// - Parameter vertices: The triangulated mesh vertices for the current stroke.
    func updateActiveStroke(vertices: [StrokeVertex]) {
        guard !vertices.isEmpty else {
            activeStrokeVertices = nil
            return
        }
        let byteCount = vertices.count * MemoryLayout<StrokeVertex>.stride
        guard let buffer = device.makeBuffer(bytes: vertices,
                                             length: byteCount,
                                             options: .storageModeShared) else { return }
        activeStrokeVertices = (vertexBuffer: buffer, vertexCount: vertices.count)
    }

    /// Clears the active stroke (call after commitStroke to remove the preview layer).
    func clearActiveStroke() {
        activeStrokeVertices = nil
    }

    /// Renders multiple strokes into the offscreen texture using a single command buffer.
    ///
    /// This is used during undo/redo rebuild and canvas restore on launch. Calling
    /// `commitStroke()` N times would create N separate command buffers; `batchCommit`
    /// consolidates all draw calls into one, significantly reducing GPU overhead.
    ///
    /// - Important: Call `clearOffscreenTexture()` before this to reset the canvas.
    ///
    /// - Parameter strokes: Array of (vertices, isEraser) tuples in draw order (oldest first).
    func batchCommit(strokes: [(vertices: [StrokeVertex], isEraser: Bool)]) {
        guard !strokes.isEmpty, let offscreen = offscreenTexture else { return }

        guard let commandBuffer = commandQueue.makeCommandBuffer() else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = offscreen
        pass.colorAttachments[0].loadAction = .load    // Preserve existing content
        pass.colorAttachments[0].storeAction = .store

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            commandBuffer.commit()
            return
        }

        var vp = viewportSize
        for stroke in strokes {
            guard !stroke.vertices.isEmpty else { continue }
            let byteCount = stroke.vertices.count * MemoryLayout<StrokeVertex>.stride
            guard let buffer = device.makeBuffer(bytes: stroke.vertices,
                                                 length: byteCount,
                                                 options: .storageModeShared) else { continue }
            let pipeline = stroke.isEraser ? eraserPipelineState : penPipelineState
            encoder.setRenderPipelineState(pipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&vp, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: stroke.vertices.count)
        }

        encoder.endEncoding()
        commandBuffer.commit()
    }

    /// Clears the offscreen texture to transparent black.
    ///
    /// Used before `batchCommit()` during undo/redo rebuild or canvas restore so that
    /// previously accumulated strokes are fully removed before re-drawing.
    func clearOffscreenTexture() {
        guard let offscreen = offscreenTexture,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = offscreen
        pass.colorAttachments[0].loadAction = .clear    // Erase all existing content
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else {
            commandBuffer.commit()
            return
        }
        encoder.endEncoding()
        commandBuffer.commit()
    }
}

// MARK: - Errors

enum RendererError: Error {
    case commandQueueCreationFailed
    case shaderFunctionNotFound
}
