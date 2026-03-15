import XCTest
import Metal
@testable import InfiniteCanvas

final class ToolStateTests: XCTestCase {

    func testToolSwitch() {
        let state = ToolState()
        // Default is .pen
        XCTAssertEqual(state.activeTool, .pen)

        // Switch to eraser
        state.activeTool = .eraser
        XCTAssertEqual(state.activeTool, .eraser)

        // Switch back to pen
        state.activeTool = .pen
        XCTAssertEqual(state.activeTool, .pen)
    }

    func testEraserPipelineBlend() throws {
        // Validate that RenderPipelineFactory compiles and creates a valid eraser pipeline.
        // On the simulator, MTLCreateSystemDefaultDevice() may return nil — skip in that case.
        guard let device = MTLCreateSystemDefaultDevice() else {
            throw XCTSkip("No Metal device available")
        }

        let library = try device.makeDefaultLibrary(bundle: Bundle.main)
        let eraserPipeline = try RenderPipelineFactory.makeEraserPipelineState(device: device, library: library)
        XCTAssertNotNil(eraserPipeline, "Eraser pipeline state must be non-nil")
    }
}
