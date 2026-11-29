#include <metal_stdlib>
using namespace metal;

// Every color in the engine is premultiplied RGBA.

// MARK: - Stamps

struct StampInstance {
    float2 position;
    float size;
    float angle;
    float opacity;
    float aspect;
    float flip; // 0 none, 1 mirror the tip left-right, 2 mirror it top-bottom
};

struct StampUniforms {
    float2 canvasSize;
    float2 grainOffset;
    float4 color;
    float grainScale;
    float grainDepth;
    float pad0;
    float pad1;
};

struct StampOut {
    float4 position [[position]];
    float2 uv;
    float2 canvasPos;
    float opacity;
};

vertex StampOut stampVertex(uint vid [[vertex_id]],
                            uint iid [[instance_id]],
                            const device StampInstance *stamps [[buffer(0)]],
                            constant StampUniforms &u [[buffer(1)]]) {
    const float2 corners[4] = { float2(-0.5, -0.5), float2(0.5, -0.5), float2(-0.5, 0.5), float2(0.5, 0.5) };
    StampInstance s = stamps[iid];
    float2 c = corners[vid];
    // Flip the tip in its own frame, before rotation. UV stays tied to the corner, so the texture mirrors.
    float2 local = float2(c.x * s.size, c.y * s.size * s.aspect);
    if (s.flip > 0.5 && s.flip < 1.5) local.x = -local.x;
    else if (s.flip > 1.5) local.y = -local.y;
    float ca = cos(s.angle);
    float sa = sin(s.angle);
    float2 p = s.position + float2(local.x * ca - local.y * sa, local.x * sa + local.y * ca);
    StampOut out;
    out.position = float4(p.x / u.canvasSize.x * 2.0 - 1.0, 1.0 - p.y / u.canvasSize.y * 2.0, 0.0, 1.0);
    out.uv = c + 0.5;
    out.canvasPos = p;
    out.opacity = s.opacity;
    return out;
}

fragment float4 stampFragment(StampOut in [[stage_in]],
                              constant StampUniforms &u [[buffer(1)]],
                              texture2d<float> shape [[texture(0)]],
                              texture2d<float> grain [[texture(1)]]) {
    constexpr sampler clampSampler(filter::linear, address::clamp_to_zero);
    constexpr sampler repeatSampler(filter::linear, address::repeat);
    float a = shape.sample(clampSampler, in.uv).r;
    float2 grainSize = float2(grain.get_width(), grain.get_height()) * max(u.grainScale, 0.01);
    float g = grain.sample(repeatSampler, (in.canvasPos + u.grainOffset) / grainSize).r;
    a *= mix(1.0, g, u.grainDepth);
    a *= in.opacity * u.color.a;
    return float4(u.color.rgb * a, a);
}

// MARK: - Full-canvas passes

struct QuadOut {
    float4 position [[position]];
    float2 uv;
};

vertex QuadOut fullscreenVertex(uint vid [[vertex_id]]) {
    const float2 positions[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    QuadOut out;
    float2 p = positions[vid];
    out.position = float4(p, 0, 1);
    out.uv = float2((p.x + 1.0) * 0.5, (1.0 - p.y) * 0.5);
    return out;
}

struct CommitUniforms {
    float opacity;
    float pad0;
    float pad1;
    float pad2;
};

/// Draws the finished stroke onto a layer; the pipeline's blend state decides paint, erase, or alpha lock.
fragment float4 commitFragment(QuadOut in [[stage_in]],
                               constant CommitUniforms &u [[buffer(0)]],
                               texture2d<float> stroke [[texture(0)]]) {
    constexpr sampler s(filter::nearest);
    return stroke.sample(s, in.uv) * u.opacity;
}

struct CompositeUniforms {
    float opacity;
    int blendMode;
    int pad0;
    int pad1;
};

float3 blendColor(float3 cb, float3 cs, int mode) {
    switch (mode) {
        case 1: return cs * cb;                                   // multiply
        case 2: return cs + cb - cs * cb;                         // screen
        case 3: return select(1.0 - 2.0 * (1.0 - cs) * (1.0 - cb), // overlay
                              2.0 * cs * cb, cb <= 0.5);
        case 4: return min(cs, cb);                               // darken
        case 5: return max(cs, cb);                               // lighten
        case 6: return min(cs + cb, 1.0);                         // add
        default: return cs;                                       // normal
    }
}

/// base (everything below) + layer, using the W3C separable blend formula.
fragment float4 compositeFragment(QuadOut in [[stage_in]],
                                  constant CompositeUniforms &u [[buffer(0)]],
                                  texture2d<float> base [[texture(0)]],
                                  texture2d<float> layer [[texture(1)]]) {
    constexpr sampler s(filter::nearest);
    float4 b = base.sample(s, in.uv);
    float4 l = layer.sample(s, in.uv) * u.opacity;
    float3 cb = b.a > 0.0001 ? b.rgb / b.a : float3(0.0);
    float3 cs = l.a > 0.0001 ? l.rgb / l.a : float3(0.0);
    float3 mixed = (1.0 - b.a) * cs + b.a * clamp(blendColor(cb, cs, u.blendMode), 0.0, 1.0);
    float3 color = l.a * mixed + (1.0 - l.a) * b.rgb;
    float alpha = l.a + b.a * (1.0 - l.a);
    return float4(color, alpha);
}

// MARK: - Presenting the canvas on screen

struct PresentUniforms {
    float2 column0;      // affine a, b
    float2 column1;      // affine c, d
    float2 translation;  // affine tx, ty (drawable pixels)
    float2 drawableSize;
    float2 canvasSize;
    float2 pad;
};

vertex QuadOut presentVertex(uint vid [[vertex_id]], constant PresentUniforms &u [[buffer(0)]]) {
    const float2 corners[4] = { float2(0, 0), float2(1, 0), float2(0, 1), float2(1, 1) };
    float2 c = corners[vid];
    float2 canvasPoint = c * u.canvasSize;
    float2 viewPoint = u.column0 * canvasPoint.x + u.column1 * canvasPoint.y + u.translation;
    QuadOut out;
    out.position = float4(viewPoint.x / u.drawableSize.x * 2.0 - 1.0, 1.0 - viewPoint.y / u.drawableSize.y * 2.0, 0, 1);
    out.uv = c;
    return out;
}

fragment float4 presentFragment(QuadOut in [[stage_in]], texture2d<float> canvas [[texture(0)]]) {
    constexpr sampler s(filter::linear, mip_filter::none);
    return canvas.sample(s, in.uv);
}
