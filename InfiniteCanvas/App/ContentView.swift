import SwiftUI

/// Root content view hosting the Metal canvas.
/// The canvas fills the entire screen with no safe area insets.
struct ContentView: View {
    var body: some View {
        CanvasMetalView()
            .ignoresSafeArea()
    }
}
