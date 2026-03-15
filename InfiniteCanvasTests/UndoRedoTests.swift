import XCTest
@testable import InfiniteCanvas

final class UndoRedoTests: XCTestCase {

    // MARK: - commitStroke

    func testCommitStrokeAppendsToUndoStack() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 1)
        XCTAssertEqual(stack.allActiveIDs, [1], "commitStroke should append to undoStack")
    }

    func testCommitMultipleStrokesPreservesOrder() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 10)
        stack.commitStroke(id: 20)
        stack.commitStroke(id: 30)
        XCTAssertEqual(stack.allActiveIDs, [10, 20, 30], "allActiveIDs should be in insertion order")
    }

    func testCommitClearsRedoStack() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 1)
        stack.commitStroke(id: 2)
        _ = stack.undo()           // id 2 goes to redo
        XCTAssertTrue(stack.canRedo, "Should have a redo item after undo")

        // New commit should clear redo
        stack.commitStroke(id: 3)
        XCTAssertFalse(stack.canRedo, "commitStroke must clear the redo stack")
    }

    // MARK: - undo

    func testUndoReturnsPoppedID() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 42)
        let result = stack.undo()
        XCTAssertEqual(result, 42, "undo should return the last committed ID")
    }

    func testUndoRemovesFromUndoStack() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 1)
        stack.commitStroke(id: 2)
        _ = stack.undo()
        XCTAssertEqual(stack.allActiveIDs, [1], "undo should remove last element from undoStack")
    }

    func testUndoPushesToRedoStack() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 7)
        _ = stack.undo()
        XCTAssertTrue(stack.canRedo, "After undo, canRedo should be true")
    }

    func testUndoOnEmptyStackReturnsNil() {
        var stack = UndoRedoStack()
        let result = stack.undo()
        XCTAssertNil(result, "undo on empty stack must return nil")
    }

    func testUndoMultipleTimes() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 1)
        stack.commitStroke(id: 2)
        stack.commitStroke(id: 3)

        let r3 = stack.undo()
        let r2 = stack.undo()
        let r1 = stack.undo()

        XCTAssertEqual(r3, 3, "First undo returns most recent stroke")
        XCTAssertEqual(r2, 2, "Second undo returns second-most-recent stroke")
        XCTAssertEqual(r1, 1, "Third undo returns first stroke")
        XCTAssertTrue(stack.allActiveIDs.isEmpty, "All strokes removed after 3 undos")
    }

    // MARK: - redo

    func testRedoReturnsPoppedID() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 99)
        _ = stack.undo()
        let result = stack.redo()
        XCTAssertEqual(result, 99, "redo should return the last undone ID")
    }

    func testRedoRestoresToUndoStack() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 5)
        _ = stack.undo()
        _ = stack.redo()
        XCTAssertEqual(stack.allActiveIDs, [5], "redo should restore stroke to undoStack")
    }

    func testRedoOnEmptyStackReturnsNil() {
        var stack = UndoRedoStack()
        let result = stack.redo()
        XCTAssertNil(result, "redo on empty redo stack must return nil")
    }

    func testRedoAfterUndoRedoSequence() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 1)
        stack.commitStroke(id: 2)

        _ = stack.undo()   // redo stack: [2]
        _ = stack.undo()   // redo stack: [2, 1]

        let r1 = stack.redo()  // redo stack: [2], undo stack: [1]
        XCTAssertEqual(r1, 1, "First redo returns first undone stroke")

        let r2 = stack.redo()  // redo stack: [], undo stack: [1, 2]
        XCTAssertEqual(r2, 2, "Second redo returns second undone stroke")

        XCTAssertFalse(stack.canRedo, "No more items to redo")
        XCTAssertEqual(stack.allActiveIDs, [1, 2], "Both strokes restored to undo stack")
    }

    // MARK: - canUndo / canRedo

    func testCanUndoFalseOnEmpty() {
        let stack = UndoRedoStack()
        XCTAssertFalse(stack.canUndo, "canUndo should be false on empty stack")
    }

    func testCanUndoTrueAfterCommit() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 1)
        XCTAssertTrue(stack.canUndo, "canUndo should be true after commit")
    }

    func testCanRedoFalseInitially() {
        let stack = UndoRedoStack()
        XCTAssertFalse(stack.canRedo, "canRedo should be false initially")
    }

    func testCanRedoFalseAfterNewCommit() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 1)
        _ = stack.undo()
        XCTAssertTrue(stack.canRedo)
        stack.commitStroke(id: 2)
        XCTAssertFalse(stack.canRedo, "canRedo must be false after new commit clears redo stack")
    }

    // MARK: - allActiveIDs

    func testAllActiveIDsEmptyInitially() {
        let stack = UndoRedoStack()
        XCTAssertTrue(stack.allActiveIDs.isEmpty, "allActiveIDs should be empty initially")
    }

    func testAllActiveIDsReflectsUndoStackContents() {
        var stack = UndoRedoStack()
        stack.commitStroke(id: 100)
        stack.commitStroke(id: 200)
        stack.commitStroke(id: 300)
        _ = stack.undo()   // 300 goes to redo

        // allActiveIDs is the undo stack — only [100, 200]
        XCTAssertEqual(stack.allActiveIDs, [100, 200], "allActiveIDs should only include undoStack contents")
    }
}
