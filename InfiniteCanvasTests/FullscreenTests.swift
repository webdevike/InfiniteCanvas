import XCTest
import SwiftUI
@testable import InfiniteCanvas

final class FullscreenTests: XCTestCase {

    func testStatusBarHidden() {
        let controller = FullscreenHostingController(rootView: Text("Test"))
        XCTAssertTrue(controller.prefersStatusBarHidden,
                      "Status bar must be hidden for fullscreen canvas UX")
    }

    func testHomeIndicatorAutoHidden() {
        let controller = FullscreenHostingController(rootView: Text("Test"))
        XCTAssertTrue(controller.prefersHomeIndicatorAutoHidden,
                      "Home indicator must auto-hide for fullscreen canvas UX")
    }
}
