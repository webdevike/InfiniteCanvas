import XCTest
@testable import InfiniteCanvas

final class InputHandlerTests: XCTestCase {

    // MARK: - Helpers

    private func makeSample(
        x: CGFloat = 0, y: CGFloat = 0,
        timestamp: TimeInterval = 0,
        force: Float = 0.5,
        touchType: StrokePoint.TouchType = .finger,
        altitude: Double = .pi / 2,
        azimuth: Double = 0.0
    ) -> RawTouchSample {
        RawTouchSample(
            screenX: x, screenY: y,
            timestamp: timestamp,
            force: force,
            touchType: touchType,
            altitude: altitude,
            azimuth: azimuth
        )
    }

    private func makeHandler(cameraX: Double = 0, cameraY: Double = 0, zoom: Double = 1.0) -> InputHandler {
        InputHandler(camera: Camera(x: cameraX, y: cameraY, z: zoom))
    }

    // MARK: - Tests

    /// INPT-01: Single-finger touch sample produces drawing StrokePoints in canvas coordinates.
    func testSingleFingerProducesDrawingPoints() {
        let handler = makeHandler()

        let beganSample = makeSample(x: 10, y: 20)
        handler.touchesBegan(sample: beganSample, allTouchCount: 1)

        let movedSample = makeSample(x: 30, y: 40)
        handler.touchesMoved(coalescedSamples: [movedSample], predictedSamples: [])

        XCTAssertEqual(handler.committedPoints.count, 2, "Should have began + moved point")

        // Camera is identity (x:0, y:0, z:1), so canvas == screen
        XCTAssertEqual(handler.committedPoints[0].x, 10.0, accuracy: 0.001)
        XCTAssertEqual(handler.committedPoints[0].y, 20.0, accuracy: 0.001)
        XCTAssertEqual(handler.committedPoints[1].x, 30.0, accuracy: 0.001)
        XCTAssertEqual(handler.committedPoints[1].y, 40.0, accuracy: 0.001)
    }

    /// INPT-02: Two-finger touch produces no drawing points (navigation gesture).
    func testTwoFingerProducesNoDrawingPoints() {
        let handler = makeHandler()

        handler.touchesBegan(sample: makeSample(), allTouchCount: 2)
        XCTAssertTrue(handler.committedPoints.isEmpty, "Two-finger began should produce no drawing points")

        handler.touchesMoved(coalescedSamples: [makeSample(x: 10, y: 10)], predictedSamples: [])
        XCTAssertTrue(handler.committedPoints.isEmpty, "Two-finger moved should produce no drawing points")
    }

    /// INPT-03: Gesture type locks — second finger during drawing cancels the stroke.
    func testGestureTypeLockImmutable() {
        let handler = makeHandler()

        // Start a single-finger drawing stroke
        handler.touchesBegan(sample: makeSample(x: 5, y: 5), allTouchCount: 1)
        XCTAssertEqual(handler.committedPoints.count, 1, "Should have one drawing point after single-finger began")

        // Second finger arrives mid-stroke
        handler.touchesBegan(sample: makeSample(x: 50, y: 50), allTouchCount: 2)
        XCTAssertTrue(handler.committedPoints.isEmpty, "Committed points should be cleared when second finger cancels stroke")

        // Subsequent move should produce no drawing points
        handler.touchesMoved(coalescedSamples: [makeSample(x: 100, y: 100)], predictedSamples: [])
        XCTAssertTrue(handler.committedPoints.isEmpty, "After cancellation, touchesMoved should produce no drawing points")
    }

    /// INPT-04: Apple Pencil bypasses disambiguation — draws immediately.
    func testPencilBypassesDisambiguation() {
        let handler = makeHandler()

        let pencilSample = makeSample(x: 20, y: 30, touchType: .pencil)
        handler.touchesBegan(sample: pencilSample, allTouchCount: 1)

        XCTAssertEqual(handler.committedPoints.count, 1, "Pencil began should immediately produce a drawing point")
        XCTAssertEqual(handler.committedPoints[0].touchType, .pencil)
    }

    /// INPT-05: All coalesced touch samples appear in committedPoints.
    func testCoalescedTouchesAllCaptured() {
        let handler = makeHandler()

        handler.touchesBegan(sample: makeSample(), allTouchCount: 1)
        let initialCount = handler.committedPoints.count // 1 (began)

        let coalesced = [
            makeSample(x: 1, y: 1, timestamp: 1),
            makeSample(x: 2, y: 2, timestamp: 2),
            makeSample(x: 3, y: 3, timestamp: 3),
            makeSample(x: 4, y: 4, timestamp: 4),
        ]
        handler.touchesMoved(coalescedSamples: coalesced, predictedSamples: [])

        XCTAssertEqual(handler.committedPoints.count, initialCount + 4, "All 4 coalesced samples should appear in committedPoints")
    }

    /// INPT-06: Predicted touches populate a separate predictedPoints buffer.
    func testPredictedTouchesPopulatedSeparately() {
        let handler = makeHandler()

        handler.touchesBegan(sample: makeSample(), allTouchCount: 1)

        let predicted = [
            makeSample(x: 10, y: 10, timestamp: 0.1),
            makeSample(x: 20, y: 20, timestamp: 0.2),
        ]
        handler.touchesMoved(coalescedSamples: [], predictedSamples: predicted)

        XCTAssertEqual(handler.predictedPoints.count, 2, "predictedPoints should contain 2 predicted samples")
        // Verify they are separate from committed
        XCTAssertEqual(handler.committedPoints.count, 1, "committedPoints should only have the began point")
    }

    /// INPT-07: Predicted buffer is fully replaced (not appended) each frame.
    func testPredictedTouchesReplacedNotAppended() {
        let handler = makeHandler()

        handler.touchesBegan(sample: makeSample(), allTouchCount: 1)

        // First frame: 2 predicted
        handler.touchesMoved(
            coalescedSamples: [],
            predictedSamples: [makeSample(timestamp: 0.1), makeSample(timestamp: 0.2)]
        )
        XCTAssertEqual(handler.predictedPoints.count, 2)

        // Second frame: 3 predicted — should replace the 2, not append
        handler.touchesMoved(
            coalescedSamples: [],
            predictedSamples: [makeSample(timestamp: 0.3), makeSample(timestamp: 0.4), makeSample(timestamp: 0.5)]
        )
        XCTAssertEqual(handler.predictedPoints.count, 3, "predictedPoints should be 3 (replaced), not 5 (appended)")
    }

    /// INPT-07 (coordinate): Canvas coordinate conversion uses Camera.screenToCanvas().
    func testCoordinateConversionUsesCamera() {
        // Camera at x:100, y:200, z:2.0
        // screenToCanvas formula: canvas = screen / zoom + origin
        // screen (50, 60) => canvas.x = 50/2 + 100 = 125, canvas.y = 60/2 + 200 = 230
        let handler = makeHandler(cameraX: 100, cameraY: 200, zoom: 2.0)

        let sample = makeSample(x: 50, y: 60)
        handler.touchesBegan(sample: sample, allTouchCount: 1)

        XCTAssertEqual(handler.committedPoints.count, 1)
        XCTAssertEqual(handler.committedPoints[0].x, 125.0, accuracy: 0.001,
                       "canvas.x should be screen.x / zoom + camera.x = 50/2 + 100 = 125")
        XCTAssertEqual(handler.committedPoints[0].y, 230.0, accuracy: 0.001,
                       "canvas.y should be screen.y / zoom + camera.y = 60/2 + 200 = 230")
    }
}
