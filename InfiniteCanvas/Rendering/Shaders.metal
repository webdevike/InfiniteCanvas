#include <metal_stdlib>
using namespace metal;

/// Camera uniforms uploaded from CPU.
/// Must match the Swift CameraUniforms struct layout.
struct CameraUniformsMetal {
    float2 offset;
    float zoom;
};

/// Output from the vertex shader.
struct VertexOut {
    float4 position [[position]];
};

/// Generates a full-screen triangle from vertex_id.
///
/// Three vertices cover the entire NDC space (-1 to +1) using an oversized
/// triangle. This avoids needing a vertex buffer for the background pass.
vertex VertexOut vertex_fullscreen(uint vertex_id [[vertex_id]],
                                   constant CameraUniformsMetal &uniforms [[buffer(1)]]) {
    // Oversized triangle covering the full NDC quad
    float2 positions[3] = {
        float2(-1.0, -3.0),  // bottom-left (extends past screen)
        float2(-1.0,  1.0),  // top-left
        float2( 3.0,  1.0)   // top-right (extends past screen)
    };

    VertexOut out;
    out.position = float4(positions[vertex_id], 0.0, 1.0);
    return out;
}

/// Returns the off-white background color.
/// LOCKED: off-white (0.98, 0.98, 0.97, 1.0)
fragment float4 fragment_background(VertexOut in [[stage_in]],
                                     constant CameraUniformsMetal &uniforms [[buffer(1)]]) {
    return float4(0.98, 0.98, 0.97, 1.0);
}
