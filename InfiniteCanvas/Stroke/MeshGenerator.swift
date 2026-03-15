import simd
import Foundation

/// Pure-Swift triangle mesh builder for the stroke rendering pipeline.
///
/// `MeshGenerator` converts a smooth curve (from `CurveFitter`) into a flat
/// `[StrokeVertex]` array using `.triangle` primitive topology throughout.
/// This avoids multi-draw-call complexity at the cost of slightly more vertices
/// compared to a triangle strip; Phase 4 can optimize.
///
/// Output layout (all using `.triangle` primitive type):
///   1. Start cap fan triangles (10 segments × 3 vertices = 30)
///   2. End cap fan triangles   (10 segments × 3 vertices = 30)
///   3. Strip quads             ((N-1) quads × 6 vertices each)
///   4. Bevel triangles         (2 triangles × 3 vertices per bevel join)
///
/// `MeshGenerator` has no Metal imports — it is fully testable without a GPU.
enum MeshGenerator {

    private static let miterLimit: Float = 4.0
    private static let fanCount: Int = 10

    /// Per-point join offsets computed during mesh generation.
    private struct PointOffsets {
        /// Primary left/right vertices for this point (miter or outgoing bevel normal).
        var left: SIMD2<Float>
        var right: SIMD2<Float>
        /// Incoming bevel pair: vertices using the previous segment's normal.
        /// Non-nil only when a bevel fallback is active at this interior join.
        var bevelPrev: (SIMD2<Float>, SIMD2<Float>)?
        /// Outgoing bevel pair: vertices using the current segment's normal.
        /// Non-nil only when a bevel fallback is active at this interior join.
        var bevelCurr: (SIMD2<Float>, SIMD2<Float>)?
    }

    /// Builds a triangle mesh from a smoothed curve.
    ///
    /// - Parameters:
    ///   - points: Smoothed curve points (minimum 2). From `CurveFitter`.
    ///   - widths: Stroke width at each point. Must have same count as `points`.
    ///   - camera: Current camera for Double→Float camera-relative conversion.
    ///   - color: Premultiplied RGBA color for all vertices.
    /// - Returns: Flat `[StrokeVertex]` array with `.triangle` primitive topology.
    ///   Includes round caps at start and end, with miter/bevel joins at interior points.
    static func buildMesh(
        points: [SIMD2<Double>],
        widths: [Float],
        camera: Camera,
        color: SIMD4<Float>
    ) -> [StrokeVertex] {
        guard points.count >= 2 else { return [] }

        var vertices: [StrokeVertex] = []

        // MARK: - Helpers

        /// Double → Float camera-relative conversion (the Double→Float GPU boundary).
        func toGPU(_ p: SIMD2<Double>) -> SIMD2<Float> {
            let rel = p - SIMD2<Double>(camera.x, camera.y)
            return SIMD2<Float>(Float(rel.x * camera.z), Float(rel.y * camera.z))
        }

        /// Unit perpendicular normal (rotated 90° CCW from direction).
        func perp(_ d: SIMD2<Double>) -> SIMD2<Double> {
            let len = sqrt(d.x * d.x + d.y * d.y)
            guard len > 1e-12 else { return SIMD2<Double>(0, 1) }
            return SIMD2<Double>(-d.y / len, d.x / len)
        }

        // MARK: - Build per-point strip offsets

        // For each point, compute left (+) and right (-) offset vertices.
        // At interior joins, choose miter or bevel based on miter limit.

        var offsets: [PointOffsets] = []
        offsets.reserveCapacity(points.count)

        for i in 0..<points.count {
            let hw = widths[i] * 0.5
            let gpu = toGPU(points[i])

            // Current segment's normal (from this point toward the next, or from prev at last point)
            let currN: SIMD2<Double>
            if i < points.count - 1 {
                currN = perp(points[i + 1] - points[i])
            } else {
                currN = perp(points[i] - points[i - 1])
            }

            if i == 0 || i == points.count - 1 {
                // Endpoints: simple perpendicular offsets, no join geometry
                let nF = SIMD2<Float>(Float(currN.x) * hw, Float(currN.y) * hw)
                offsets.append(PointOffsets(
                    left:     gpu + nF,
                    right:    gpu - nF,
                    bevelPrev: nil,
                    bevelCurr: nil
                ))
            } else {
                // Interior join: compute miter between previous and current segment normals
                let prevN = perp(points[i] - points[i - 1])
                let miterDir = prevN + currN
                let miterLenSq = miterDir.x * miterDir.x + miterDir.y * miterDir.y

                if miterLenSq > 1e-12 {
                    // miterExt = halfWidth / sin(halfAngle) = 2*halfWidth / |miterDir|²  (unnormalized)
                    let miterExt = Float(2.0 * Double(hw) / miterLenSq)

                    if miterExt > miterLimit * hw {
                        // Bevel fallback: two pairs of offset vertices at this join
                        let prevNF = SIMD2<Float>(Float(prevN.x) * hw, Float(prevN.y) * hw)
                        let currNF = SIMD2<Float>(Float(currN.x) * hw, Float(currN.y) * hw)
                        offsets.append(PointOffsets(
                            left:      gpu + currNF,
                            right:     gpu - currNF,
                            bevelPrev: (gpu + prevNF, gpu - prevNF),
                            bevelCurr: (gpu + currNF, gpu - currNF)
                        ))
                    } else {
                        // Miter join: single pair of miter-offset vertices
                        let miterScale = miterExt / Float(sqrt(miterLenSq))
                        let miterVecF = SIMD2<Float>(Float(miterDir.x) * miterScale,
                                                    Float(miterDir.y) * miterScale)
                        offsets.append(PointOffsets(
                            left:      gpu + miterVecF,
                            right:     gpu - miterVecF,
                            bevelPrev: nil,
                            bevelCurr: nil
                        ))
                    }
                } else {
                    // Degenerate (antiparallel normals, collinear): perpendicular fallback
                    let nF = SIMD2<Float>(Float(currN.x) * hw, Float(currN.y) * hw)
                    offsets.append(PointOffsets(
                        left:      gpu + nF,
                        right:     gpu - nF,
                        bevelPrev: nil,
                        bevelCurr: nil
                    ))
                }
            }
        }

        // MARK: - Round Caps

        // Start cap: sweeps the half-circle at the stroke start
        let startN = perp(points[1] - points[0])
        let startNAngle = atan2(startN.y, startN.x)
        let startCenter = toGPU(points[0])
        let startHW = widths[0] * 0.5
        for i in 0..<fanCount {
            let a0 = Double(i)     / Double(fanCount) * .pi + startNAngle
            let a1 = Double(i + 1) / Double(fanCount) * .pi + startNAngle
            let v0 = SIMD2<Float>(Float(cos(a0)) * startHW, Float(sin(a0)) * startHW)
            let v1 = SIMD2<Float>(Float(cos(a1)) * startHW, Float(sin(a1)) * startHW)
            vertices.append(StrokeVertex(position: startCenter,      color: color))
            vertices.append(StrokeVertex(position: startCenter + v0, color: color))
            vertices.append(StrokeVertex(position: startCenter + v1, color: color))
        }

        // End cap: sweeps the half-circle at the stroke end (flipped direction)
        let n = points.count
        let endN = perp(points[n - 1] - points[n - 2])
        let endNAngle = atan2(endN.y, endN.x)
        let endCenter = toGPU(points[n - 1])
        let endHW = widths[n - 1] * 0.5
        for i in 0..<fanCount {
            let a0 = .pi - Double(i)     / Double(fanCount) * .pi + endNAngle
            let a1 = .pi - Double(i + 1) / Double(fanCount) * .pi + endNAngle
            let v0 = SIMD2<Float>(Float(cos(a0)) * endHW, Float(sin(a0)) * endHW)
            let v1 = SIMD2<Float>(Float(cos(a1)) * endHW, Float(sin(a1)) * endHW)
            vertices.append(StrokeVertex(position: endCenter,      color: color))
            vertices.append(StrokeVertex(position: endCenter + v0, color: color))
            vertices.append(StrokeVertex(position: endCenter + v1, color: color))
        }

        // MARK: - Strip Quads

        // For each segment between consecutive points, emit 2 triangles (6 vertices).
        for i in 0..<(points.count - 1) {
            // Determine left/right at start of this segment
            let startLeft:  SIMD2<Float>
            let startRight: SIMD2<Float>

            if i == 0 {
                startLeft  = offsets[0].left
                startRight = offsets[0].right
            } else if let bc = offsets[i].bevelCurr {
                // Interior start of segment uses outgoing bevel normal
                startLeft  = bc.0
                startRight = bc.1
            } else {
                startLeft  = offsets[i].left
                startRight = offsets[i].right
            }

            // Determine left/right at end of this segment
            let endLeft:  SIMD2<Float>
            let endRight: SIMD2<Float>

            if i == points.count - 2 {
                endLeft  = offsets[i + 1].left
                endRight = offsets[i + 1].right
            } else if let bp = offsets[i + 1].bevelPrev {
                // Interior end of segment uses incoming bevel normal
                endLeft  = bp.0
                endRight = bp.1
            } else {
                endLeft  = offsets[i + 1].left
                endRight = offsets[i + 1].right
            }

            // Triangle 1: top-left, top-right, bottom-left
            vertices.append(StrokeVertex(position: startLeft,  color: color))
            vertices.append(StrokeVertex(position: startRight, color: color))
            vertices.append(StrokeVertex(position: endLeft,    color: color))

            // Triangle 2: top-right, bottom-right, bottom-left
            vertices.append(StrokeVertex(position: startRight, color: color))
            vertices.append(StrokeVertex(position: endRight,   color: color))
            vertices.append(StrokeVertex(position: endLeft,    color: color))
        }

        // MARK: - Bevel Fill Triangles

        // For each bevel join, fill the gap between the incoming and outgoing normals
        // with 2 triangles (6 vertices): one for each side of the stroke.
        for i in 1..<(points.count - 1) {
            guard let bevelPrev = offsets[i].bevelPrev,
                  let bevelCurr = offsets[i].bevelCurr else { continue }

            let center = toGPU(points[i])

            // Fill triangle on the left side: center, incoming-left, outgoing-left
            vertices.append(StrokeVertex(position: center,       color: color))
            vertices.append(StrokeVertex(position: bevelPrev.0,  color: color))
            vertices.append(StrokeVertex(position: bevelCurr.0,  color: color))

            // Fill triangle on the right side: center, incoming-right, outgoing-right
            vertices.append(StrokeVertex(position: center,       color: color))
            vertices.append(StrokeVertex(position: bevelPrev.1,  color: color))
            vertices.append(StrokeVertex(position: bevelCurr.1,  color: color))
        }

        return vertices
    }
}
