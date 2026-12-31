// What a photographer measures. This file stands behind yfcm.wgsl. `measured` counts the light of a frame, `all_marks` draws
// over the finished live picture and gives back how much of it is covered. All of it tells of the light that comes in,
// not of the look that lies on it, and nothing of it is ever in a photo.
//
// `now` for the marks: from0 = blown, drowned, bands, colour of the edges; from1 = where the loupe looks, where it stands;
// dir = its size in pixels, how much larger; sigma = how sharp an edge has to be.

const LEVELS = 256u;
const ACROSS = 128u;
const HIGH = 64u;
// Behind the four rows of counts and the waveform: middle red, green, blue, count, blown, drowned.
const WAVE = 1024u;
const SUMS = 9216u;

@group(1) @binding(0) var<storage, read_write> counted: array<atomic<u32>>;

fn seen(q: vec2f) -> vec3f { return film(taken(q)); }
fn is_blown(v: vec3f) -> bool { return max(v.r, max(v.g, v.b)) >= 0.988; }
fn is_drowned(v: vec3f) -> bool { return max(v.r, max(v.g, v.b)) <= 0.012; }

@compute @workgroup_size(8, 8)
fn measured(@builtin(global_invocation_id) id: vec3u) {
    let size = vec2u(look.out);
    if (any(id.xy >= size)) { return; }
    let v = clamp(seen(vec2f(id.xy)), vec3f(0.0), vec3f(1.0));
    let level = vec3u(v * 255.0 + 0.5);
    let y = dot(v, REC);
    atomicAdd(&counted[level.r], 1u);
    atomicAdd(&counted[LEVELS + level.g], 1u);
    atomicAdd(&counted[2u * LEVELS + level.b], 1u);
    atomicAdd(&counted[3u * LEVELS + u32(y * 255.0 + 0.5)], 1u);
    let across = id.x * ACROSS / size.x;
    atomicAdd(&counted[WAVE + min(u32(y * f32(HIGH)), HIGH - 1u) * ACROSS + across], 1u);
    if (is_blown(v)) { atomicAdd(&counted[SUMS + 4u], 1u); }
    if (is_drowned(v)) { atomicAdd(&counted[SUMS + 5u], 1u); }
    // A grey card is held into the middle.
    let away = abs((vec2f(id.xy) + 0.5) / look.out - 0.5);
    if (away.x < 0.08 && away.y < 0.08) {
        let light = vec3u(clamp(film_back(v), vec3f(0.0), vec3f(8.0)) * 16384.0);
        atomicAdd(&counted[SUMS], light.r);
        atomicAdd(&counted[SUMS + 1u], light.g);
        atomicAdd(&counted[SUMS + 2u], light.b);
        atomicAdd(&counted[SUMS + 3u], 1u);
    }
}

// ---- marks ----

// Each step is lighter than the one before, so the picture is read without colours too. The fifth is middle grey, the sixth
// is light skin. `lib/camera/colours.dart` has the same for the legend.
fn band(v: f32) -> vec3f {
    if (v < 0.02) { return vec3f(0.05, 0.0, 0.12); }
    if (v < 0.10) { return vec3f(0.16, 0.08, 0.45); }
    if (v < 0.22) { return vec3f(0.05, 0.25, 0.62); }
    if (v < 0.38) { return vec3f(0.0, 0.42, 0.55); }
    if (v < 0.48) { return vec3f(0.10, 0.58, 0.32); }
    if (v < 0.60) { return vec3f(0.86, 0.42, 0.45); }
    if (v < 0.74) { return vec3f(0.80, 0.66, 0.30); }
    if (v < 0.88) { return vec3f(0.95, 0.80, 0.30); }
    if (v < 0.98) { return vec3f(1.0, 0.93, 0.55); }
    return vec3f(1.0);
}

fn edge_colour() -> vec3f {
    let n = i32(now.from0.w + 0.5);
    if (n == 2) { return vec3f(1.0, 0.85, 0.1); }
    if (n == 3) { return vec3f(0.2, 1.0, 0.4); }
    if (n == 4) { return vec3f(0.25, 0.6, 1.0); }
    if (n == 5) { return vec3f(1.0); }
    return vec3f(1.0, 0.18, 0.12);
}

// How sharp the picture is at a place: what its neighbours a pixel away do not explain.
fn sharpness(q: vec2f, by: f32) -> f32 {
    let c = dot(seen(q), REC) * 2.0;
    let x = c - dot(seen(q + vec2f(by, 0.0)), REC) - dot(seen(q - vec2f(by, 0.0)), REC);
    let y = c - dot(seen(q + vec2f(0.0, by)), REC) - dot(seen(q - vec2f(0.0, by)), REC);
    return max(abs(x), abs(y));
}
// One pixel of the sensor, in pixels of the picture.
fn pixel() -> f32 {
    let size = vec2f(textureDimensions(t0));
    let along = length(vec2f(look.turn.x * size.x, look.turn.z * size.y)) / look.out.x;
    return 1.0 / max(along, 1e-3);
}

fn over(below: vec4f, colour: vec3f, much: f32) -> vec4f {
    return vec4f(colour * much, much) + below * (1.0 - much);
}

fn marked(q: vec2f, at: vec2f, larger: f32) -> vec4f {
    var out = vec4f(0.0);
    let v = seen(q);
    if (now.from0.z > 0.5) { out = vec4f(band(dot(v, REC)), 1.0); }
    if (now.from0.w > 0.5) {
        let s = sharpness(q, max(pixel(), 1.0 / larger));
        out = over(out, edge_colour(), smoothstep(now.sigma, now.sigma * 1.5, s));
    }
    // Stripes lean to one side on what is too bright and to the other on what is too dark.
    let wide = max(look.out.x * 0.017, 5.0);
    if (now.from0.x > 0.5 && is_blown(v) && fract((at.x - at.y) / wide) < 0.5) { out = over(out, vec3f(0.0), 0.8); }
    if (now.from0.y > 0.5 && is_drowned(v) && fract((at.x + at.y) / wide) < 0.5) { out = over(out, vec3f(1.0), 0.72); }
    return out;
}

@fragment
fn all_marks(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = at.xy;
    if (now.dir.x > 0.0) {
        let off = p - now.from1.zw * look.out;
        let r = length(off);
        if (r < now.dir.x) {
            let q = now.from1.xy * look.out + off / now.dir.y - 0.5;
            let m = marked(q, p, now.dir.y);
            let c = over(vec4f(seen(q), 1.0), m.rgb / max(m.a, 1e-3), m.a);
            return c * clamp(now.dir.x - r, 0.0, 1.0);
        }
    }
    return marked(p - 0.5, p, 1.0);
}
