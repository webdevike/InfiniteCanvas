import simd
import Foundation

/// Pure-Swift curve fitting utilities for the stroke rendering pipeline.
///
/// `CurveFitter` has no Metal imports and no UIKit dependencies — it is
/// fully testable without a GPU or simulator.
enum CurveFitter {

    /// Fits a centripetal Catmull-Rom spline through all input points.
    ///
    /// The centripetal variant (alpha=0.5) uses non-uniform parameterization
    /// based on the square root of chord length, which prevents cusps and
    /// self-intersections at sharp turns.
    ///
    /// Algorithm: for N input points, phantom endpoints are added by duplicating
    /// the first and last point, giving N+2 points and N-1 spans. Each span
    /// generates `segmentsPerSpan` interpolated samples; the final output
    /// includes the last control point.
    ///
    /// - Parameters:
    ///   - points: Input control points (minimum 2). The spline passes through
    ///             every input point.
    ///   - alpha: Parameterization exponent. 0.5 = centripetal (default).
    ///   - segmentsPerSpan: Interpolated samples per p1–p2 span.
    /// - Returns: Smooth curve samples including all original control points.
    static func catmullRomSpline(
        points: [SIMD2<Double>],
        alpha: Double = 0.5,
        segmentsPerSpan: Int = 10
    ) -> [SIMD2<Double>] {
        guard points.count >= 2 else { return points }

        // Add phantom endpoints: duplicate first and last
        var pts = points
        pts.insert(points[0], at: 0)
        pts.append(points[points.count - 1])
        // pts now has N+2 points, spans: (pts[0],pts[1],pts[2],pts[3]) ... (pts[N-1],pts[N],pts[N+1],pts[N+2])

        var result: [SIMD2<Double>] = []

        // Helper: centripetal knot spacing
        func tj(_ ti: Double, _ pi: SIMD2<Double>, _ pj: SIMD2<Double>) -> Double {
            let d = pj - pi
            let dist = sqrt(d.x * d.x + d.y * d.y)
            return pow(dist, alpha) + ti
        }

        // Iterate over spans — each span covers pts[i+1] to pts[i+2]
        for i in 0..<(pts.count - 3) {
            let p0 = pts[i]
            let p1 = pts[i + 1]
            let p2 = pts[i + 2]
            let p3 = pts[i + 3]

            let t0 = 0.0
            let t1 = tj(t0, p0, p1)
            let t2 = tj(t1, p1, p2)
            let t3 = tj(t2, p2, p3)

            // Avoid division by zero when consecutive points are identical
            guard t1 > t0 + 1e-12, t2 > t1 + 1e-12, t3 > t2 + 1e-12 else {
                result.append(p1)
                continue
            }

            // Sample the p1–p2 span
            for s in 0..<segmentsPerSpan {
                let t = t1 + (t2 - t1) * Double(s) / Double(segmentsPerSpan)

                let a1 = p0 * ((t1 - t) / (t1 - t0)) + p1 * ((t - t0) / (t1 - t0))
                let a2 = p1 * ((t2 - t) / (t2 - t1)) + p2 * ((t - t1) / (t2 - t1))
                let a3 = p2 * ((t3 - t) / (t3 - t2)) + p3 * ((t - t2) / (t3 - t2))

                let b1 = a1 * ((t2 - t) / (t2 - t0)) + a2 * ((t - t0) / (t2 - t0))
                let b2 = a2 * ((t3 - t) / (t3 - t1)) + a3 * ((t - t1) / (t3 - t1))

                let c = b1 * ((t2 - t) / (t2 - t1)) + b2 * ((t - t1) / (t2 - t1))
                result.append(c)
            }
        }

        // Append the final control point (the last p2 = original last point)
        result.append(pts[pts.count - 2])

        return result
    }

    /// Computes the stroke width at a given index based on pressure or velocity.
    ///
    /// - For pencil input: pressure maps linearly to [minWidth, maxWidth].
    ///   Formula: `minWidth + (maxWidth - minWidth) * max(0.1, pressure)`
    /// - For finger input: velocity (distance/time between consecutive points)
    ///   maps inversely to width — fast strokes are narrow, slow strokes are wide.
    ///   500 units/sec → minWidth; 50 units/sec → maxWidth.
    ///   Index 0 (no previous point): returns midpoint of range.
    ///
    /// - Parameters:
    ///   - index: Index into `points` array.
    ///   - points: Full stroke point array.
    ///   - minWidth: Minimum stroke width in canvas units.
    ///   - maxWidth: Maximum stroke width in canvas units.
    /// - Returns: Stroke width at the given index.
    static func strokeWidth(
        at index: Int,
        points: [StrokePoint],
        minWidth: Float = 1.5,
        maxWidth: Float = 12.0
    ) -> Float {
        guard index >= 0, index < points.count else {
            return (minWidth + maxWidth) * 0.5
        }

        let point = points[index]

        switch point.touchType {
        case .pencil:
            // Pressure → width: linear mapping, floor at 0.1 to avoid zero-width strokes
            let pressure = max(0.1, point.pressure)
            return minWidth + (maxWidth - minWidth) * pressure

        case .finger:
            // Index 0: no previous point, use midpoint
            guard index > 0 else {
                return (minWidth + maxWidth) * 0.5
            }

            let prev = points[index - 1]
            let dx = point.x - prev.x
            let dy = point.y - prev.y
            let dist = sqrt(dx * dx + dy * dy)
            let dt = point.timestamp - prev.timestamp

            // Guard against zero or negative time delta
            let velocity: Float
            if dt > 1e-6 {
                velocity = Float(dist / dt)
            } else {
                // Instantaneous — treat as maximum velocity (narrow stroke)
                velocity = 1000.0
            }

            // velocity range: 50 → maxWidth, 500 → minWidth
            // clamp normalized velocity to [0, 1]
            let normalized = min(max((velocity - 50.0) / (500.0 - 50.0), 0.0), 1.0)
            return maxWidth - (maxWidth - minWidth) * normalized
        }
    }
}
