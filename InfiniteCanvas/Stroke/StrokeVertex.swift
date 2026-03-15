import simd

/// A GPU-ready vertex for stroke rendering.
///
/// Position is camera-relative and in Float precision — the Double→Float
/// conversion happens in `MeshGenerator.buildMesh` at the GPU boundary.
/// Color carries premultiplied RGBA values.
struct StrokeVertex {
    var position: SIMD2<Float>  // camera-relative, GPU-ready
    var color: SIMD4<Float>
}
