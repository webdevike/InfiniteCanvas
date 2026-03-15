import SwiftUI

@main
struct InfiniteCanvasApp: App {
    var body: some Scene {
        WindowGroup {
            FullscreenContainer {
                ContentView()
            }
        }
    }
}

/// A wrapper view that uses a UIViewControllerRepresentable to host content
/// inside a FullscreenHostingController, ensuring status bar is hidden and
/// home indicator auto-hides.
struct FullscreenContainer<Content: View>: UIViewControllerRepresentable {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    func makeUIViewController(context: Context) -> FullscreenHostingController<Content> {
        FullscreenHostingController(rootView: content)
    }

    func updateUIViewController(_ uiViewController: FullscreenHostingController<Content>, context: Context) {
        uiViewController.rootView = content
    }
}
