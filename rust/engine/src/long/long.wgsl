// Joins frames of light while they come. Everything here is light, with middle grey at 0.18, and stands as the sensor lies.
// What is joined has 32 bits for each number, because a thousand frames of a dark place add up out of very little.

struct Go {
    // from a place in the first frame to the same place in this one, counted from the middle in parts of the long side
    way: array<vec4f, 3>,
    // pixels of the joined picture, and what this frame weighs
    size: vec2f, much: f32, moved: f32,
    // what a pass wants to know on top
    a: vec4f, b: vec4f,
}
@group(0) @binding(0) var<uniform> go: Go;
@group(0) @binding(1) var smooth_: sampler;
@group(0) @binding(2) var t0: texture_2d<f32>;
@group(0) @binding(3) var t1: texture_2d<f32>;
@group(0) @binding(4) var t2: texture_2d<f32>;
@group(0) @binding(5) var t3: texture_2d<f32>;

struct Two { @location(0) a: vec4f, @location(1) b: vec4f }

@vertex
fn whole(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(f32(i32(i & 1u) * 4 - 1), f32(i32(i >> 1u) * 4 - 1), 0.0, 1.0);
}

const REC = vec3f(0.2126, 0.7152, 0.0722);
fn bright(c: vec3f) -> f32 { return dot(c, REC); }
fn eye(c: vec3f) -> vec3f { return pow(max(c, vec3f(0.0)), vec3f(1.0 / 3.0)); }

// Sharp between the pixels, or a hand that shakes would make a picture soft: Catmull and Rom, in nine looks.
fn cubic(p: vec2f) -> vec3f {
    let size = vec2f(textureDimensions(t0));
    let m = floor(p - 0.5) + 0.5;
    let f = p - m;
    let w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    let w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    let w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    let w3 = f * f * (-0.5 + 0.5 * f);
    let w = w1 + w2;
    let xs = array<f32, 3>(m.x - 1.0, m.x + w2.x / w.x, m.x + 2.0);
    let ys = array<f32, 3>(m.y - 1.0, m.y + w2.y / w.y, m.y + 2.0);
    let wx = array<f32, 3>(w0.x, w.x, w3.x);
    let wy = array<f32, 3>(w0.y, w.y, w3.y);
    var sum = vec3f(0.0);
    for (var j = 0; j < 3; j++) {
        for (var i = 0; i < 3; i++) {
            sum += textureSampleLevel(t0, smooth_, vec2f(xs[i], ys[j]) / size, 0.0).rgb * wx[i] * wy[j];
        }
    }
    return max(sum, vec3f(0.0));
}

// Where this pixel is in the new frame, in its pixels, and how much of it the frame shows.
fn there(at: vec2f) -> vec3f {
    let size = vec2f(textureDimensions(t0));
    if (go.moved < 0.5) { return vec3f(at * size / go.size, 1.0); }
    let long = max(go.size.x, go.size.y);
    let p = vec3f((at - go.size * 0.5) / long, 1.0);
    let q = vec3f(dot(go.way[0].xyz, p), dot(go.way[1].xyz, p), dot(go.way[2].xyz, p));
    let to = (q.xy / q.z * long + go.size * 0.5) * size / go.size;
    let rim = min(to, size - to);
    // The rim of a frame comes and goes softly, or it would leave lines.
    return vec3f(to, clamp(min(rim.x, rim.y) / 12.0, 0.0, 1.0));
}

fn seen(at: vec2f, t: vec3f) -> vec3f {
    if (go.moved < 0.5 && all(vec2f(textureDimensions(t0)) == go.size)) { return textureLoad(t0, vec2i(at), 0).rgb; }
    return cubic(t.xy);
}

// The frame without its noise: a mean of nine.
fn calm(t: vec2f) -> vec3f {
    let size = vec2f(textureDimensions(t0));
    var sum = vec3f(0.0);
    for (var i = 0; i < 4; i++) {
        let d = vec2f(f32(i & 1) * 2.0 - 1.0, f32(i >> 1u) * 2.0 - 1.0) * 0.75;
        sum += textureSampleLevel(t0, smooth_, (t + d) / size, 0.0).rgb;
    }
    return sum / 4.0;
}
fn unlike(a: vec3f, b: vec3f) -> f32 {
    let d = abs(eye(a) - eye(b));
    return max(d.r, max(d.g, d.b)) * 0.5 + (d.r + d.g + d.b) / 6.0;
}

// A mean of what was there before, around a pixel. t1 holds sums or means with their weight.
fn before(p: vec2i, sums: bool) -> vec3f {
    let last = vec2i(textureDimensions(t1)) - 1;
    var sum = vec4f(0.0);
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let c = textureLoad(t1, clamp(p + vec2i(x, y), vec2i(0), last), 0);
            sum += select(vec4f(c.rgb, 1.0) * f32(c.a > 0.0), c, sums);
        }
    }
    return sum.rgb / max(sum.a, 1e-6);
}

// ---- the ways to join ----

// a: the sum of all and its weight. For water, for the ground, and for night, where what moves counts less (`a.x`).
@fragment
fn mean_(@builtin(position) at: vec4f) -> Two {
    let p = vec2i(at.xy);
    let old = textureLoad(t1, p, 0);
    let t = there(at.xy);
    if (t.z <= 0.0) { return Two(old, vec4f(0.0)); }
    let l = seen(at.xy, t);
    var w = go.much * t.z;
    if (go.a.x > 0.0 && old.a > 0.0) {
        let off = unlike(calm(t.xy), before(p, true)) / go.a.x;
        w *= exp(-max(off * off - 1.0, 0.0));
    }
    return Two(old + vec4f(l * w, w), vec4f(0.0));
}

// The same, and in b the brightest that was there. With `a.x` below zero only the mean, above one only the brightest.
@fragment
fn lights(@builtin(position) at: vec4f) -> Two {
    let p = vec2i(at.xy);
    var a = textureLoad(t1, p, 0);
    var b = textureLoad(t2, p, 0);
    let t = there(at.xy);
    if (t.z <= 0.0) { return Two(a, b); }
    let l = seen(at.xy, t);
    if (go.a.x < 1.5) { a += vec4f(l, 1.0) * go.much * t.z; }
    if (go.a.x > -0.5 && t.z >= 1.0 && bright(l) > bright(b.rgb)) { b = vec4f(l, 1.0); }
    return Two(a, b);
}

// a is what was there most of the time, b something else that may become it. Somebody who walks by never wins.
@fragment
fn empty(@builtin(position) at: vec4f) -> Two {
    let p = vec2i(at.xy);
    var a = textureLoad(t1, p, 0);
    var b = textureLoad(t2, p, 0);
    let t = there(at.xy);
    let w = go.much * t.z;
    if (w <= 0.02) { return Two(a, b); }
    let l = seen(at.xy, t);
    let c = calm(t.xy);
    let last = vec2i(textureDimensions(t2)) - 1;
    var other = vec3f(0.0);
    var n = 0.0;
    for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
            let o = textureLoad(t2, clamp(p + vec2i(x, y), vec2i(0), last), 0);
            if (o.a > 0.0) { other += o.rgb; n += 1.0; }
        }
    }
    let same = go.a.x;
    // Around it, where there is less noise, or alone, where its neighbours hold something else. One that is far off by
    // itself is not the same, whatever stands around it.
    let own_a = unlike(l, a.rgb);
    let own_b = unlike(l, b.rgb);
    let near_a = select(9.0, min(unlike(c, before(p, false)), own_a), a.a > 0.0 && own_a < same * 2.5);
    let near_b = select(9.0, min(unlike(c, other / max(n, 1.0)), own_b), b.a > 0.0 && own_b < same * 2.5);
    if (a.a <= 0.0) {
        a = vec4f(l, w);
    } else if (near_a <= same && near_a <= near_b) {
        // What was seen lately counts too, for the sun goes on.
        a = vec4f(mix(a.rgb, l, w / (a.a + w)), min(a.a + w, go.a.y));
    } else if (near_b <= same) {
        b = vec4f(mix(b.rgb, l, w / (b.a + w)), min(b.a + w, go.a.y));
    } else {
        b.a -= w;
        if (b.a <= 0.0) { b = vec4f(l, w); }
    }
    if (b.a > a.a) { return Two(b, a); }
    return Two(a, b);
}

// ---- the picture that comes out ----

fn joined(at: vec2f) -> vec3f {
    let p = vec2i(at);
    let a = textureLoad(t1, p, 0);
    return a.rgb / max(a.a, 1e-6);
}

// `b.x` is more light for the whole.
@fragment
fn show_mean(@builtin(position) at: vec4f) -> @location(0) vec4f { return vec4f(joined(at.xy) * go.b.x, 1.0); }

@fragment
fn show_empty(@builtin(position) at: vec4f) -> @location(0) vec4f {
    return vec4f(textureLoad(t1, vec2i(at.xy), 0).rgb * go.b.x, 1.0);
}

// The mean everywhere, and light that went by on top. The brightest of many frames is also the brightest noise, so it
// only counts where it is well over the mean. `a`: from how many times the mean on, all of it, and what is dark.
@fragment
fn show_lights(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let m = joined(at.xy);
    let x = textureLoad(t2, vec2i(at.xy), 0);
    let over = (bright(x.rgb) + go.a.z) / (bright(m) + go.a.z);
    let part = smoothstep(go.a.x, go.a.y, over) * x.a;
    return vec4f(mix(m, max(x.rgb, m), part) * go.b.x, 1.0);
}

// A small grey copy for following the hand, as an eye sees it. `a.xy` are pixels of the source for each one.
@fragment
fn grey(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(t0));
    let n = i32(clamp(ceil(max(go.a.x, go.a.y) / 2.0), 1.0, 6.0));
    var sum = 0.0;
    for (var y = 0; y < n; y++) {
        for (var x = 0; x < n; x++) {
            let d = (vec2f(f32(x), f32(y)) + 0.5) / f32(n) - 0.5;
            sum += bright(textureSampleLevel(t0, smooth_, (at.xy + d) * go.a.xy / size, 0.0).rgb);
        }
    }
    return vec4f(pow(max(sum / f32(n * n), 0.0), 1.0 / 3.0), 0.0, 0.0, 1.0);
}

// ---- stars and ground ----

// How sharp the still picture (t3) and the turned one (t0) are at a place: a star is sharp only where the picture turned
// with the sky, a tree only where it did not. Squares of light, because a point that was drawn out into a line has as much
// light as before, and only its square tells them apart.
fn step_at(t: texture_2d<f32>, u: vec2f, e: vec2f) -> f32 {
    let c = min(bright(textureSampleLevel(t, smooth_, u, 0.0).rgb), 1.0);
    let x = min(bright(textureSampleLevel(t, smooth_, u + vec2f(e.x, 0.0), 0.0).rgb), 1.0) - c;
    let y = min(bright(textureSampleLevel(t, smooth_, u + vec2f(0.0, e.y), 0.0).rgb), 1.0) - c;
    return x * x + y * y;
}
@fragment
fn edges(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(t0));
    let e = 1.0 / size;
    var sum = vec2f(0.0);
    for (var i = 0; i < 16; i++) {
        let u = (at.xy - 0.5 + (vec2f(f32(i & 3), f32(i >> 2u)) + 0.5) / 4.0) * go.a.xy / size;
        sum += vec2f(step_at(t3, u, e), step_at(t0, u, e));
    }
    // Half floats end at 6e-8.
    return vec4f(sum * 1000.0, 0.0, 1.0);
}

@fragment
fn wide(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(t0));
    var sum = vec4f(0.0);
    var all = 0.0;
    for (var i = -8; i <= 8; i++) {
        let w = exp(-f32(i * i) / 32.0);
        sum += textureSampleLevel(t0, smooth_, (at.xy + go.a.xy * f32(i)) / size, 0.0) * w;
        all += w;
    }
    return sum / all;
}

// t0 the turned picture, t3 the still one, t2 how sharp both are.
@fragment
fn fuse(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let u = at.xy / go.size;
    let e = textureSampleLevel(t2, smooth_, u, 0.0);
    let sky = smoothstep(0.42, 0.58, (e.g + 2e-4) / (e.r + e.g + 4e-4));
    let s = textureSampleLevel(t3, smooth_, u, 0.0).rgb;
    let t = textureSampleLevel(t0, smooth_, u, 0.0).rgb;
    return vec4f(mix(s, t, sky), 1.0);
}

@fragment
fn copy(@builtin(position) at: vec4f) -> @location(0) vec4f {
    return vec4f(textureSampleLevel(t0, smooth_, at.xy / go.size, 0.0).rgb * go.b.x, 1.0);
}
