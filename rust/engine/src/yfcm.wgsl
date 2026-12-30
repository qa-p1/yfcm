// Every step from light to picture. The order and the numbers are those of docs/engine.md and reference/engine.py.
//
// Places are pixels of the whole picture, even when only a part of it is drawn, so that a tile, a thumbnail and the live
// picture come out the same. `u` is the width divided by 1000: all sizes grow with it.

struct Look {
    // the size of the sensor or film, the size of the picture that comes out, sensor pixels for each of them
    work: vec2f, out: vec2f,
    k: f32, u: f32, out_u: f32, hard: f32,
    gain: vec3f, fish: f32,
    ca: f32, split: f32, halo: f32, glow: f32,
    mist: f32, vig: f32, sharp: f32, cn: f32,
    grain: f32, cn_size: f32, grain_size: f32, pal: f32,
    bleed: f32, bleed_shift: f32, jit: f32, scan: f32,
    dust: f32, scr: f32, leak: f32, kind: f32,
    // where a place of the picture (0 to 1) is in the source (0 to 1)
    turn: vec4f, move_by: vec2f, dither: f32, pad0: f32,
    dice: vec4f, dice2: vec4f,
    table: f32, strength: f32, pad1: f32, pad2: f32,
    // a feed of brightness and colour: its matrix (0 is 601, 1 is 709, 2 is 2020), full range, its curve, a measured curve
    feed: vec4f,
}

// One pass: which part of the picture the target covers, and what a pass wants to know on top.
struct Step {
    origin: vec2f, scale: vec2f,
    // the part that t0 covers, and t1
    from0: vec4f, from1: vec4f,
    // blur: direction and strength in pixels of t0; other passes use them as they like
    dir: vec2f, sigma: f32, extra: f32,
}

@group(0) @binding(0) var<uniform> look: Look;
@group(0) @binding(1) var<uniform> now: Step;
@group(0) @binding(2) var smooth_: sampler;
@group(0) @binding(3) var around: sampler;
@group(0) @binding(4) var t0: texture_2d<f32>;
@group(0) @binding(5) var t1: texture_2d<f32>;
@group(0) @binding(6) var t2: texture_2d<f32>;
@group(0) @binding(7) var t3: texture_2d<f32>;
@group(0) @binding(8) var t4: texture_2d<f32>;
@group(0) @binding(9) var noise: texture_2d<f32>;
@group(0) @binding(10) var table: texture_3d<f32>;

@vertex
fn whole(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(f32(i32(i & 1u) * 4 - 1), f32(i32(i >> 1u) * 4 - 1), 0.0, 1.0);
}

fn place(at: vec4f) -> vec2f { return now.origin + at.xy * now.scale; }
fn in_part(p: vec2f, rect: vec4f) -> vec2f { return (p - rect.xy) / rect.zw; }
fn from0(p: vec2f) -> vec3f { return textureSampleLevel(t0, smooth_, in_part(p, now.from0), 0.0).rgb; }

// ---- colour ----

const REC = vec3f(0.2126, 0.7152, 0.0722);

fn to_linear(v: vec3f) -> vec3f {
    return select(pow((max(v, vec3f(0.0)) + 0.055) / 1.055, vec3f(2.4)), v / 12.92, v <= vec3f(0.04045));
}
fn to_srgb(v: vec3f) -> vec3f {
    return select(1.055 * pow(max(v, vec3f(1e-9)), vec3f(1.0 / 2.4)) - 0.055, 12.92 * v, v <= vec3f(0.0031308));
}
fn cube_root(v: vec3f) -> vec3f { return sign(v) * pow(abs(v), vec3f(1.0 / 3.0)); }
fn to_lab(c: vec3f) -> vec3f {
    let l = to_linear(c);
    let m = cube_root(vec3f(
        dot(l, vec3f(0.4122214708, 0.5363325363, 0.0514459929)),
        dot(l, vec3f(0.2119034982, 0.6806995451, 0.1073969566)),
        dot(l, vec3f(0.0883024619, 0.2817188376, 0.6299787005))));
    return vec3f(
        dot(m, vec3f(0.2104542553, 0.793617785, -0.0040720468)),
        dot(m, vec3f(1.9779984951, -2.428592205, 0.4505937099)),
        dot(m, vec3f(0.0259040371, 0.7827717662, -0.808675766)));
}
fn raw_rgb(k: vec3f) -> vec3f {
    let m = vec3f(
        k.x + 0.396337792 * k.y + 0.215803758 * k.z,
        k.x - 0.105561342 * k.y - 0.063854175 * k.z,
        k.x - 0.089484182 * k.y - 1.291485538 * k.z);
    let c = m * m * m;
    return vec3f(
        dot(c, vec3f(4.076741661, -3.30771159, 0.230969929)),
        dot(c, vec3f(-1.268438004, 2.609757401, -0.341319396)),
        dot(c, vec3f(-0.004196087, -0.703418614, 1.707614701)));
}
// Lower the strength until the colour fits. Never cut off one channel first.
fn to_rgb(lab: vec3f) -> vec3f {
    var k = vec3f(clamp(lab.x, 0.0, 1.0), lab.yz);
    for (var i = 0; i < 8; i++) {
        let r = raw_rgb(k);
        if (min(r.x, min(r.y, r.z)) < -0.003 || max(r.x, max(r.y, r.z)) > 1.003) { k = vec3f(k.x, k.yz * 0.86); }
        else { break; }
    }
    return clamp(to_srgb(clamp(raw_rgb(k), vec3f(0.0), vec3f(1.0))), vec3f(0.0), vec3f(1.0));
}
// Light of the scene to the screen, and the way back.
fn film(x: vec3f) -> vec3f {
    return pow(clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), vec3f(0.0), vec3f(1.0)), vec3f(1.0 / 2.2));
}
fn film_back(v: vec3f) -> vec3f {
    let y = min(pow(max(v, vec3f(0.0)), vec3f(2.2)), vec3f(1.0));
    let a = 2.51 - 2.43 * y;
    let b = 0.03 - 0.59 * y;
    return max((-b + sqrt(b * b + 4.0 * a * 0.14 * y)) / (2.0 * a), vec3f(0.0));
}

// ---- 1 and 2: light and glass ----

const SCREEN = 1.0;
const FEED = 2.0;

const APPLE_LOG = 1.0;

// Apple Log to light, as Apple describes it. The colours are those of BT.2020.
fn apple_log(v: vec3f) -> vec3f {
    let low = vec3f(-0.05641088);
    let knee = 47.28711236 * (0.01 + 0.05641088) * (0.01 + 0.05641088);
    let light = pow(vec3f(2.0), (v - 0.69336945) / 0.08550479) - 0.00964052;
    let dark = sqrt(max(v, vec3f(0.0)) / 47.28711236) + low;
    let x = select(dark, light, v >= vec3f(knee));
    return vec3f(
        dot(x, vec3f(1.6605, -0.5876, -0.0728)),
        dot(x, vec3f(-0.1246, 1.1329, -0.0083)),
        dot(x, vec3f(-0.0182, -0.1006, 1.1187)));
}

fn from_feed(uv: vec2f) -> vec3f {
    var y = textureSampleLevel(t0, smooth_, uv, 0.0).r;
    var c = textureSampleLevel(t1, smooth_, uv, 0.0).rg - 128.0 / 255.0;
    if (look.feed.y < 0.5) {
        y = (y - 16.0 / 255.0) * 255.0 / 219.0;
        c *= 255.0 / 224.0;
    }
    // Kr and Kb say how a feed was mixed.
    var k = vec2f(0.299, 0.114);
    if (look.feed.x > 1.5) { k = vec2f(0.2627, 0.0593); } else if (look.feed.x > 0.5) { k = REC.xz; }
    let r = y + 2.0 * (1.0 - k.x) * c.y;
    let b = y + 2.0 * (1.0 - k.y) * c.x;
    let rgb = vec3f(r, (y - k.x * r - k.y * b) / (1.0 - k.x - k.y), b);
    if (look.feed.z == APPLE_LOG) { return max(apple_log(rgb), vec3f(0.0)); }
    let v = clamp(rgb, vec3f(0.0), vec3f(1.0));
    if (look.feed.w > 0.5) {
        // Measured against a RAW photo of the same scene: 256 steps from the screen back to light.
        let at = (v * 255.0 + 0.5) / 256.0;
        return vec3f(
            textureSampleLevel(t2, smooth_, vec2f(at.r, 0.5), 0.0).r,
            textureSampleLevel(t2, smooth_, vec2f(at.g, 0.5), 0.0).r,
            textureSampleLevel(t2, smooth_, vec2f(at.b, 0.5), 0.0).r);
    }
    return film_back(v);
}

fn light(uv: vec2f) -> vec3f {
    if (look.kind == FEED) { return from_feed(uv); }
    let c = textureSampleLevel(t0, smooth_, uv, 0.0);
    if (look.kind == SCREEN) { return film_back(c.rgb); }
    return c.rgb;
}

// Where the glass takes the light from, and how much of it comes through.
fn glass(q: vec2f) -> vec3f {
    let half_wide = look.work.x * 0.5;
    if (look.fish <= 0.0) { return vec3f(q, 1.0); }
    let f = look.fish * 0.45;
    let n = (q - look.work * 0.5) / half_wide;
    let r = length(n);
    let through = select(1.0, clamp((0.97 - r) * half_wide + 0.5, 0.0, 1.0), look.fish > 0.9);
    return vec3f(look.work * 0.5 + n * (1.0 - f + f * r * r) * half_wide, through);
}
fn taken(q: vec2f) -> vec3f {
    let g = glass(q);
    // Pixels of a sensor are square, also when they do not fill the last row.
    let uv = (g.xy + 0.5) / (look.out * min(look.k, 1.0));
    return light(vec2f(dot(look.turn.xy, uv), dot(look.turn.zw, uv)) + look.move_by) * g.z;
}

@fragment
fn scene(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let q = place(at) - 0.5;
    let n = i32(now.extra);
    let edge = look.ca * 0.010;
    let side = look.split * 14.0 * look.u;
    // The pixels of a sensor see a little of their neighbours. `sigma` says how much, 0 is an even square.
    let reach = select(1.0, now.sigma * 6.0, now.sigma > 0.0);
    var sum = vec3f(0.0);
    var all = 0.0;
    for (var y = 0; y < n; y++) {
        for (var x = 0; x < n; x++) {
            let d = ((vec2f(f32(x), f32(y)) + 0.5) / f32(n) - 0.5) * reach;
            let w = select(1.0, exp(-dot(d, d) / (2.0 * now.sigma * now.sigma)), now.sigma > 0.0);
            let p = q + d * now.scale;
            var c: vec3f;
            if (edge > 0.0 || side > 0.0) {
                let m = look.work * 0.5;
                c = vec3f(
                    taken(m + (p - m) * (1.0 - edge) + vec2f(side, 0.0)).r,
                    taken(p).g,
                    taken(m + (p - m) * (1.0 + edge) - vec2f(side, 0.0)).b);
            } else { c = taken(p); }
            sum += c * w;
            all += w;
        }
    }
    return vec4f(min(sum / all * look.gain, vec3f(1000.0)), 1.0);
}

@fragment
fn blur(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let size = vec2f(textureDimensions(t0));
    let uv = in_part(place(at), now.from0);
    let by = now.dir / size;
    let fall = -0.5 / (now.sigma * now.sigma);
    var sum = textureSampleLevel(t0, smooth_, uv, 0.0);
    var all = 1.0;
    let far = min(i32(ceil(now.sigma * 3.0)), 60);
    // Two pixels with one look: between them, where their weights balance.
    for (var i = 1; i <= far; i += 2) {
        let a = exp(f32(i * i) * fall);
        let b = select(0.0, exp(f32((i + 1) * (i + 1)) * fall), i < far);
        let w = a + b;
        let d = (f32(i) + b / w) * by;
        sum += (textureSampleLevel(t0, smooth_, uv + d, 0.0) + textureSampleLevel(t0, smooth_, uv - d, 0.0)) * w;
        all += 2.0 * w;
    }
    return sum / all;
}

// ---- 3: light in the film, made small ----

fn hot(x: vec3f) -> vec3f {
    return min(x * clamp((max(x.r, max(x.g, x.b)) - 0.75) / 1.45, 0.0, 1.0), vec3f(7.0));
}
// `extra` 1 keeps only what is bright, 0 keeps all. `sigma` is the number of looks in each direction.
@fragment
fn small(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let n = i32(now.sigma);
    var sum = vec3f(0.0);
    for (var y = 0; y < n; y++) {
        for (var x = 0; x < n; x++) {
            let c = from0(p + ((vec2f(f32(x), f32(y)) + 0.5) / f32(n) - 0.5) * now.scale);
            sum += select(c, hot(c), now.extra > 0.5);
        }
    }
    return vec4f(sum / f32(n * n), 1.0);
}

// ---- 4 and 5: curve and colour ----

fn coloured(c: vec3f) -> vec3f {
    let n = look.table;
    return textureSampleLevel(table, smooth_, (clamp(c, vec3f(0.0), vec3f(1.0)) * (n - 1.0) + 0.5) / n, 0.0).rgb;
}

@fragment
fn develop(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let uv = p / look.work;
    var x = from0(p);
    if (look.halo > 0.0 || look.glow > 0.0) {
        let near = textureSampleLevel(t1, smooth_, uv, 0.0).rgb;
        let middle = textureSampleLevel(t2, smooth_, uv, 0.0).rgb;
        let wide = textureSampleLevel(t3, smooth_, uv, 0.0).rgb;
        x += look.halo * near * vec3f(0.55, 0.13, 0.03) + look.glow * (middle * 0.22 + wide * 0.30);
    }
    if (look.mist > 0.0) {
        x += look.mist * 0.5 * (textureSampleLevel(t4, smooth_, uv, 0.0).rgb - from0(p) * 0.55);
    }
    let n = (p - 0.5 - look.work * 0.5) / (look.work.x * 0.5);
    let r = length(n) / length(vec2f(1.0, look.work.y / look.work.x));
    x *= 1.0 - look.vig * 0.85 * pow(clamp((r - 0.25) / 0.75, 0.0, 1.0), 1.6);
    let c = film(max(x, vec3f(0.0)));
    return vec4f(mix(c, coloured(c), look.strength), 1.0);
}

// ---- 6: sensor or film ----

const GRAIN_TILE = 512.0;
const GRAIN_SIZE = 1.5;
// Two layers that are turned against each other, so that the eye finds no pattern.
fn dice(p: vec2f, size: f32) -> vec4f {
    let s = GRAIN_SIZE / max(size, 0.35);
    let a = p * s / GRAIN_TILE + look.dice.xy;
    let b = vec2f(p.x * 0.8 - p.y * 0.6, p.x * 0.6 + p.y * 0.8) * s / GRAIN_TILE + look.dice.zw;
    return (textureSampleLevel(noise, around, a, 0.0) + textureSampleLevel(noise, around, b, 0.0)) * 0.7071;
}

@fragment
fn sensor(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    var y = from0(p);
    let l = dot(y, REC);
    let amp = clamp(1.0 - pow(abs(l - 0.42) * 1.35, 1.6), 0.12, 1.0);
    if (look.sharp > 0.0) {
        y += look.sharp * 1.3 * (y - textureSampleLevel(t1, smooth_, in_part(p, now.from1), 0.0).rgb);
    }
    if (look.cn > 0.0) { y += look.cn * 0.09 * amp * dice(p, look.cn_size).rgb * vec3f(1.0, 0.5, 1.3); }
    if (look.grain > 0.0) { y += look.grain * 0.10 * amp * dice(p + 211.0, look.grain_size).a; }
    if (look.pal > 1.0) {
        var order = array<f32, 16>(0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
        let c = vec2u(p) % 4u;
        let steps = look.pal - 1.0;
        y = round(clamp(y, vec3f(0.0), vec3f(1.0)) * steps + order[c.y * 4u + c.x] / 16.0 - 0.47) / steps;
    }
    return vec4f(y, 1.0);
}

// ---- 7: the tape ----

@fragment
fn as_lab(@builtin(position) at: vec4f) -> @location(0) vec4f {
    return vec4f(to_lab(clamp(from0(place(at)), vec3f(0.0), vec3f(1.0))), 1.0);
}

fn hash(n: vec2f) -> vec4f {
    var v = fract(vec4f(n.xyx, n.y) * vec4f(0.1031, 0.1030, 0.0973, 0.1099));
    v += dot(v, v.wzxy + 33.33);
    return fract((v.xxyz + v.yzzw) * v.zywx);
}

// How far a line of the tape is moved sideways.
fn shake(y: f32) -> f32 {
    if (look.jit <= 0.0) { return 0.0; }
    // Rows are as thick as two of a picture that is 1000 wide.
    let row = vec2f(y / look.out_u * GRAIN_SIZE / 2.0 / GRAIN_TILE + look.dice2.x, look.dice2.y);
    return textureSampleLevel(noise, around, row, 0.0).r * 0.376 * look.jit * 9.0 * look.out_u;
}

fn work_place(q: vec2f) -> vec2f {
    if (look.k >= 1.0) { return q + 0.5; }
    if (look.hard > 0.5) { return min(floor(q * look.k), look.work - 1.0) + 0.5; }
    return (q + 0.5) * look.k;
}

@fragment
fn finish(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let q = place(at) - 0.5;
    let p = work_place(q + vec2f(shake(q.y), 0.0));
    var y = from0(p);
    if (look.bleed > 0.0) {
        // t0 holds brightness and colour here, t1 the colour that ran.
        let run = textureSampleLevel(t1, smooth_, in_part(p - vec2f(look.bleed_shift, 0.0), now.from1), 0.0).yz;
        y = to_rgb(vec3f(y.x, run));
    }
    if (look.scan > 0.0) {
        let line = q.y / (3.2 * max(look.out_u, 0.35));
        y *= 1.0 - look.scan * 0.30 * f32(line % 2.0 < 1.0);
    }
    y += marks(q);
    if (look.leak > 0.0) {
        let n = (q - look.out * 0.5) / (look.out.x * 0.5);
        let e = sign(look.dice2.z - 0.5);
        let d = (n.x - e * 1.05) / 0.42;
        let t = exp(-d * d) * (0.55 + 0.45 * sin(n.y * 2.0 + look.dice2.w * 6.0));
        y = 1.0 - (1.0 - clamp(y, vec3f(0.0), vec3f(1.0))) * (1.0 - look.leak * t * vec3f(1.0, 0.42, 0.10));
    }
    // Half a step of the screen, so that skies have no edges.
    // When more steps follow, the last one does it.
    y += (hash(q + look.dice.xy * 97.0).rgb - 0.5) * look.dither * (1.0 - now.extra);
    return vec4f(clamp(y, vec3f(0.0), vec3f(1.0)), 1.0);
}

// ---- 8: the object ----

fn marks(q: vec2f) -> f32 {
    var m = 0.0;
    let u = look.out_u;
    if (look.dust > 0.0) {
        // One speck at most in each field of a net of 14 fields across.
        let field = look.out.x / 14.0;
        let at = floor(q / field);
        let h = hash(at + look.dice2.xy * 1000.0);
        let fields = 14.0 * ceil(look.out.y / field);
        if (h.x < look.dust * 110.0 / fields) {
            let d = q - (at + 0.08 + 0.84 * h.yz) * field;
            let s = 0.8 * max(u, 0.5);
            m += exp(-dot(d, d) / (2.0 * s * s)) * (0.4 + 0.6 * h.w) * 0.7;
        }
    }
    if (look.scr > 0.0) {
        let count = i32(look.scr * 100.0 / 14.0) + 1;
        for (var i = 0; i < count; i++) {
            let x = hash(vec2f(f32(i), 7.0) + look.dice2.zw * 1000.0).x * look.out.x;
            let d = (q.x - x - 3.0 * u * sin(q.y / look.out.y * 4.0)) / (1.1 * max(u, 0.5));
            m += 0.35 * exp(-d * d);
        }
    }
    return m;
}

// ---- two pictures at a time ----

// t0 the picture on the left of a line, t1 the one on its right. `dir.x` is the line, 0 to 1 across, `dir.y` how wide the
// step between them is. `sigma` over 0 mixes them everywhere instead, as much as it says.
@fragment
fn beside(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let uv = at.xy / look.out;
    let a = textureSampleLevel(t0, smooth_, uv, 0.0).rgb;
    let b = textureSampleLevel(t1, smooth_, uv, 0.0).rgb;
    let step = clamp((uv.x - now.dir.x) / max(now.dir.y, 1e-4) + 0.5, 0.0, 1.0);
    let part = select(step * step * (3.0 - 2.0 * step), now.sigma, now.sigma > 0.0);
    let y = mix(a, b, part) + (hash(at.xy + look.dice.xy * 97.0).rgb - 0.5) * now.extra;
    return vec4f(clamp(y, vec3f(0.0), vec3f(1.0)), 1.0);
}
