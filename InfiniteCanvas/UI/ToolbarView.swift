import SwiftUI

/// SwiftUI toolbar with pen and eraser buttons, following 03-RESEARCH.md Pattern 6.
///
/// Active tool is highlighted in blue; inactive tool uses secondary color.
struct ToolbarView: View {
    @Bindable var toolState: ToolState

    var body: some View {
        HStack(spacing: 16) {
            Button {
                toolState.activeTool = .pen
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(toolState.activeTool == .pen ? Color.blue : Color.secondary)
            }
            Button {
                toolState.activeTool = .eraser
            } label: {
                Image(systemName: "eraser")
                    .foregroundStyle(toolState.activeTool == .eraser ? Color.blue : Color.secondary)
            }
        }
        .padding(12)
        .background(.regularMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
