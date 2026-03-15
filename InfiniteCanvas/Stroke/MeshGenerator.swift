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
///   4. Bevel triangles         (1 triangle × 3 vertices, only when miter limit exceeded)
///
/// `MeshGenerator` has no Metal imports — it is fully testable without a GPU.
enum MeshGenerator {

    private static let miterLimit: Float = 4.0
    private static let fanCount: Int = 10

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

        // MARK: - Round Cap Geometry

        /// Appends a semicircular fan cap at `center` using `fanCount` triangles.
        /// The cap sweeps a half-circle on the side determined by `flip`.
        ///
        /// - Parameters:
        ///   - center: Center point of the cap in canvas space.
        ///   - normal: Perpendicular normal at the endpoint.
        ///   - halfWidth: Radius of the cap.
        ///   - flip: false = start cap (forward half-circle), true = end cap (backward).
        func appendRoundCap(
            center: SIMD2<Double>,
            normal: SIMD2<Double>,
            halfWidth: Float,
            flip: Bool
        ) {
            let startAngle: Double = flip ? .pi : 0
            let sweepDir: Double = flip ? -1.0 : 1.0
            let centerGPU = toGPU(center)
            let hw = halfWidth

            // Rotate the cap so angle 0 aligns with the stroke normal direction.
            // The normal gives us the "up" direction; we need the angle offset.
            let normalAngle = atan2(normal.y, normal.x)

            for i in 0..<fanCount {
                let a0 = startAngle + sweepDir * .pi * Double(i)     / Double(fanCount) + normalAngle
                let a1 = startAngle + sweepDir * .pi * Double(i + 1) / Double(fanCount) + normalAngle
                let v0 = SIMD2<Float>(Float(cos(a0)) * hw, Float(sin(a0)) * hw)
                let v1 = SIMD2<Float>(Float(cos(a1)) * hw, Float(sin(a1)) * hw)
                vertices.append(StrokeVertex(position: centerGPU,      color: color))
                vertices.append(StrokeVertex(position: centerGPU + v0, color: color))
                vertices.append(StrokeVertex(position: centerGPU + v1, color: color))
            }
        }

        // MARK: - Miter Helper

        /// Computes the miter direction and extension length at an interior join.
        ///
        /// - Parameters:
        ///   - prevN: Perpendicular normal of the incoming segment.
        ///   - currN: Perpendicular normal of the outgoing segment.
        ///   - halfWidth: Half stroke width at this point.
        /// - Returns: Tuple of (miterVec, miterExtension) where `miterVec` is the
        ///   normalized miter direction and `miterExtension` is the offset length.
        ///   Returns nil if the denominator is degenerate (collinear normals, zero-length).
        func computeMiter(prevN: SIMD2<Double>, currN: SIMD2<Double>, halfWidth: Float)
            -> (dir: SIMD2<Double>, ext: Float)?
        {
            let miterDir = prevN + currN
            let miterLenSq = miterDir.x * miterDir.x + miterDir.y * miterDir.y
            guard miterLenSq > 1e-12 else { return nil }
            // miterExtension = halfWidth / sin(halfAngle) = 2 * halfWidth / |miterDir|^2 (unnormalized form)
            let miterExt = 2.0 * Double(halfWidth) / miterLenSq
            return (miterDir / sqrt(miterLenSq), Float(miterExt))
        }

        // MARK: - Build per-point strip offsets

        // For each point, compute the left (+) and right (-) offset vertices.
        // At interior joins, choose miter or bevel.
        // We store per-point offsets as (left, right) pairs, plus bevel flags.

        struct PointOffsets {
            var left: SIMD2<Float>
            var right: SIMD2<Float>
            /// Only non-nil when a bevel is needed: (prevLeft, prevRight) using incoming normal,
            /// followed by (currLeft, currRight) using outgoing normal.
            var bevelPrev: (SIMD2<Float>, SIMD2<Float>)?
            var bevelCurr: (SIMD2<Float>, SIMD2<Float>)?
        }

        var offsets: [PointOffsets] = []

        for i in 0..<points.count {
            let p = points[i]
            let hw = widths[i] * 0.5
            let gpu = toGPU(p)

            // Compute the current segment's normal
            let currN: SIMD2<Double>
            if i < points.count - 1 {
                currN = perp(points[i + 1] - points[i])
            } else {
                // Last point: use previous segment direction
                currN = perp(points[i] - points[i - 1])
            }

            if i == 0 || i == points.count - 1 {
                // Endpoints: simple perpendicular offsets
                let nF = SIMD2<Float>(Float(currN.x) * hw, Float(currN.y) * hw)
                offsets.append(PointOffsets(
                    left:  gpu + nF,
                    right: gpu - nF,
                    bevelPrev: nil,
                    bevelCurr: nil
                ))
            } else {
                // Interior join
                let prevN = perp(points[i] - points[i - 1])

                if let (miterNorm, miterExt) = computeMiter(prevN: prevN, currN: currN, halfWidth: hw) {
                    if miterExt > miterLimit * hw {
                        // Bevel fallback
                        let prevNF = SIMD2<Float>(Float(prevN.x) * hw, Float(prevN.y) * hw)
                        let currNF = SIMD2<Float>(Float(currN.x) * hw, Float(currN.y) * hw)
                        // Primary left/right use incoming normal (for the incoming segment's end)
                        offsets.append(PointOffsets(
                            left:  gpu + currNF,
                            right: gpu - currNF,
                            bevelPrev: (gpu + prevNF, gpu - prevNF),
                            bevelCurr: (gpu + currNF, gpu - currNF)
                        ))
                    } else {
                        // Miter join
                        let miterVecF = SIMD2<Float>(Float(miterNorm.x) * miterExt, Float(miterNorm.y) * miterExt)
                        offsets.append(PointOffsets(
                            left:  gpu + miterVecF,
                            right: gpu - miterVecF,
                            bevelPrev: nil,
                            bevelCurr: nil
                        ))
                    }
                } else {
                    // Degenerate: fallback to endpoint-style perpendicular
                    let nF = SIMD2<Float>(Float(currN.x) * hw, Float(currN.y) * hw)
                    offsets.append(PointOffsets(
                        left:  gpu + nF,
                        right: gpu - nF,
                        bevelPrev: nil,
                        bevelCurr: nil
                    ))
                }
            }
        }

        // MARK: - Start cap

        let startN = perp(points[1] - points[0])
        appendRoundCap(center: points[0], normal: startN, halfWidth: widths[0] * 0.5, flip: false)

        // MARK: - End cap

        let endN = perp(points[points.count - 1] - points[points.count - 2])
        appendRoundCap(
            center: points[points.count - 1],
            normal: endN,
            halfWidth: widths[points.count - 1] * 0.5,
            flip: true
        )

        // MARK: - Strip quads

        for i in 0..<(points.count - 1) {
            // Left/right vertices at the start of this segment
            let startLeft:  SIMD2<Float>
            let startRight: SIMD2<Float>

            if i == 0 {
                // First segment: use endpoint offsets directly
                startLeft  = offsets[i].left
                startRight = offsets[i].right
            } else if let bevelCurr = offsets[i].bevelCurr {
                // Start of this segment uses the outgoing bevel normal
                startLeft  = bevelCurr.0
                startRight = bevelCurr.1
            } else {
                startLeft  = offsets[i].left
                startRight = offsets[i].right
            }

            // Left/right vertices at the end of this segment
            let endLeft:  SIMD2<Float>
            let endRight: SIMD2<Float>

            if i == points.count - 2 {
                // Last segment: use endpoint offsets directly
                endLeft  = offsets[i + 1].left
                endRight = offsets[i + 1].right
            } else if let bevelPrev = offsets[i + 1].bevelPrev {
                // End of this segment uses the incoming bevel normal
                endLeft  = bevelPrev.0
                endRight = bevelPrev.1
            } else {
                endLeft  = offsets[i + 1].left
                endRight = offsets[i + 1].right
            }

            // Emit 2 triangles (1 quad = 6 vertices) for this segment
            // Triangle 1: startLeft, startRight, endLeft
            // Triangle 2: startRight, endRight, endLeft
            vertices.append(StrokeVertex(position: startLeft,  color: color))
            vertices.append(StrokeVertex(position: startRight, color: color))
            vertices.append(StrokeVertex(position: endLeft,    color: color))

            vertices.append(StrokeVertex(position: startRight, color: color))
            vertices.append(StrokeVertex(position: endRight,   color: color))
            vertices.append(StrokeVertex(position: endLeft,    color: color))
        }

        // MARK: - Bevel fill triangles

        // At each bevel join, emit 1 extra triangle to fill the bevel gap
        for i in 1..<(points.count - 1) {
            guard let bevelPrev = offsets[i].bevelPrev,
                  let bevelCurr = offsets[i].bevelCurr else { continue }

            let center = toGPU(points[i])

            // The bevel gap is on the outer side (the side where the normals diverge).
            // For CCW winding: use center, incoming outer, outgoing outer.
            // Incoming outer = bevelPrev left (or right — depends on turn direction).
            // We emit both possibilities by checking which side has the gap.
            // For simplicity: emit a triangle connecting center, incomingLeft, outgoingLeft
            // and center, incomingRight, outgoingRight. Only one will fill the actual gap;
            // the other will be degenerate or invisible. Emit both for correctness.
            vertices.append(StrokeVertex(position: center,        color: color))
            vertices.append(StrokeVertex(position: bevelPrev.0,   color: color))
            vertices.append(StrokeVertex(position: bevelCurr.0,   color: color))

            vertices.append(StrokeVertex(position: center,        color: color))
            vertices.append(StrokeVertex(position: bevelPrev.1,   color: color))
            vertices.append(StrokeVertex(position: bevelCurr.1,   color: color))
        }

        return vertices
    }
}
