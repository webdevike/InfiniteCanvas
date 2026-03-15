import XCTest
@testable import InfiniteCanvas

final class PerformanceTests: XCTestCase {

    // MARK: - ViewportCuller Tests

    func testViewportCullerVisibleStroke() {
        // Stroke AABB overlaps the viewport center
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let viewportSize = SIMD2<Float>(1000, 1000)
        let visible = ViewportCuller.isVisible(
            strokeMinX: 100, strokeMaxX: 200,
            strokeMinY: 100, strokeMaxY: 200,
            camera: camera, viewportSize: viewportSize
        )
        XCTAssertTrue(visible, "Stroke inside viewport should be visible")
    }

    func testViewportCullerStrokeLeftOfViewport() {
        // Stroke is entirely to the left of viewport (screen x < 0)
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let viewportSize = SIMD2<Float>(1000, 1000)
        let visible = ViewportCuller.isVisible(
            strokeMinX: -300, strokeMaxX: -100,
            strokeMinY: 100, strokeMaxY: 200,
            camera: camera, viewportSize: viewportSize
        )
        XCTAssertFalse(visible, "Stroke entirely left of viewport should be invisible")
    }

    func testViewportCullerStrokeRightOfViewport() {
        // Stroke is entirely to the right of viewport
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let viewportSize = SIMD2<Float>(1000, 1000)
        let visible = ViewportCuller.isVisible(
            strokeMinX: 1100, strokeMaxX: 1300,
            strokeMinY: 100, strokeMaxY: 200,
            camera: camera, viewportSize: viewportSize
        )
        XCTAssertFalse(visible, "Stroke entirely right of viewport should be invisible")
    }

    func testViewportCullerStrokeAboveViewport() {
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let viewportSize = SIMD2<Float>(1000, 1000)
        let visible = ViewportCuller.isVisible(
            strokeMinX: 100, strokeMaxX: 200,
            strokeMinY: -300, strokeMaxY: -100,
            camera: camera, viewportSize: viewportSize
        )
        XCTAssertFalse(visible, "Stroke above viewport should be invisible")
    }

    func testViewportCullerStrokeBelowViewport() {
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let viewportSize = SIMD2<Float>(1000, 1000)
        let visible = ViewportCuller.isVisible(
            strokeMinX: 100, strokeMaxX: 200,
            strokeMinY: 1100, strokeMaxY: 1300,
            camera: camera, viewportSize: viewportSize
        )
        XCTAssertFalse(visible, "Stroke below viewport should be invisible")
    }

    func testViewportCullerSubPixelStrokeCulled() {
        // At very low zoom, the stroke AABB projects to < 1px area
        let camera = Camera(x: 0, y: 0, z: 0.0001)
        let viewportSize = SIMD2<Float>(1000, 1000)
        // Stroke spans 1 world unit — projects to 0.0001px which is sub-pixel
        let visible = ViewportCuller.isVisible(
            strokeMinX: 0, strokeMaxX: 1,
            strokeMinY: 0, strokeMaxY: 1,
            camera: camera, viewportSize: viewportSize
        )
        XCTAssertFalse(visible, "Sub-pixel stroke should be culled")
    }

    func testViewportCullerPartialOverlapVisible() {
        // Stroke partially overlaps the left edge of the viewport
        let camera = Camera(x: 0, y: 0, z: 1.0)
        let viewportSize = SIMD2<Float>(1000, 1000)
        let visible = ViewportCuller.isVisible(
            strokeMinX: -50, strokeMaxX: 50,
            strokeMinY: 100, strokeMaxY: 200,
            camera: camera, viewportSize: viewportSize
        )
        XCTAssertTrue(visible, "Stroke partially overlapping viewport edge should be visible")
    }

    // MARK: - StrokeLOD Tests

    func testStrokeLODSimplifyEpsilonZeroReturnsAll() {
        let points: [SIMD2<Double>] = [
            SIMD2(0, 0), SIMD2(1, 0.5), SIMD2(2, 0), SIMD2(3, 0.5)
        ]
        let result = StrokeLOD.simplify(points: points, epsilon: 0)
        XCTAssertEqual(result.count, points.count, "epsilon=0 should return all points")
    }

    func testStrokeLODSimplifyCollinearReturnsEndpoints() {
        // Perfectly straight line — all middle points can be removed
        let points: [SIMD2<Double>] = [
            SIMD2(0, 0), SIMD2(1, 0), SIMD2(2, 0), SIMD2(3, 0), SIMD2(4, 0)
        ]
        let result = StrokeLOD.simplify(points: points, epsilon: 0.1)
        XCTAssertEqual(result.count, 2, "Collinear points should reduce to endpoints only")
        XCTAssertEqual(result.first, SIMD2(0, 0))
        XCTAssertEqual(result.last, SIMD2(4, 0))
    }

    func testStrokeLODSimplifyPreservesCorners() {
        // Zigzag — corners must be preserved when deviation > epsilon
        let points: [SIMD2<Double>] = [
            SIMD2(0, 0), SIMD2(1, 5), SIMD2(2, 0), SIMD2(3, 5), SIMD2(4, 0)
        ]
        let result = StrokeLOD.simplify(points: points, epsilon: 1.0)
        // All points should survive because zigzag deviation is large
        XCTAssertGreaterThan(result.count, 2, "Zigzag corners should be preserved")
    }

    func testStrokeLODSimplifyAlwaysPreservesFirstAndLast() {
        let points: [SIMD2<Double>] = [
            SIMD2(0, 0), SIMD2(1, 100), SIMD2(2, 0)
        ]
        let result = StrokeLOD.simplify(points: points, epsilon: 0.1)
        XCTAssertEqual(result.first, SIMD2(0, 0), "First point must always be preserved")
        XCTAssertEqual(result.last, SIMD2(2, 0), "Last point must always be preserved")
    }

    func testStrokeLODSimplifyTwoPointsUnchanged() {
        let points: [SIMD2<Double>] = [SIMD2(0, 0), SIMD2(1, 1)]
        let result = StrokeLOD.simplify(points: points, epsilon: 10.0)
        XCTAssertEqual(result.count, 2, "Two points should be returned unchanged")
    }

    func testStrokeLODSimplifyOnePointUnchanged() {
        let points: [SIMD2<Double>] = [SIMD2(0, 0)]
        let result = StrokeLOD.simplify(points: points, epsilon: 10.0)
        XCTAssertEqual(result.count, 1)
    }

    func testStrokeLODBucketFull() {
        XCTAssertEqual(StrokeLOD.bucket(zoom: 1.0), .full)
        XCTAssertEqual(StrokeLOD.bucket(zoom: 0.5), .full)
        XCTAssertEqual(StrokeLOD.bucket(zoom: 2.0), .full)
    }

    func testStrokeLODBucketMedium() {
        XCTAssertEqual(StrokeLOD.bucket(zoom: 0.4), .medium)
        XCTAssertEqual(StrokeLOD.bucket(zoom: 0.1), .medium)
    }

    func testStrokeLODBucketLow() {
        XCTAssertEqual(StrokeLOD.bucket(zoom: 0.09), .low)
        XCTAssertEqual(StrokeLOD.bucket(zoom: 0.01), .low)
    }

    func testStrokeLODEpsilonFull() {
        let eps = StrokeLOD.epsilon(for: .full, zoom: 1.0)
        XCTAssertEqual(eps, 0.0, "Full bucket should have epsilon=0 (no simplification)")
    }

    func testStrokeLODEpsilonMedium() {
        let zoom = 0.2
        let eps = StrokeLOD.epsilon(for: .medium, zoom: zoom)
        XCTAssertEqual(eps, 2.0 / zoom, accuracy: 1e-10, "Medium epsilon should be 2/zoom")
    }

    func testStrokeLODEpsilonLow() {
        let zoom = 0.05
        let eps = StrokeLOD.epsilon(for: .low, zoom: zoom)
        XCTAssertEqual(eps, 5.0 / zoom, accuracy: 1e-10, "Low epsilon should be 5/zoom")
    }

    // MARK: - TileCache Tests

    func testTileCacheGetMissingKeyReturnsNil() {
        let cache = TileCache<Int>(maxTiles: 10)
        XCTAssertNil(cache.get(TileID(x: 0, y: 0)), "Missing key should return nil")
    }

    func testTileCacheSetAndGet() {
        let cache = TileCache<Int>(maxTiles: 10)
        let key = TileID(x: 1, y: 2)
        cache.set(key, value: 42)
        XCTAssertEqual(cache.get(key), 42, "Stored value should be retrievable")
    }

    func testTileCacheLRUEviction() {
        let cache = TileCache<Int>(maxTiles: 3)
        let key1 = TileID(x: 0, y: 0)
        let key2 = TileID(x: 1, y: 0)
        let key3 = TileID(x: 2, y: 0)
        let key4 = TileID(x: 3, y: 0)

        cache.set(key1, value: 1)
        cache.set(key2, value: 2)
        cache.set(key3, value: 3)
        // Adding key4 should evict key1 (least recently used)
        cache.set(key4, value: 4)

        XCTAssertNil(cache.get(key1), "LRU entry (key1) should have been evicted")
        XCTAssertEqual(cache.get(key2), 2)
        XCTAssertEqual(cache.get(key3), 3)
        XCTAssertEqual(cache.get(key4), 4)
    }

    func testTileCacheAccessMovesToMRU() {
        let cache = TileCache<Int>(maxTiles: 3)
        let key1 = TileID(x: 0, y: 0)
        let key2 = TileID(x: 1, y: 0)
        let key3 = TileID(x: 2, y: 0)
        let key4 = TileID(x: 3, y: 0)

        cache.set(key1, value: 1)
        cache.set(key2, value: 2)
        cache.set(key3, value: 3)
        // Access key1 to make it MRU — key2 becomes LRU
        _ = cache.get(key1)
        // Adding key4 should now evict key2
        cache.set(key4, value: 4)

        XCTAssertNil(cache.get(key2), "LRU entry (key2) should have been evicted after key1 was accessed")
        XCTAssertEqual(cache.get(key1), 1, "key1 (recently accessed) should survive eviction")
        XCTAssertEqual(cache.get(key3), 3)
        XCTAssertEqual(cache.get(key4), 4)
    }
}
