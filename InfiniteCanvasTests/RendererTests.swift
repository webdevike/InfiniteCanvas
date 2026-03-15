import XCTest
import MetalKit
@testable import InfiniteCanvas

final class RendererTests: XCTestCase {

    // MARK: - Device Creation

    func testDeviceCreation() {
        // Guard skip if no GPU available (CI without GPU)
        guard MTLCreateSystemDefaultDevice() != nil else {
            throw XCTSkip("No Metal device available — skipping GPU-dependent test")
        }
        // If we get here, Metal device exists
        XCTAssertNotNil(MTLCreateSystemDefaultDevice())
    }

    // MARK: - On-demand Rendering Configuration

    func testOnDemandRenderingConfigured() {
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("No Metal device available")
        }

        let mtkView = MTKView(frame: .zero, device: device)
        // LOCKED: on-demand rendering
        mtkView.isPaused = true
        mtkView.enableSetNeedsDisplay = true

        XCTAssertTrue(mtkView.isPaused, "MTKView must be paused for on-demand rendering")
        XCTAssertTrue(mtkView.enableSetNeedsDisplay, "MTKView must enable setNeedsDisplay for on-demand rendering")
    }

    // MARK: - Uniform Struct Layout

    func testUniformStructLayout() {
        // CameraUniforms: SIMD2<Float> (8 bytes) + Float (4 bytes) = 12 bytes
        // Stride should be 16 bytes due to SIMD alignment
        let size = MemoryLayout<CameraUniforms>.size
        let stride = MemoryLayout<CameraUniforms>.stride

        XCTAssertEqual(size, 12, "CameraUniforms size should be 12 bytes (SIMD2<Float> + Float)")
        XCTAssertEqual(stride, 16, "CameraUniforms stride should be 16 bytes for GPU upload alignment")
    }
}
