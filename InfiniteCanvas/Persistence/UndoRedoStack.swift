import Foundation

/// A simple two-array undo/redo stack for tracking stroke IDs.
///
/// ## Semantics
/// - `commitStroke(id:)` appends to `undoStack` and clears `redoStack` — no branching history.
/// - `undo()` pops the last ID from `undoStack`, pushes it to `redoStack`, and returns it.
/// - `redo()` pops the last ID from `redoStack`, pushes it back to `undoStack`, and returns it.
/// - Calling `commitStroke(id:)` after one or more undos discards the redo stack (like most editors).
///
/// All methods are `mutating` — the struct is designed to be owned by the `Coordinator`
/// and mutated on the main thread.
struct UndoRedoStack {

    // MARK: - Private storage

    private var undoStack: [Int64] = []
    private var redoStack: [Int64] = []

    // MARK: - Commit

    /// Records a new stroke ID as the latest committed stroke.
    ///
    /// Appends `id` to the undo stack and clears the redo stack —
    /// committing a new stroke after undoing discards branching history.
    ///
    /// - Parameter id: The database row ID returned by `StrokeDatabase.saveStroke`.
    mutating func commitStroke(id: Int64) {
        undoStack.append(id)
        redoStack.removeAll()
    }

    // MARK: - Undo / Redo

    /// Undoes the last committed stroke.
    ///
    /// Pops the most recent ID from the undo stack, pushes it to the redo stack,
    /// and returns it so the caller can delete the stroke from the database.
    ///
    /// - Returns: The stroke ID that was undone, or `nil` if the undo stack is empty.
    @discardableResult
    mutating func undo() -> Int64? {
        guard let id = undoStack.popLast() else { return nil }
        redoStack.append(id)
        return id
    }

    /// Redoes the last undone stroke.
    ///
    /// Pops the most recent ID from the redo stack, pushes it back to the undo stack,
    /// and returns it so the caller can re-save the stroke to the database.
    ///
    /// - Returns: The stroke ID that was redone, or `nil` if the redo stack is empty.
    @discardableResult
    mutating func redo() -> Int64? {
        guard let id = redoStack.popLast() else { return nil }
        undoStack.append(id)
        return id
    }

    // MARK: - ID Management

    /// Replaces a stale stroke ID in the undo stack with a new one.
    ///
    /// Used after `redo()` when a stroke is re-saved to the database and receives
    /// a new row ID. The undo stack is searched from the end (most likely location)
    /// for efficiency. If `old` is not found, this is a no-op.
    ///
    /// - Parameters:
    ///   - old: The stale ID to replace (from before deletion).
    ///   - new: The fresh database row ID from the re-save.
    mutating func replaceID(old: Int64, new: Int64) {
        // Search from end — redo-restored IDs are at the top of the stack
        for i in stride(from: undoStack.count - 1, through: 0, by: -1) {
            if undoStack[i] == old {
                undoStack[i] = new
                return
            }
        }
    }

    // MARK: - Queries

    /// All stroke IDs currently in the undo stack, in insertion order (oldest first).
    ///
    /// Used during offscreen texture rebuild to re-draw all active strokes.
    var allActiveIDs: [Int64] { undoStack }

    /// `true` if there is at least one stroke that can be undone.
    var canUndo: Bool { !undoStack.isEmpty }

    /// `true` if there is at least one stroke that can be redone.
    var canRedo: Bool { !redoStack.isEmpty }
}
