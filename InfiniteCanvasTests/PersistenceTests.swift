import XCTest
@testable import InfiniteCanvas

// MARK: - BLOB Encode/Decode Tests

final class PersistenceTests: XCTestCase {

    // MARK: - BLOB Round-Trip Tests

    func testBlobEncodeDecodeRoundTrip() {
        // Given: a set of stroke points with known (x, y, pressure) values
        let points = [
            StrokePoint(x: 1.5, y: 2.5, timestamp: 0, pressure: 0.3,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 100.0, y: -50.25, timestamp: 1, pressure: 0.75,
                        touchType: .pencil, altitude: .pi / 4, azimuth: .pi),
            StrokePoint(x: 0.0, y: 0.0, timestamp: 2, pressure: 1.0,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]

        // When: we encode then decode
        let data = encodePoints(points)
        let decoded = decodePoints(data)

        // Then: round-trip preserves (x, y, pressure) with zero loss
        XCTAssertEqual(decoded.count, points.count, "Decoded count should match original count")
        for (i, original) in points.enumerated() {
            XCTAssertEqual(decoded[i].x, original.x, accuracy: 1e-15,
                "Point \(i) x mismatch")
            XCTAssertEqual(decoded[i].y, original.y, accuracy: 1e-15,
                "Point \(i) y mismatch")
            XCTAssertEqual(decoded[i].pressure, original.pressure, accuracy: 1e-6,
                "Point \(i) pressure mismatch")
        }
    }

    func testBlobStride20BytesPerPoint() {
        // Given: a single stroke point
        let points = [
            StrokePoint(x: 1.0, y: 2.0, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0)
        ]

        // When: encoded
        let data = encodePoints(points)

        // Then: exactly 20 bytes (Double x + Double y + Float pressure = 8 + 8 + 4)
        XCTAssertEqual(data.count, 20, "Each point must encode to exactly 20 bytes")
    }

    func testBlobEmptyArrayEncoding() {
        // Given: empty points array
        let points: [StrokePoint] = []

        // When: encoded
        let data = encodePoints(points)

        // Then: empty Data
        XCTAssertEqual(data.count, 0, "Empty points should encode to empty Data")

        // And: decodes back to empty
        let decoded = decodePoints(data)
        XCTAssertEqual(decoded.count, 0, "Empty Data should decode to empty array")
    }

    func testBlobMultiplePointsSize() {
        // Given: N stroke points
        let n = 7
        let points = (0..<n).map { i in
            StrokePoint(x: Double(i), y: Double(i) * 2, timestamp: TimeInterval(i),
                        pressure: Float(i) / Float(n), touchType: .finger,
                        altitude: .pi / 2, azimuth: 0)
        }

        // When: encoded
        let data = encodePoints(points)

        // Then: total size = n * 20 bytes
        XCTAssertEqual(data.count, n * 20, "N points must encode to N * 20 bytes")
    }

    func testBlobPreservesExtremeValues() {
        // Given: extreme coordinate values (large canvas positions)
        let points = [
            StrokePoint(x: 2_000_000.0, y: -2_000_000.0, timestamp: 0,
                        pressure: 0.001, touchType: .pencil, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: -1_500_000.5, y: 999_999.9, timestamp: 1,
                        pressure: 0.999, touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]

        let data = encodePoints(points)
        let decoded = decodePoints(data)

        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded[0].x, points[0].x, accuracy: 1e-6)
        XCTAssertEqual(decoded[0].y, points[0].y, accuracy: 1e-6)
        XCTAssertEqual(decoded[1].x, points[1].x, accuracy: 1e-6)
        XCTAssertEqual(decoded[1].y, points[1].y, accuracy: 1e-6)
    }

    // MARK: - DatabaseActor Tests

    func testSaveStrokeReturnsValidRowid() async throws {
        // Given: in-memory database
        let db = try StrokeDatabase(path: ":memory:")

        let points = [
            StrokePoint(x: 0, y: 0, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 10, y: 10, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]

        // When: saving a stroke
        let rowid = try await db.saveStroke(points: points, isEraser: false)

        // Then: rowid is positive
        XCTAssertGreaterThan(rowid, 0, "saveStroke must return a valid positive rowid")
    }

    func testLoadAllStrokesReturnsAllSaved() async throws {
        // Given: in-memory database with 3 strokes saved
        let db = try StrokeDatabase(path: ":memory:")

        let makePoints = { (startX: Double) -> [StrokePoint] in
            [
                StrokePoint(x: startX, y: 0, timestamp: 0, pressure: 0.5,
                            touchType: .finger, altitude: .pi / 2, azimuth: 0),
                StrokePoint(x: startX + 10, y: 10, timestamp: 0.1, pressure: 0.5,
                            touchType: .finger, altitude: .pi / 2, azimuth: 0),
            ]
        }

        _ = try await db.saveStroke(points: makePoints(0), isEraser: false)
        _ = try await db.saveStroke(points: makePoints(100), isEraser: false)
        _ = try await db.saveStroke(points: makePoints(200), isEraser: true)

        // When: loading all strokes
        let all = try await db.loadAllStrokes()

        // Then: all 3 are returned
        XCTAssertEqual(all.count, 3, "loadAllStrokes should return all 3 saved strokes")
    }

    func testLoadAllStrokesInsertionOrder() async throws {
        // Given: 3 strokes saved in order
        let db = try StrokeDatabase(path: ":memory:")

        let ids = try await withThrowingTaskGroup(of: Int64.self, returning: [Int64].self) { _ in
            var result: [Int64] = []
            for i in 0..<3 {
                let pts = [
                    StrokePoint(x: Double(i * 50), y: 0, timestamp: 0, pressure: 0.5,
                                touchType: .finger, altitude: .pi / 2, azimuth: 0),
                    StrokePoint(x: Double(i * 50 + 10), y: 10, timestamp: 0.1, pressure: 0.5,
                                touchType: .finger, altitude: .pi / 2, azimuth: 0),
                ]
                let id = try await db.saveStroke(points: pts, isEraser: false)
                result.append(id)
            }
            return result
        }

        // When: loading all strokes
        let all = try await db.loadAllStrokes()

        // Then: returned in insertion order (ascending id)
        XCTAssertEqual(all.count, 3)
        XCTAssertEqual(all[0].id, ids[0])
        XCTAssertEqual(all[1].id, ids[1])
        XCTAssertEqual(all[2].id, ids[2])
    }

    func testViewportQueryReturnsOverlappingStrokes() async throws {
        // Given: in-memory database with two strokes in different locations
        let db = try StrokeDatabase(path: ":memory:")

        // Stroke A: bounding box roughly (0..10, 0..10)
        let strokeAPoints = [
            StrokePoint(x: 0, y: 0, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 10, y: 10, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]
        let idA = try await db.saveStroke(points: strokeAPoints, isEraser: false)

        // Stroke B: bounding box roughly (200..210, 200..210)
        let strokeBPoints = [
            StrokePoint(x: 200, y: 200, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 210, y: 210, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]
        _ = try await db.saveStroke(points: strokeBPoints, isEraser: false)

        // When: querying viewport around stroke A only
        let viewport = CGRect(x: -5, y: -5, width: 30, height: 30)
        let results = try await db.loadStrokes(in: viewport)

        // Then: only stroke A is returned
        XCTAssertEqual(results.count, 1, "Viewport query should return only the overlapping stroke")
        XCTAssertEqual(results[0].id, idA, "Returned stroke ID should match stroke A")
    }

    func testViewportQueryExcludesNonOverlappingStrokes() async throws {
        // Given: a stroke far outside the query viewport
        let db = try StrokeDatabase(path: ":memory:")

        let farPoints = [
            StrokePoint(x: 5000, y: 5000, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 5010, y: 5010, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]
        _ = try await db.saveStroke(points: farPoints, isEraser: false)

        // When: querying a viewport nowhere near the stroke
        let viewport = CGRect(x: 0, y: 0, width: 100, height: 100)
        let results = try await db.loadStrokes(in: viewport)

        // Then: no results
        XCTAssertEqual(results.count, 0, "Viewport query must not return strokes entirely outside it")
    }

    func testDeleteStrokeRemovesFromLoadAll() async throws {
        // Given: two strokes saved
        let db = try StrokeDatabase(path: ":memory:")

        let pts1 = [
            StrokePoint(x: 0, y: 0, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 10, y: 10, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]
        let pts2 = [
            StrokePoint(x: 100, y: 100, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 110, y: 110, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]
        let id1 = try await db.saveStroke(points: pts1, isEraser: false)
        _ = try await db.saveStroke(points: pts2, isEraser: false)

        // When: deleting stroke 1
        try await db.deleteStroke(id: id1)

        // Then: loadAllStrokes only returns stroke 2
        let all = try await db.loadAllStrokes()
        XCTAssertEqual(all.count, 1, "After delete, only 1 stroke should remain")
        XCTAssertNil(all.first(where: { $0.id == id1 }), "Deleted stroke should not appear in loadAllStrokes")
    }

    func testDeleteStrokeRemovesFromRTree() async throws {
        // Given: a stroke within the viewport
        let db = try StrokeDatabase(path: ":memory:")

        let pts = [
            StrokePoint(x: 5, y: 5, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 15, y: 15, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]
        let id = try await db.saveStroke(points: pts, isEraser: false)

        // Verify it appears in viewport query before delete
        let viewport = CGRect(x: 0, y: 0, width: 50, height: 50)
        let before = try await db.loadStrokes(in: viewport)
        XCTAssertEqual(before.count, 1, "Stroke should appear in viewport before delete")

        // When: deleted
        try await db.deleteStroke(id: id)

        // Then: no longer appears in viewport query (R-tree also cleared)
        let after = try await db.loadStrokes(in: viewport)
        XCTAssertEqual(after.count, 0, "Deleted stroke must not appear in R-tree viewport query")
    }

    func testStrokeRecordBoundingBoxCorrect() async throws {
        // Given: a stroke with known spatial extent
        let db = try StrokeDatabase(path: ":memory:")

        let pts = [
            StrokePoint(x: 10, y: 20, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 50, y: 80, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 30, y: 10, timestamp: 0.2, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]
        _ = try await db.saveStroke(points: pts, isEraser: false)

        let all = try await db.loadAllStrokes()
        XCTAssertEqual(all.count, 1)

        let record = all[0]
        XCTAssertEqual(record.minX, 10.0, accuracy: 0.01, "minX should be 10")
        XCTAssertEqual(record.maxX, 50.0, accuracy: 0.01, "maxX should be 50")
        XCTAssertEqual(record.minY, 10.0, accuracy: 0.01, "minY should be 10")
        XCTAssertEqual(record.maxY, 80.0, accuracy: 0.01, "maxY should be 80")
    }

    func testEraserFlagPreserved() async throws {
        // Given: an eraser stroke saved
        let db = try StrokeDatabase(path: ":memory:")

        let pts = [
            StrokePoint(x: 0, y: 0, timestamp: 0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 10, y: 10, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
        ]
        _ = try await db.saveStroke(points: pts, isEraser: true)

        // When: loaded
        let all = try await db.loadAllStrokes()

        // Then: isEraser flag is preserved
        XCTAssertEqual(all.count, 1)
        XCTAssertTrue(all[0].isEraser, "isEraser flag must be preserved through save/load")
    }

    func testPointsDecodedFromRecord() async throws {
        // Given: a stroke with known points saved
        let db = try StrokeDatabase(path: ":memory:")

        let pts = [
            StrokePoint(x: 1.23, y: 4.56, timestamp: 0, pressure: 0.42,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 7.89, y: 0.11, timestamp: 0.1, pressure: 0.88,
                        touchType: .pencil, altitude: .pi / 2, azimuth: 0),
        ]
        _ = try await db.saveStroke(points: pts, isEraser: false)

        let all = try await db.loadAllStrokes()
        XCTAssertEqual(all.count, 1)

        // When: decoding points from the record's BLOB
        let decoded = decodePoints(all[0].pointsBlob)

        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded[0].x, 1.23, accuracy: 1e-10)
        XCTAssertEqual(decoded[0].y, 4.56, accuracy: 1e-10)
        XCTAssertEqual(decoded[0].pressure, 0.42, accuracy: 1e-6)
        XCTAssertEqual(decoded[1].x, 7.89, accuracy: 1e-10)
        XCTAssertEqual(decoded[1].y, 0.11, accuracy: 1e-10)
        XCTAssertEqual(decoded[1].pressure, 0.88, accuracy: 1e-6)
    }
}
