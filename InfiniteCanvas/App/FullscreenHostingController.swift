import SwiftUI

/// Custom hosting controller that hides the status bar and auto-hides the home indicator.
///
/// LOCKED: Status bar hidden, home indicator auto-hidden for fullscreen canvas UX.
final class FullscreenHostingController<Content: View>: UIHostingController<Content> {

    override var prefersStatusBarHidden: Bool {
        true
    }

    override var prefersHomeIndicatorAutoHidden: Bool {
        true
    }
}
