// A slide on a wall: it falls into the gate, finds its focus and stands in warm, uneven light.

struct Slide {
    // where the picture lies in the frame: left, top, wide, high
    rect: vec4f,
    // how far above its place it is (1 is out of sight), light, softness, width to height of the frame
    drop: f32, light: f32, soft: f32, ratio: f32,
}

@group(0) @binding(0) var<uniform> s: Slide;
@group(0) @binding(1) var smooth_: sampler;
@group(0) @binding(2) var t: texture_2d<f32>;

struct Out { @builtin(position) at: vec4f, @location(0) uv: vec2f }

@vertex
fn whole(@builtin(vertex_index) i: u32) -> Out {
    let p = vec2f(f32(i32(i & 1u) * 4 - 1), f32(i32(i >> 1u) * 4 - 1));
    return Out(vec4f(p, 0.0, 1.0), vec2f(p.x, -p.y) * 0.5 + 0.5);
}

fn to_light(v: vec3f) -> vec3f { return pow(max(v, vec3f(0.0)), vec3f(2.2)); }

/// 1 inside of a box with round corners, 0 outside. `edge` is how soft its edge is.
fn gate(p: vec2f, half_: vec2f, round_: f32, edge: f32) -> f32 {
    let q = abs(p) - half_ + round_;
    let d = length(max(q, vec2f(0.0))) + min(max(q.x, q.y), 0.0) - round_;
    return clamp(0.5 - d / edge, 0.0, 1.0);
}

@fragment
fn slide(v: Out) -> @location(0) vec4f {
    // Heights are the unit, so that corners are round.
    let k = vec2f(s.ratio, 1.0);
    let middle = (s.rect.xy + s.rect.zw * 0.5) * k;
    let at = v.uv * k - vec2f(0.0, -s.drop);
    let inside = at - middle;
    let half_ = s.rect.zw * 0.5 * k;
    let uv = inside / (half_ * 2.0) + 0.5;
    var c = vec3f(0.0);
    if (s.soft < 0.001) {
        c = to_light(textureSampleLevel(t, smooth_, uv, 0.0).rgb);
    } else {
        // Out of focus every point is a small disc of light.
        var n = 0.0;
        for (var i = 0; i < 28; i++) {
            let r = sqrt((f32(i) + 0.5) / 28.0) * s.soft;
            let a = f32(i) * 2.3999632;
            c += to_light(textureSampleLevel(t, smooth_, uv + vec2f(cos(a), sin(a)) * r / (half_ * 2.0), 0.0).rgb);
            n += 1.0;
        }
        c /= n;
    }
    let edge = 0.0025 + s.soft * 1.6;
    c *= gate(inside, half_, 0.022, edge);
    // The gate of the projector stands still while the slide moves in it.
    c *= gate(v.uv * k - middle, half_ + 0.004, 0.026, 0.004);
    // A lamp is brighter in the middle, and a wall gives some light back.
    let far = length((v.uv - 0.5) * k) / length(k * 0.5);
    let lamp = (1.06 - 0.34 * far * far) * s.light;
    let wall = vec3f(0.0032, 0.0024, 0.0017) * (1.2 - far) * (0.35 + s.light);
    c = c * lamp * vec3f(1.0, 0.975, 0.93) + wall;
    return vec4f(pow(clamp(c, vec3f(0.0), vec3f(1.0)), vec3f(1.0 / 2.2)), 1.0);
}
