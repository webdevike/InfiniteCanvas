import SwiftUI

/// Root content view hosting the Metal canvas and toolbar overlay.
///
/// ContentView owns ToolState and passes it by reference to both CanvasMetalView
/// (for pipeline selection) and ToolbarView (for UI display).
struct ContentView: View {
    @State private var toolState = ToolState()

    var body: some View {
        ZStack(alignment: .bottom) {
            CanvasMetalView(toolState: toolState)
                .ignoresSafeArea()

            ToolbarView(toolState: toolState)
                .padding(.bottom, 30)
        }
    }
}
