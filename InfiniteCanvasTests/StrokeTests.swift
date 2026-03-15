import XCTest
import simd
@testable import InfiniteCanvas

final class StrokeTests: XCTestCase {

    // MARK: - CurveFitter Tests

    func testCatmullRomPassesThroughControlPoints() {
        // Given: 5 control points forming a curve
        let pts: [SIMD2<Double>] = [
            SIMD2(0, 0),
            SIMD2(10, 5),
            SIMD2(20, 0),
            SIMD2(30, -5),
            SIMD2(40, 0)
        ]

        let result = CurveFitter.catmullRomSpline(points: pts)

        // The spline must pass through every control point (within epsilon)
        for controlPt in pts {
            let closest = result.min(by: {
                let da = $0 - controlPt
                let db = $1 - controlPt
                return (da.x*da.x + da.y*da.y) < (db.x*db.x + db.y*db.y)
            })
            XCTAssertNotNil(closest, "Expected at least one output point near \(controlPt)")
            if let closest = closest {
                let d = closest - controlPt
                let dist = sqrt(d.x*d.x + d.y*d.y)
                XCTAssertLessThan(dist, 0.001,
                    "Control point \(controlPt) not found in spline output (closest: \(closest), dist: \(dist))")
            }
        }
    }

    func testCatmullRomNoCusps() {
        // Given: 4 points forming a sharp 90-degree turn
        let pts: [SIMD2<Double>] = [
            SIMD2(0, 0),
            SIMD2(10, 0),
            SIMD2(10, 10),
            SIMD2(20, 10)
        ]

        let result = CurveFitter.catmullRomSpline(points: pts)

        XCTAssertGreaterThan(result.count, 2, "Expected multiple output points")

        // Check that consecutive segment vectors never have a strong reversal
        // (no backward movement / cusps). A reversal is detected when the dot
        // product of consecutive segments is strongly negative (< -0.5).
        for i in 1..<(result.count - 1) {
            let seg1 = result[i] - result[i - 1]
            let seg2 = result[i + 1] - result[i]
            let len1 = sqrt(seg1.x*seg1.x + seg1.y*seg1.y)
            let len2 = sqrt(seg2.x*seg2.x + seg2.y*seg2.y)
            guard len1 > 1e-9, len2 > 1e-9 else { continue }
            let dot = (seg1.x*seg2.x + seg1.y*seg2.y) / (len1 * len2)
            XCTAssertGreaterThan(dot, -0.5,
                "Cusp detected at index \(i): dot product \(dot) is too negative")
        }
    }

    func testPressureMapsToWidth() {
        // Given: StrokePoints (pencil type) with pressure 0.1, 0.5, 1.0
        let minWidth: Float = 1.5
        let maxWidth: Float = 12.0

        let makePoint = { (pressure: Float) -> StrokePoint in
            StrokePoint(x: 0, y: 0, timestamp: 0, pressure: pressure,
                        touchType: .pencil, altitude: .pi / 2, azimuth: 0)
        }

        let points = [
            makePoint(0.1),
            makePoint(0.5),
            makePoint(1.0)
        ]

        let width01 = CurveFitter.strokeWidth(at: 0, points: points, minWidth: minWidth, maxWidth: maxWidth)
        let width05 = CurveFitter.strokeWidth(at: 1, points: points, minWidth: minWidth, maxWidth: maxWidth)
        let width10 = CurveFitter.strokeWidth(at: 2, points: points, minWidth: minWidth, maxWidth: maxWidth)

        // Width must be within [minWidth, maxWidth]
        XCTAssertGreaterThanOrEqual(width01, minWidth, "pressure=0.1 width below minWidth")
        XCTAssertLessThanOrEqual(width01, maxWidth, "pressure=0.1 width above maxWidth")
        XCTAssertGreaterThanOrEqual(width10, minWidth, "pressure=1.0 width below minWidth")
        XCTAssertLessThanOrEqual(width10, maxWidth, "pressure=1.0 width above maxWidth")

        // Higher pressure → wider stroke
        XCTAssertLessThan(width01, width05, "pressure=0.1 should give narrower stroke than 0.5")
        XCTAssertLessThan(width05, width10, "pressure=0.5 should give narrower stroke than 1.0")

        // pressure=0.1 should be near minWidth; pressure=1.0 should be near maxWidth
        XCTAssertLessThan(width01, (minWidth + maxWidth) / 2,
            "pressure=0.1 should produce a width in the lower half of range")
        XCTAssertGreaterThan(width10, (minWidth + maxWidth) / 2,
            "pressure=1.0 should produce a width in the upper half of range")
    }

    func testVelocityMapsToWidth() {
        // Given: finger touch points — slow (close together) vs fast (far apart)
        let minWidth: Float = 1.5
        let maxWidth: Float = 12.0

        // Slow: 5 units in 0.1 seconds = 50 units/sec
        let slowPoints: [StrokePoint] = [
            StrokePoint(x: 0, y: 0, timestamp: 0.0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 5, y: 0, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0)
        ]

        // Fast: 500 units in 0.1 seconds = 5000 units/sec
        let fastPoints: [StrokePoint] = [
            StrokePoint(x: 0, y: 0, timestamp: 0.0, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0),
            StrokePoint(x: 500, y: 0, timestamp: 0.1, pressure: 0.5,
                        touchType: .finger, altitude: .pi / 2, azimuth: 0)
        ]

        let slowWidth = CurveFitter.strokeWidth(at: 1, points: slowPoints, minWidth: minWidth, maxWidth: maxWidth)
        let fastWidth = CurveFitter.strokeWidth(at: 1, points: fastPoints, minWidth: minWidth, maxWidth: maxWidth)

        // Fast movement → narrower stroke; slow movement → wider stroke
        XCTAssertGreaterThan(slowWidth, fastWidth,
            "Slow velocity should produce wider stroke than fast velocity")

        // Both must be in range
        XCTAssertGreaterThanOrEqual(slowWidth, minWidth)
        XCTAssertLessThanOrEqual(slowWidth, maxWidth)
        XCTAssertGreaterThanOrEqual(fastWidth, minWidth)
        XCTAssertLessThanOrEqual(fastWidth, maxWidth)
    }

    // MARK: - MeshGenerator Tests

    func testTriangleStripVertexCount() {
        // Given: 5 smooth curve points with uniform width
        let pts: [SIMD2<Double>] = [
            SIMD2(0, 0),
            SIMD2(10, 0),
            SIMD2(20, 0),
            SIMD2(30, 0),
            SIMD2(40, 0)
        ]
        let widths: [Float] = Array(repeating: 4.0, count: pts.count)
        let camera = Camera(x: 0, y: 0, z: 1)
        let color = SIMD4<Float>(0, 0, 0, 1)

        let vertices = MeshGenerator.buildMesh(points: pts, widths: widths, camera: camera, color: color)

        // Strip portion: for N points, N-1 quads, each quad is 2 triangles (6 vertices).
        // (N-1) * 6 = 4 * 6 = 24 strip vertices
        let expectedStripVertices = (pts.count - 1) * 6
        // Caps: 10 fan triangles × 3 vertices × 2 caps = 60
        let expectedCapVertices = 10 * 3 * 2
        let expectedTotal = expectedStripVertices + expectedCapVertices
        XCTAssertEqual(vertices.count, expectedTotal,
            "Expected \(expectedTotal) vertices (strip=\(expectedStripVertices), caps=\(expectedCapVertices)), got \(vertices.count)")
    }

    func testRoundCapsPresent() {
        // Given: minimum 2-point stroke
        let pts: [SIMD2<Double>] = [SIMD2(0, 0), SIMD2(10, 0)]
        let widths: [Float] = [4.0, 4.0]
        let camera = Camera(x: 0, y: 0, z: 1)
        let color = SIMD4<Float>(0, 0, 0, 1)

        let vertices = MeshGenerator.buildMesh(points: pts, widths: widths, camera: camera, color: color)

        // Strip: (2-1) * 6 = 6 vertices; 2 caps: 60 vertices; total = 66
        // The test verifies caps exist by checking total > strip-only count
        let stripOnly = (pts.count - 1) * 6
        XCTAssertGreaterThan(vertices.count, stripOnly,
            "Expected round cap vertices in addition to strip vertices")

        // Verify caps: 10 segments × 3 vertices × 2 caps = 60
        let expectedCapVertices = 10 * 3 * 2
        let expectedTotal = stripOnly + expectedCapVertices
        XCTAssertEqual(vertices.count, expectedTotal,
            "Expected \(expectedTotal) total vertices for 2-point stroke, got \(vertices.count)")
    }

    func testMiterLimitBevelFallback() {
        // Given: 3 points forming a very sharp reversal (near-180-degree turn)
        // This forces the miter calculation to exceed the miter limit → bevel
        let pts: [SIMD2<Double>] = [
            SIMD2(0, 0),
            SIMD2(10, 0),
            SIMD2(9.5, 0.001)  // almost reverses back — extremely sharp angle
        ]
        let widths: [Float] = [4.0, 4.0, 4.0]
        let camera = Camera(x: 0, y: 0, z: 1)
        let color = SIMD4<Float>(0, 0, 0, 1)

        let vertices = MeshGenerator.buildMesh(points: pts, widths: widths, camera: camera, color: color)

        // With bevel: interior join emits 4 vertices instead of 2, so total is higher.
        // Strip without bevel: (N-1)*6 = 12 vertices (no caps, just strip)
        // With bevel at join: the interior point gets 4 vertices instead of 2,
        // meaning 2 additional vertices exist in the strip portion.
        // We verify the mesh is non-empty and has a reasonable count.
        XCTAssertGreaterThan(vertices.count, 0, "Expected non-empty mesh for sharp angle")

        // The bevel fallback adds extra vertices at the join point.
        // Miter-only (N-1)*6 + 60 caps = 12 + 60 = 72
        // Bevel adds more vertices — total should exceed 72.
        // Actually with bevel the strip quads get more vertices:
        // We'll verify count > miter-only equivalent
        let miterOnlyCount = (pts.count - 1) * 6 + 10 * 3 * 2
        XCTAssertGreaterThan(vertices.count, miterOnlyCount,
            "Bevel fallback should produce more vertices than miter-only at this sharp angle")
    }

    func testMiterWithinLimit() {
        // Given: 3 points forming a 90-degree angle — miter should stay within limit
        let pts: [SIMD2<Double>] = [
            SIMD2(0, 0),
            SIMD2(10, 0),
            SIMD2(10, 10)
        ]
        let widths: [Float] = [4.0, 4.0, 4.0]
        let miterLimit: Float = 4.0
        let halfWidth: Float = 2.0  // half of width 4.0

        let camera = Camera(x: 0, y: 0, z: 1)
        let color = SIMD4<Float>(0, 0, 0, 1)

        let vertices = MeshGenerator.buildMesh(points: pts, widths: widths, camera: camera, color: color)

        XCTAssertGreaterThan(vertices.count, 0, "Expected non-empty mesh for 90-degree angle")

        // At 90 degrees, miter extension = halfWidth / sin(45°) ≈ 2.83
        // miterLimit * halfWidth = 4.0 * 2.0 = 8.0
        // 2.83 < 8.0, so miter join should be used (not bevel)
        // Miter produces 2 vertices at the join; bevel produces 4.
        // Strip vertex count for miter-only case: (N-1)*6 + caps = 12 + 60 = 72
        // Bevel would produce more. So if we get exactly 72, it's miter.
        let expectedMiterCount = (pts.count - 1) * 6 + 10 * 3 * 2
        XCTAssertEqual(vertices.count, expectedMiterCount,
            "90-degree angle should use miter join, giving \(expectedMiterCount) vertices, got \(vertices.count)")

        // Verify miter extension doesn't exceed limit: check vertex positions
        // The miter vertex at the join should not be farther than miterLimit * halfWidth
        // from the join center point. Center of join is at (10, 0) in canvas space,
        // which is (10, 0) in GPU space with camera at origin.
        let joinCenter = SIMD2<Float>(10.0, 0.0)
        let maxAllowedDist = miterLimit * halfWidth

        // Find vertices near the join point (within reasonable range)
        let capVertexCount = 10 * 3 * 2
        let stripVertices = Array(vertices[capVertexCount...]) // strip comes after caps

        for v in stripVertices {
            let d = v.position - joinCenter
            let dist = sqrt(d.x*d.x + d.y*d.y)
            if dist < maxAllowedDist * 3 {  // only check vertices near the join
                XCTAssertLessThanOrEqual(dist, maxAllowedDist + 0.001,
                    "Miter vertex at \(v.position) exceeds miter limit distance \(maxAllowedDist) from join center")
            }
        }
    }
}
