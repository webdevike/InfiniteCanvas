import simd

/// Namespace for stroke level-of-detail (LOD) operations.
///
/// Provides Ramer-Douglas-Peucker (RDP) simplification and zoom-based
/// bucket classification to reduce point counts at low zoom levels.
enum StrokeLOD {

    /// LOD quality bucket based on the current zoom level.
    enum LODBucket: Equatable {
        /// Full detail — no simplification (zoom >= 0.5).
        case full
        /// Medium simplification (zoom in [0.1, 0.5)).
        case medium
        /// Aggressive simplification (zoom < 0.1).
        case low
    }

    /// Returns the LOD bucket for the given zoom level.
    static func bucket(zoom: Double) -> LODBucket {
        if zoom >= 0.5 { return .full }
        if zoom >= 0.1 { return .medium }
        return .low
    }

    /// Returns the RDP epsilon for a given bucket and zoom level.
    ///
    /// - `.full`:   0.0 (no simplification)
    /// - `.medium`: 2.0 / zoom
    /// - `.low`:    5.0 / zoom
    static func epsilon(for bucket: LODBucket, zoom: Double) -> Double {
        switch bucket {
        case .full:   return 0.0
        case .medium: return 2.0 / zoom
        case .low:    return 5.0 / zoom
        }
    }

    /// Simplifies a polyline using the Ramer-Douglas-Peucker algorithm.
    ///
    /// - Parameters:
    ///   - points: The input point sequence.
    ///   - epsilon: Maximum allowed perpendicular deviation. When 0, all
    ///     points are returned unchanged.
    /// - Returns: A simplified point array that always contains the first
    ///   and last points of the input (when count >= 2).
    static func simplify(points: [SIMD2<Double>], epsilon: Double) -> [SIMD2<Double>] {
        guard points.count > 2 else { return points }
        guard epsilon > 0 else { return points }

        return rdp(points: points, epsilon: epsilon)
    }

    // MARK: - Private

    /// Recursive RDP implementation.
    private static func rdp(points: [SIMD2<Double>], epsilon: Double) -> [SIMD2<Double>] {
        guard points.count > 2 else { return points }

        let start = points.first!
        let end   = points.last!

        // Find the point with the maximum perpendicular distance from the start-end line.
        var maxDistance = 0.0
        var maxIndex    = 0

        for i in 1 ..< points.count - 1 {
            let d = perpendicularDistance(point: points[i], lineStart: start, lineEnd: end)
            if d > maxDistance {
                maxDistance = d
                maxIndex    = i
            }
        }

        if maxDistance > epsilon {
            // Split at the maximum-deviation point and recurse on both halves.
            let left  = rdp(points: Array(points[0 ... maxIndex]),   epsilon: epsilon)
            let right = rdp(points: Array(points[maxIndex...]),       epsilon: epsilon)
            // Merge: drop the duplicate junction point.
            return left.dropLast() + right
        } else {
            // All intermediate points are within epsilon — keep only endpoints.
            return [start, end]
        }
    }

    /// Returns the perpendicular distance from `point` to the infinite line
    /// passing through `lineStart` and `lineEnd`.
    private static func perpendicularDistance(
        point: SIMD2<Double>,
        lineStart: SIMD2<Double>,
        lineEnd: SIMD2<Double>
    ) -> Double {
        let dx = lineEnd.x - lineStart.x
        let dy = lineEnd.y - lineStart.y

        // Degenerate line: start == end — use Euclidean distance to start.
        let lenSq = dx * dx + dy * dy
        if lenSq == 0 {
            let ex = point.x - lineStart.x
            let ey = point.y - lineStart.y
            return (ex * ex + ey * ey).squareRoot()
        }

        // Area of triangle / base length = perpendicular height.
        let numerator = abs(dy * point.x - dx * point.y + lineEnd.x * lineStart.y - lineEnd.y * lineStart.x)
        return numerator / lenSq.squareRoot()
    }
}
