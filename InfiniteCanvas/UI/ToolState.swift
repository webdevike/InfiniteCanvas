import Foundation
import Observation

/// Observable tool state model for pen/eraser selection.
///
/// Owned by the Coordinator — shared by reference to both the toolbar UI
/// and the render pipeline. Never read from inside draw(in:) via SwiftUI mechanisms.
@Observable
final class ToolState {
    enum Tool: Equatable { case pen, eraser }
    var activeTool: Tool = .pen
}
