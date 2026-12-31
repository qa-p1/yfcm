// How one piece of a film goes over into the next. Both are finished pictures of the screen. One pass, and nothing of it
// is needed while a single picture is shown.

struct Join {
    // where the picture lies in the frame, for each of the two: left, top, wide, high. What is around it is soft.
    a: vec4f, b: vec4f,
    // which way, how far, the dice, width to height
    kind: f32, part: f32, seed: f32, ratio: f32,
    // 1 when there is a picture, 0 when there is none
    has_a: f32, has_b: f32, soft_a: f32, soft_b: f32,
}

@group(0) @binding(0) var<uniform> j: Join;
@group(0) @binding(1) var smooth_: sampler;
@group(0) @binding(2) var ta: texture_2d<f32>;
@group(0) @binding(3) var tb: texture_2d<f32>;
// The same pictures small and cut to fill the frame.
@group(0) @binding(4) var fa: texture_2d<f32>;
@group(0) @binding(5) var fb: texture_2d<f32>;

struct Out { @builtin(position) at: vec4f, @location(0) uv: vec2f }

@vertex
fn whole(@builtin(vertex_index) i: u32) -> Out {
    let p = vec2f(f32(i32(i & 1u) * 4 - 1), f32(i32(i >> 1u) * 4 - 1));
    return Out(vec4f(p, 0.0, 1.0), vec2f(p.x, -p.y) * 0.5 + 0.5);
}

fn around(t: texture_2d<f32>, uv: vec2f) -> vec3f {
    // Four rings of a small picture are as soft as a large blur.
    var sum = vec3f(0.0);
    var n = 0.0;
    for (var r = 0; r < 4; r++) {
        for (var k = 0; k < 8; k++) {
            let w = f32(k) * 0.7853982 + f32(r) * 0.4;
            let d = f32(r) * 0.05;
            let g = exp(-f32(r * r) * 0.18);
            sum += textureSampleLevel(t, smooth_, uv + vec2f(cos(w), sin(w) * j.ratio) * d, 0.0).rgb * g;
            n += g;
        }
    }
    return sum / n * 0.62;
}

fn picture(t: texture_2d<f32>, f: texture_2d<f32>, uv: vec2f, rect: vec4f, soft: f32) -> vec3f {
    let p = (uv - rect.xy) / rect.zw;
    let c = textureSampleLevel(t, smooth_, p, 0.0).rgb;
    if (soft < 0.5) { return c; }
    let inside = all(p >= vec2f(0.0)) && all(p <= vec2f(1.0));
    if (inside) { return c; }
    return around(f, uv);
}

fn hash(p: vec2f) -> f32 {
    let q = fract(vec3f(p.xyx) * vec3f(0.1031, 0.1030, 0.0973));
    let r = q + dot(q, q.yzx + 33.33);
    return fract((r.x + r.y) * r.z);
}

fn cloud(p: vec2f) -> f32 {
    let i = floor(p);
    let f = p - i;
    let u = f * f * (3.0 - 2.0 * f);
    let s = j.seed * 17.0;
    let a = mix(hash(i + s), hash(i + vec2f(1.0, 0.0) + s), u.x);
    let b = mix(hash(i + vec2f(0.0, 1.0) + s), hash(i + vec2f(1.0, 1.0) + s), u.x);
    return mix(a, b, u.y);
}

fn clouds(p: vec2f) -> f32 {
    return cloud(p) * 0.55 + cloud(p * 2.1 + 5.0) * 0.28 + cloud(p * 4.3 + 11.0) * 0.17;
}

// What film turns light into: deep red, orange, yellow, white.
fn heat(h: f32) -> vec3f {
    return clamp(vec3f(h * 2.6, h * 1.9 - 0.42, h * 1.7 - 0.95), vec3f(0.0), vec3f(1.0));
}

fn light_on(c: vec3f, l: vec3f) -> vec3f { return 1.0 - (1.0 - c) * (1.0 - l); }

@fragment
fn joined(v: Out) -> @location(0) vec4f {
    let uv = v.uv;
    let p = clamp(j.part, 0.0, 1.0);
    let kind = i32(j.kind);
    var a = vec3f(0.0);
    var b = vec3f(0.0);
    // Through white it also comes out of white and goes there.
    if (kind == 3) { a = vec3f(1.0); b = vec3f(1.0); }
    if (j.has_a > 0.5) { a = picture(ta, fa, uv, j.a, j.soft_a); }
    if (j.has_b > 0.5) { b = picture(tb, fb, uv, j.b, j.soft_b); }
    let one = j.has_a < 0.5 || j.has_b < 0.5;
    let way = p * p * (3.0 - 2.0 * p);
    let q = vec2f(uv.x, uv.y / j.ratio);
    var c = a;
    switch kind {
        case 1: { c = mix(a, b, way); }
        case 2, 3: {
            let ground = vec3f(f32(kind == 3));
            if (one) { c = mix(a, b, way); }
            else if (p < 0.5) { c = mix(a, ground, smoothstep(0.0, 0.46, p)); }
            else { c = mix(ground, b, smoothstep(0.54, 1.0, p)); }
        }
        case 4: {
            // Light creeps in from one side and takes the picture along.
            let side = select(uv.x, 1.0 - uv.x, hash(vec2f(j.seed, 3.0)) > 0.5);
            let edge = side + (clouds(q * 2.4 + vec2f(0.0, p * 0.7)) - 0.5) * 0.55;
            let d = edge - (way * 2.0 - 0.5);
            c = mix(a, b, smoothstep(0.05, -0.12, d));
            let h = exp(-d * d * select(5.0, 16.0, d > 0.0)) * smoothstep(0.0, 0.12, p) * smoothstep(1.0, 0.86, p);
            c = light_on(c, heat(h * (0.8 + 0.35 * clouds(q * 5.0 + 3.0))));
        }
        case 5: {
            // The film stands still before the lamp: holes open and grow into each other.
            let n = clamp((clouds(q * 3.6) - 0.2) / 0.6, 0.0, 1.0);
            let d = n - (way * 1.25 - 0.14);
            c = mix(a * mix(vec3f(0.12, 0.05, 0.02), vec3f(1.0), smoothstep(0.015, 0.11, d)), b, smoothstep(0.012, -0.006, d));
            let inside = smoothstep(0.03, 0.0, d) * smoothstep(-0.13, -0.01, d);
            let glow = inside * smoothstep(1.0, 0.82, p) * smoothstep(0.0, 0.06, p);
            c = light_on(c, heat(glow * 0.95));
        }
        case 6: {
            // One hot flare that wanders over all of it.
            c = mix(a, b, smoothstep(0.42, 0.58, p));
            let up = sin(p * 3.1415927);
            let at = vec2f(mix(-0.2, 1.2, p), 0.35 + 0.3 * hash(vec2f(j.seed, 7.0)));
            let d = length((uv - at) * vec2f(j.ratio, 1.0) / max(j.ratio, 1.0));
            let h = pow(up, 1.4) * (1.35 - d * 1.1 * (1.0 - up * 0.75)) + (clouds(q * 2.0 + p) - 0.5) * 0.4 * up;
            c = light_on(c, heat(max(h, 0.0) * 0.72));
        }
        default: {
            if (j.has_a < 0.5) { c = b; }
        }
    }
    return vec4f(clamp(c, vec3f(0.0), vec3f(1.0)), 1.0);
}
