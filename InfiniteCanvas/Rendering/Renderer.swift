import MetalKit

/// Metal renderer with triple-buffer semaphore and on-demand rendering.
///
/// This class manages the Metal pipeline for the infinite canvas. Key architectural decisions:
/// - **On-demand rendering:** Only draws when `setNeedsDisplay()` is called (camera changed)
/// - **Triple buffering:** `DispatchSemaphore(value: 3)` prevents CPU/GPU contention
/// - **Clear color:** Off-white (0.98, 0.98, 0.97) background
final class Renderer: NSObject, MTKViewDelegate {

    let device: MTLDevice
    let commandQueue: MTLCommandQueue
    let backgroundPipelineState: MTLRenderPipelineState

    /// LOCKED: Triple-buffer semaphore prevents CPU/GPU contention.
    private let frameSemaphore = DispatchSemaphore(value: 3)

    /// Camera state — updated by the gesture coordinator, read during draw.
    var camera: Camera = Camera(x: 0, y: 0, z: 1.0)

    init(device: MTLDevice) throws {
        self.device = device

        guard let queue = device.makeCommandQueue() else {
            throw RendererError.commandQueueCreationFailed
        }
        self.commandQueue = queue

        let library = try device.makeDefaultLibrary(bundle: Bundle.main)
        guard let vertexFunction = library.makeFunction(name: "vertex_fullscreen"),
              let fragmentFunction = library.makeFunction(name: "fragment_background") else {
            throw RendererError.shaderFunctionNotFound
        }

        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = vertexFunction
        descriptor.fragmentFunction = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm // LOCKED

        self.backgroundPipelineState = try device.makeRenderPipelineState(descriptor: descriptor)

        super.init()
    }

    // MARK: - MTKViewDelegate

    func draw(in view: MTKView) {
        frameSemaphore.wait()

        guard let drawable = view.currentDrawable,
              let passDescriptor = view.currentRenderPassDescriptor,
              let commandBuffer = commandQueue.makeCommandBuffer() else {
            frameSemaphore.signal()
            return
        }

        commandBuffer.addCompletedHandler { [weak self] _ in
            self?.frameSemaphore.signal()
        }

        var uniforms = CameraUniforms(camera: camera)

        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: passDescriptor) else {
            frameSemaphore.signal()
            return
        }

        encoder.setRenderPipelineState(backgroundPipelineState)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<CameraUniforms>.stride, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()

        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // No viewport-dependent state in Phase 1
    }
}

// MARK: - Errors

enum RendererError: Error {
    case commandQueueCreationFailed
    case shaderFunctionNotFound
}
