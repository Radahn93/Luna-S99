#include <metal_stdlib>
using namespace metal;

// A swell that spreads from a pressed key and bends the keyboard picture like liquid glass passing over it.

struct RippleUniforms {
    float2 board;       // size of the artwork, in its own points
    float2 centre;      // of the key
    float2 halfSize;
    float  time;        // seconds since the press
    float  duration;
    float4 light;       // colour of the light the crest catches
    float4 shade;       // rgb of the veil over the board, a = how dense it is
};

struct VertexOut { float4 position [[position]]; float2 uv; };

vertex VertexOut rippleVertex(uint id [[vertex_id]]) {
    float2 uv = float2((id << 1) & 2, id & 2);
    VertexOut out;
    out.position = float4(uv * float2(2, -2) + float2(-1, 1), 0, 1);
    out.uv = uv;
    return out;
}

// Distance to the key's outline, so the wave starts in the shape of the key: round for a letter, long for the space bar.
static float outline(float2 p, float2 halfSize) {
    float2 q = abs(p) - halfSize + 8;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 8;
}

fragment float4 rippleFragment(VertexOut in [[stage_in]], constant RippleUniforms &u [[buffer(0)]], texture2d<float> art [[texture(0)]]) {
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 p = in.uv * u.board;
    float2 local = p - u.centre;
    float d = outline(local, u.halfSize);

    float life = saturate(u.time / u.duration);
    float reach = 300.0 * (1.0 - exp(-3.1 * u.time));
    float fade = pow(1.0 - life, 1.35) * smoothstep(0.0, 0.07, u.time);

    // One swell and a softer one behind it.
    float width = 24.0 + 26.0 * life;
    float slope = 0, body = 0;
    for (int i = 0; i < 2; i++) {
        float x = (d - reach + float(i) * (54.0 + 30.0 * life)) / width;
        float bell = exp(-x * x) * (i == 0 ? 1.0 : 0.5);
        slope += -2.0 * x * bell;
        body += bell;
    }
    float outside = smoothstep(-2.0, 6.0, d);
    float strength = fade * outside;
    if (body * strength < 0.004) { return float4(0); }

    // Which way the glass leans here.
    float2 away = normalize(float2(
        outline(local + float2(1, 0), u.halfSize) - outline(local - float2(1, 0), u.halfSize),
        outline(local + float2(0, 1), u.halfSize) - outline(local - float2(0, 1), u.halfSize)) + 1e-5);

    float2 bend = away * slope * 15.0 * strength;
    float3 seen;                                   // the edges of the wave split the light a little
    seen.r = art.sample(smooth, (p - bend * 1.10) / u.board).r;
    seen.g = art.sample(smooth, (p - bend) / u.board).g;
    seen.b = art.sample(smooth, (p - bend * 0.90) / u.board).b;
    seen = mix(seen, u.shade.rgb, u.shade.a * (1.0 - 0.55 * saturate(body) * fade));

    // Light comes from the upper left: the slope facing it shines, the other falls into shade.
    float facing = slope * dot(away, normalize(float2(-0.55, -0.83)));
    float3 colour = seen + u.light.rgb * pow(saturate(facing), 1.6) * 0.42 * strength - float3(0.16) * saturate(-facing) * strength;
    colour += u.light.rgb * pow(saturate(body), 3.0) * 0.07 * strength;

    // Solid wherever the picture is bent, or the unbent one below would show through as a double image.
    // Fades out towards the edge of the case instead of being cut off there.
    float2 edge = min(p, u.board - p);
    float alpha = smoothstep(0.004, 0.05, body * strength) * smoothstep(4.0, 26.0, min(edge.x, edge.y));
    return float4(saturate(colour) * alpha, alpha);
}
