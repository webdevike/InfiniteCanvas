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

// MARK: - Stroke Shaders (Phase 3)

/// Per-vertex input for stroke geometry.
/// Must match the Swift StrokeVertex struct layout (position: float2, color: float4 = 24 bytes).
struct StrokeVertexIn {
    float2 position [[attribute(0)]];
    float4 color    [[attribute(1)]];
};

/// Interpolated output from vertex_stroke to fragment shaders.
struct StrokeVertexOut {
    float4 position [[position]];
    float4 color;
};

/// Viewport uniforms for NDC conversion.
/// Passed via buffer(1) in the stroke render pass.
struct ViewportUniforms {
    float2 viewportSize;
};

/// Converts camera-relative screen pixel coordinates to NDC.
///
/// Input: screen-space pixel coordinates (origin top-left, Y down).
/// Output: NDC (origin center, Y up, range -1..+1).
vertex StrokeVertexOut vertex_stroke(device const StrokeVertexIn* vertices [[buffer(0)]],
                                     constant ViewportUniforms &viewport [[buffer(1)]],
                                     uint vid [[vertex_id]]) {
    StrokeVertexIn in = vertices[vid];
    float2 pos = in.position;

    // Convert screen pixels → NDC; negate Y to flip from screen (Y-down) to Metal (Y-up)
    float ndcX = (pos.x / viewport.viewportSize.x) * 2.0 - 1.0;
    float ndcY = -((pos.y / viewport.viewportSize.y) * 2.0 - 1.0);

    StrokeVertexOut out;
    out.position = float4(ndcX, ndcY, 0.0, 1.0);
    out.color = in.color;
    return out;
}

/// Standard pen fragment shader — passes color through unchanged.
fragment float4 fragment_stroke(StrokeVertexOut in [[stage_in]]) {
    return in.color;
}

/// Eraser fragment shader — outputs zero RGB with coverage alpha.
///
/// Destination-out blend mode: the pipeline subtracts coverage from the
/// offscreen texture alpha, revealing the transparent background.
fragment float4 fragment_eraser(StrokeVertexOut in [[stage_in]]) {
    return float4(0.0, 0.0, 0.0, in.color.a);
}

// MARK: - Blit Shaders (Phase 3)

/// Output from vertex_blit for texture UV coordinates.
struct BlitVertexOut {
    float4 position [[position]];
    float2 uv;
};

/// Generates a fullscreen triangle with UV coordinates for offscreen texture sampling.
///
/// Uses the same oversized triangle technique as vertex_fullscreen.
/// UV (0,0) is top-left, (1,1) is bottom-right, matching Metal texture convention.
vertex BlitVertexOut vertex_blit(uint vid [[vertex_id]]) {
    // Fullscreen oversized triangle positions
    float2 positions[3] = {
        float2(-1.0, -3.0),
        float2(-1.0,  1.0),
        float2( 3.0,  1.0)
    };
    // Corresponding UV coordinates
    float2 uvs[3] = {
        float2(0.0, 2.0),
        float2(0.0, 0.0),
        float2(2.0, 0.0)
    };

    BlitVertexOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = uvs[vid];
    return out;
}

/// Composites the offscreen stroke texture over the background.
///
/// Uses premultiplied alpha to prevent erased-region ghost artifacts.
/// Pre-multiplying: output = float4(t.rgb * t.a, t.a) — pixels with alpha=0
/// contribute nothing to the composited result (no ghosting at erased edges).
fragment float4 fragment_blit(BlitVertexOut in [[stage_in]],
                               texture2d<float> offscreenTexture [[texture(0)]]) {
    constexpr sampler texSampler(filter::linear, address::clamp_to_edge);
    float4 t = offscreenTexture.sample(texSampler, in.uv);
    // Premultiplied alpha composite
    return float4(t.rgb * t.a, t.a);
}
