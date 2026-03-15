import XCTest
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

    func testEraserPipelineBlend() {
        // Placeholder — will validate RenderPipelineFactory once it exists.
        // This test will be updated in Task 2 to exercise the Metal pipeline factory.
        XCTAssertTrue(true)
    }
}
