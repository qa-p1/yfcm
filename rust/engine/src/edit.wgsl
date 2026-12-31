// What a person changes on a shot. This file stands behind yfcm.wgsl and extras.wgsl, and `taken` of yfcm.wgsl, which
// takes light from the source, is the one below: so every pass that reads light reads the changed negative, whatever
// glass is in front of it. It is only made ready when a recipe asks for it.
//
// Places are parts of the upright negative with its longer side as 1 (`m`), so they stay on their things when the picture
// is cut, turned or bent by glass. t3 holds the guide, t4 and t5 drawn places, t6 depth, t7 the colour of haze.

struct Local {
    // kind (1 circle, 2 line, 3 drawn), number of the drawn picture, much, soft
    kind: vec4f,
    // the middle, half sizes
    at: vec4f,
    // cosine and sine of its angle, turned inside out
    turn: vec4f,
    a: vec4f, b: vec4f, c: vec4f, d: vec4f,
}
struct Edit {
    // from the picture (0 to 1) to the upright negative (0 to 1), and from there to the source
    cut0: vec4f, cut1: vec4f, cut2: vec4f,
    up: vec4f,
    // moved by, and the size of the negative
    up_by: vec4f,
    // bend, red, blue, corners
    lens: vec4f,
    // changed parts, spots, whether there is a lamp, whether there is a guide
    count: vec4f,
    lamp: vec4f, lamp2: vec4f,
    // steps of light, contrast, highlights, shadows; white, black, brilliance, clarity; warmth, tint, saturation,
    // vibrance; haze
    a: vec4f, b: vec4f, c: vec4f, d: vec4f,
    // sharp, texture, skin, whether any of the eight colours changes
    detail: vec4f,
    sh: vec4f, mid: vec4f, hl: vec4f, split: vec4f,
    // balance, whether there are curves, a curve for brightness, wheels
    print: vec4f,
    // turn of the hue, strength, brightness, where it stands
    colours: array<vec4f, 8>,
    locals: array<Local, 12>,
    // place and place of the cover, then the size
    spots: array<vec4f, 80>,
}
@group(0) @binding(15) var<uniform> edit: Edit;

fn negative_size() -> vec2f { return edit.up_by.zw; }
fn negative(m: vec2f) -> vec3f {
    let n = clamp(m / negative_size(), vec2f(0.0), vec2f(1.0));
    return light(vec2f(dot(edit.up.xy, n), dot(edit.up.zw, n)) + edit.up_by.xy);
}

// A spot takes the picture of another place, and the light on its rim, so that no edge is left: what the cover has too much
// or too little on the rim is taken off inside, more the nearer the rim is.
const RIM = 24;
fn healed(m: vec2f) -> vec3f {
    var spot = -1;
    for (var i = 0; i < i32(edit.count.y); i++) {
        if (distance(m, edit.spots[i * 2].xy) < edit.spots[i * 2 + 1].x) { spot = i; }
    }
    var s = vec4f(m, m);
    var size = 1.0;
    if (spot >= 0) {
        s = edit.spots[spot * 2];
        size = edit.spots[spot * 2 + 1].x;
    }
    let d = m - s.xy;
    var own = vec3f(0.0);
    var cover = vec3f(0.0);
    var rim = vec3f(0.0);
    var sum = vec3f(0.0);
    var all = 0.0;
    // One place in the text that reads the light, because each one more makes the shader slower to make ready.
    for (var k = 0; k < select(1, 2 + 2 * RIM, spot >= 0); k++) {
        var p = m;
        var b = vec2f(0.0);
        if (k == 1) { p = s.zw + d; }
        if (k > 1) {
            let n = (k - 2) / 2;
            b = turned(f32(n) * 2.0 * PI / f32(RIM)) * size * (1.0 + 0.10 * f32(n % 3));
            p = select(s.zw, s.xy, k % 2 == 0) + b;
        }
        let c = negative(p);
        if (k == 0) { own = c; } else if (k == 1) { cover = c; } else if (k % 2 == 0) { rim = c; } else {
            let far = b - d;
            let w = 1.0 / (dot(far, far) + size * size * 0.002);
            sum += w * (rim + 0.002) / (c + 0.002);
            all += w;
        }
    }
    if (spot < 0) { return own; }
    return mix(cover * clamp(sum / all, vec3f(0.2), vec3f(5.0)), own, smoothstep(0.90, 1.0, length(d) / size));
}

// ---- where a change is at work ----

fn drawn(which: i32, n: vec2f) -> f32 {
    if (which < 4) { return textureSampleLevel(t4, smooth_, n, 0.0)[which]; }
    return textureSampleLevel(t5, smooth_, n, 0.0)[which - 4];
}

fn there(i: i32, m: vec2f) -> f32 {
    let l = edit.locals[i];
    var v = 0.0;
    let d = m - l.at.xy;
    let p = vec2f(d.x * l.turn.x + d.y * l.turn.y, d.y * l.turn.x - d.x * l.turn.y);
    if (l.kind.x < 1.5) {
        v = 1.0 - smoothstep(1.0 - clamp(l.kind.w, 0.02, 1.0), 1.0, length(p / l.at.zw));
    } else if (l.kind.x < 2.5) {
        v = 1.0 - smoothstep(-1.0, 1.0, p.y / max(l.at.z, 0.002));
    } else {
        v = drawn(i32(l.kind.y), m / negative_size());
    }
    return select(v, 1.0 - v, l.turn.z > 0.5) * l.kind.z;
}

// ---- light and colour of the negative ----

fn lab_of(l: vec3f) -> vec3f {
    let m = cube_root(vec3f(
        dot(l, vec3f(0.4122214708, 0.5363325363, 0.0514459929)),
        dot(l, vec3f(0.2119034982, 0.6806995451, 0.1073969566)),
        dot(l, vec3f(0.0883024619, 0.2817188376, 0.6299787005))));
    return vec3f(
        dot(m, vec3f(0.2104542553, 0.793617785, -0.0040720468)),
        dot(m, vec3f(1.9779984951, -2.428592205, 0.4505937099)),
        dot(m, vec3f(0.0259040371, 0.7827717662, -0.808675766)));
}
// Steps of light over middle grey.
fn stops(c: vec3f) -> f32 { return log2(max(bright(c), 1e-5) / 0.18); }
fn soft_above(x: f32) -> f32 { return log2(1.0 + exp2(min(x * 2.0, 60.0))) * 0.5; }

// The line of the screen for contrast, white and black. It never falls.
fn toned(v: f32, contrast: f32, white: f32, black: f32) -> f32 {
    var y = v + contrast * 0.105 * sin((v - 0.5) * 2.0 * PI) * (1.0 - abs(v - 0.5) * 0.6);
    y += white * 0.22 * y * y * y;
    let d = 1.0 - clamp(y, 0.0, 1.0);
    y += black * select(0.11, 0.18, black > 0.0) * d * d * d * d;
    return clamp(y, 0.0, 1.0);
}

fn hue_part(hue: f32) -> vec3f {
    // Between two neighbours on the circle their changes flow into each other.
    for (var i = 0; i < 8; i++) {
        let a = edit.colours[i];
        let b = edit.colours[(i + 1) % 8];
        let wide = (b.w - a.w + 2.0 * PI) % (2.0 * PI);
        let far = (hue - a.w + 4.0 * PI) % (2.0 * PI);
        if (far < wide + 0.001) { return mix(a.xyz, b.xyz, smoothstep(0.12, 0.88, far / wide)); }
    }
    return vec3f(0.0);
}

fn changed(from_: vec3f, m: vec2f) -> vec3f {
    var a = edit.a;
    var b = edit.b;
    var c = edit.c;
    var haze = edit.d.x;
    for (var i = 0; i < i32(edit.count.x); i++) {
        let w = there(i, m);
        a += w * edit.locals[i].a;
        b += w * edit.locals[i].b;
        c += w * edit.locals[i].c;
        haze += w * edit.locals[i].d.x;
    }
    var x = from_;
    let l0 = stops(x);
    var g = vec4f(1.0, 0.0, 0.0, 0.0);
    if (edit.count.w > 0.5) { g = textureSampleLevel(t3, smooth_, m / negative_size(), 0.0); }
    haze = clamp(haze, -1.0, 1.0);
    if (haze != 0.0) {
        // Haze is light of the sky that lies over far things. Its darkest colour tells how much of it there is.
        let seen = textureSampleLevel(t7, smooth_, vec2f(0.5), 0.0).rgb;
        // Half of its colour only: a lamp or an evening sky is not haze.
        let air = mix(vec3f(bright(seen)), seen, 0.45);
        let veil = clamp(g.z * l0 + g.w, 0.0, 1.0);
        if (haze > 0.0) {
            // No place holds more haze than its own darkest colour. Without this, dark things before a bright sky would get
            // a black rim, because beside them the guide still speaks of the sky.
            let own = x / max(air, vec3f(1e-4));
            let t = max(1.0 - 0.84 * haze * min(veil, min(own.r, min(own.g, own.b))), 0.22);
            x = (x - air * (1.0 - t)) / t;
        } else {
            x = mix(x, air * 0.75, -haze * (0.12 + 0.50 * veil));
        }
    }
    var l = stops(x) + a.x;
    // The large, even parts of the picture. Edges stay in them, so no rim of light grows around things.
    let base = g.x * l0 + g.y + l - l0;
    x *= exp2(a.x);
    let shadows = clamp(a.w + 0.45 * b.z, -1.0, 1.2);
    let lights = clamp(a.z - 0.40 * b.z, -1.2, 1.0);
    let dark = soft_above(-0.8 - base);
    let over = soft_above(base - 0.5);
    var by = 0.0;
    if (shadows > 0.0) { by += 4.0 * (1.0 - exp(-dark * 0.72 * shadows / 4.0)); } else { by += shadows * 0.55 * min(dark, 6.0); }
    if (lights < 0.0) { by += lights * 0.56 * over; } else { by += 1.8 * (1.0 - exp(-over * 0.55 * lights / 1.8)); }
    let middle = exp(-base * base / 14.0);
    by += (l - base) * (clamp(b.w, -1.0, 1.0) * 0.75 * middle + b.z * 0.28);
    x *= exp2(by);
    if (a.y != 0.0 || b.x != 0.0 || b.y != 0.0) {
        let y = clamp(bright(x), 0.0, 7.2);
        let to = film_back(vec3f(toned(film(vec3f(y)).x, clamp(a.y, -1.0, 1.0), clamp(b.x, -1.0, 1.0), clamp(b.y, -1.0, 1.0)))).x;
        // Light keeps its colour. Where there is none, grey comes.
        x = mix(vec3f(to), x * to / max(y, 1e-6), smoothstep(0.0, 0.004, y));
    }
    if (c.x != 0.0 || c.y != 0.0) {
        let w = exp2(vec3f(c.x * 0.75, -c.y * 0.45, -c.x * 0.75));
        x *= w / dot(w, REC);
    }
    if (c.z != 0.0 || c.w != 0.0 || edit.detail.w > 0.5) {
        let k = lab_of(x);
        var strong = length(k.yz);
        var hue = atan2(k.z, k.y);
        var y = k.x;
        let part = strong / max(y, 0.05);
        var s = max(1.0 + c.z, 0.0);
        // Vibrance helps weak colours, and leaves skin alone.
        let skin = exp(-(hue - 0.95) * (hue - 0.95) / 0.18) * smoothstep(0.02, 0.10, part);
        s *= 1.0 + clamp(c.w, -1.0, 1.5) * select(0.75, 1.1 * (1.0 - smoothstep(0.04, 0.30, part)), c.w > 0.0) * (1.0 - 0.55 * skin);
        if (edit.detail.w > 0.5) {
            let e = hue_part(hue);
            let sure = smoothstep(0.012, 0.07, part);
            hue += e.x * sure;
            s *= 1.0 + e.y * sure * select(1.0, 1.1, e.y > 0.0);
            y *= 1.0 + e.z * 0.34 * sure * min(part * 4.0, 1.0);
        }
        strong *= max(s, 0.0);
        x = raw_rgb(vec3f(y, cos(hue) * strong, sin(hue) * strong));
        // Colours that no light has lose strength until they are one.
        let least = min(x.r, min(x.g, x.b));
        if (least < 0.0) {
            let grey = max(bright(x), 0.0);
            x = grey + (x - grey) * grey / max(grey - least, 1e-6);
        }
    }
    return max(x, vec3f(0.0));
}

// A soft lamp that lies on the shape of what is near.
fn lit(m: vec2f) -> vec3f {
    let size = negative_size();
    let e = 0.006;
    let d = textureSampleLevel(t6, smooth_, m / size, 0.0).r;
    let dx = textureSampleLevel(t6, smooth_, (m + vec2f(e, 0.0)) / size, 0.0).r - textureSampleLevel(t6, smooth_, (m - vec2f(e, 0.0)) / size, 0.0).r;
    let dy = textureSampleLevel(t6, smooth_, (m + vec2f(0.0, e)) / size, 0.0).r - textureSampleLevel(t6, smooth_, (m - vec2f(0.0, e)) / size, 0.0).r;
    let tall = 0.30;
    let n = normalize(vec3f(-dx * tall / (2.0 * e), -dy * tall / (2.0 * e), 1.0));
    let way = vec3f(edit.lamp.xy - m, tall * (1.0 - d) + 0.06 + 0.40 * edit.lamp.z);
    let far = length(way);
    let facing = max(dot(n, way / far) * 0.85 + 0.15, 0.0);
    let on = facing * facing / (0.35 + far * far * 7.0) * smoothstep(0.12, 0.55, d);
    let tone = exp2(vec3f(edit.lamp2.x * 0.55, 0.0, -edit.lamp2.x * 0.55));
    return 1.0 + edit.lamp.w * 1.5 * on * tone;
}

fn taken(q: vec2f) -> vec3f {
    let g = glass(q);
    let uv = vec3f((g.xy + 0.5) / (look.out * min(look.k, 1.0)), 1.0);
    let h = vec3f(dot(edit.cut0.xyz, uv), dot(edit.cut1.xyz, uv), dot(edit.cut2.xyz, uv));
    let size = negative_size();
    let middle = size * 0.5;
    var d = (h.xy / h.z - 0.5) * size;
    let corner = dot(middle, middle);
    let k = edit.lens.x * 0.28;
    let near = min(middle.x, middle.y);
    // The nearer edge, or the corner, stays where it is, so nothing outside of the negative is seen.
    let still = select(1.0, near * near / corner, k > 0.0);
    d *= (1.0 - k * dot(d, d) / corner) / (1.0 - k * still);
    let m = middle + d;
    // Red and blue go their own way only when a lens did not bring them together.
    let parts = select(1, 3, edit.lens.y != 0.0 || edit.lens.z != 0.0);
    var c = vec3f(0.0);
    for (var i = 0; i < parts; i++) {
        let by = select(vec3f(0.0), vec3f(edit.lens.y, 0.0, edit.lens.z), parts == 3)[i];
        let seen = healed(middle + d * (1.0 - by * 0.006));
        if (parts == 1) { c = seen; } else { c[i] = seen[i]; }
    }
    let r = dot(d, d) / corner;
    let corners = 1.0 + edit.lens.w * select(0.62, 0.95, edit.lens.w > 0.0) * r;
    c *= corners * corners;
    if (edit.count.z > 0.5) { c *= lit(m); }
    return changed(c, m) * g.z;
}

// ---- the guide: large even parts, and haze ----

// The whole negative, small.
@fragment
fn glimpse(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let n = i32(now.sigma);
    var sum = vec3f(0.0);
    for (var i = 0; i < n * n; i++) {
        let d = (vec2f(f32(i % n), f32(i / n)) + 0.5) / f32(n) - 0.5;
        sum += min(negative((p + d * now.scale) * negative_size()), vec3f(100.0));
    }
    return vec4f(sum / f32(n * n), 1.0);
}

// The brightest hazy place, one pixel large. t0 the small negative.
@fragment
fn air(@builtin(position) at: vec4f) -> @location(0) vec4f {
    var sum = vec3f(1e-4);
    var all = 1e-4;
    for (var i = 0; i < 1024; i++) {
        let c = textureSampleLevel(t0, smooth_, (vec2f(f32(i % 32), f32(i / 32)) + 0.5) / 32.0, 0.0).rgb;
        let d = min(min(c.r, min(c.g, c.b)), 1.5);
        let w = d * d * d * d;
        sum += c * w;
        all += w;
    }
    return vec4f(sum / all, 1.0);
}

// Brightness, its square, haze, and both together. t0 the small negative, t1 the colour of haze.
@fragment
fn guide_in(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let size = vec2f(textureDimensions(t0));
    let l = stops(textureSampleLevel(t0, smooth_, p, 0.0).rgb);
    let air_ = textureSampleLevel(t1, smooth_, vec2f(0.5), 0.0).rgb;
    var least = 1.0;
    for (var i = 0; i < 25; i++) {
        let d = vec2f(f32(i % 5), f32(i / 5)) - 2.0;
        let c = textureSampleLevel(t0, smooth_, p + d * 2.0 / size, 0.0).rgb / max(air_, vec3f(1e-3));
        least = min(least, min(c.r, min(c.g, c.b)));
    }
    return vec4f(l, l * l, least, l * least);
}

// How brightness and haze follow the picture at each place.
@fragment
fn guide_out(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let m = textureSampleLevel(t0, smooth_, place(at), 0.0);
    let spread = max(m.y - m.x * m.x, 0.0);
    let a = spread / (spread + 0.55);
    let c = (m.w - m.x * m.z) / (spread + 0.10);
    return vec4f(a, m.x - a * m.x, c, m.z - c * m.x);
}

// ---- detail: on the light of the sensor, in roots, where noise is as strong in the dark as in the light ----

@fragment
fn root(@builtin(position) at: vec4f) -> @location(0) vec4f {
    return vec4f(sqrt(max(from0(place(at)), vec3f(0.0))), 1.0);
}

// One round of smoothing that stops at edges. `dir.x` is the distance of the looks, `sigma` how much brightness may
// differ, `extra` how much colour may.
@fragment
fn calm(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let c = from0(p);
    let y = bright(c);
    let k = c - y;
    var kernel = array<f32, 3>(0.375, 0.25, 0.0625);
    var sum_y = 0.0;
    var all_y = 0.0;
    var sum_k = vec3f(0.0);
    var all_k = 0.0;
    for (var i = 0; i < 25; i++) {
        let o = vec2f(f32(i % 5), f32(i / 5)) - 2.0;
        let s = from0(p + o * now.dir.x);
        let w = kernel[i32(abs(o.x))] * kernel[i32(abs(o.y))];
        let sy = bright(s);
        let dy = (sy - y) * (sy - y);
        let dk = s - sy - k;
        let wy = w * exp(-dy / (2.0 * now.sigma * now.sigma));
        let wk = w * exp(-(dot(dk, dk) + dy * 0.35) / (2.0 * now.extra * now.extra));
        sum_y += wy * sy;
        all_y += wy;
        sum_k += wk * (s - sy);
        all_k += wk;
    }
    return vec4f(max(sum_y / all_y + sum_k / all_k, vec3f(0.0)), 1.0);
}

fn held(v: vec3f, far: f32) -> vec3f {
    let l = length(v) / far;
    return v / (1.0 + l * l);
}

// Back to light, with what was asked for. t1 a little soft, t2 softer, t3 the small picture that is softest.
@fragment
fn crisp(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let uv = in_part(p, now.from0);
    var v = textureSampleLevel(t0, smooth_, uv, 0.0).rgb;
    let e = edit.detail;
    if (e.y != 0.0 || e.z > 0.0) {
        let wide = rounded(t3, p / look.work).rgb;
        let band = textureSampleLevel(t2, smooth_, uv, 0.0).rgb - wide;
        v += e.y * select(0.75, 1.0, e.y > 0.0) * held(band, 0.16);
        if (e.z > 0.0) {
            let k = lab_of(wide * wide);
            let part = length(k.yz) / max(k.x, 0.05);
            let hue = atan2(k.z, k.y);
            let skin = exp(-(hue - 0.90) * (hue - 0.90) / 0.16) * smoothstep(0.025, 0.06, part) * (1.0 - smoothstep(0.26, 0.38, part));
            v -= e.z * 0.85 * skin * held(band, 0.075);
        }
    }
    if (e.x > 0.0) {
        let d = bright(v - textureSampleLevel(t1, smooth_, uv, 0.0).rgb);
        let far = sign(d) * max(abs(d) - 0.004, 0.0);
        v += e.x * 1.9 * far / (1.0 + abs(far) * 6.0);
    }
    v = max(v, vec3f(0.0));
    return vec4f(min(v * v, vec3f(1000.0)), 1.0);
}

// ---- the print: curves and tones on the finished colours, before the grain ----

// The strongest colour of the screen with this hue and brightness. Found in halves and not in steps, or two pixels that are
// nearly the same could come out apart.
fn screened(lab: vec3f) -> vec3f {
    let k = vec3f(clamp(lab.x, 0.0, 1.0), lab.yz);
    var low = 0.0;
    var high = 1.0;
    var part = 1.0;
    for (var i = 0; i < 9; i++) {
        let r = raw_rgb(vec3f(k.x, k.yz * part));
        if (min(r.x, min(r.y, r.z)) < -0.0005 || max(r.x, max(r.y, r.z)) > 1.0005) { high = part; } else { low = part; }
        if (low >= 1.0) { break; }
        part = (low + high) * 0.5;
    }
    return to_srgb(clamp(raw_rgb(vec3f(k.x, k.yz * low)), vec3f(0.0), vec3f(1.0)));
}

@fragment
fn print_(@builtin(position) at: vec4f) -> @location(0) vec4f {
    var y = clamp(from0(place(at)), vec3f(0.0), vec3f(1.0));
    let p = edit.print;
    if (p.y > 0.5) {
        let u = (y * 1023.0 + 0.5) / 1024.0;
        y = vec3f(
            textureSampleLevel(t1, smooth_, vec2f(u.r, 0.5), 0.0).r,
            textureSampleLevel(t1, smooth_, vec2f(u.g, 0.5), 0.0).g,
            textureSampleLevel(t1, smooth_, vec2f(u.b, 0.5), 0.0).b);
    }
    if (p.z > 0.5 || p.w > 0.5) {
        var k = to_lab(y);
        if (p.z > 0.5) { k.x = textureSampleLevel(t1, smooth_, vec2f((clamp(k.x, 0.0, 1.0) * 1023.0 + 0.5) / 1024.0, 0.5), 0.0).a; }
        if (p.w > 0.5) {
            let l = k.x;
            let shade = (1.0 - l) * (1.0 - l);
            let middle = 4.0 * l * (1.0 - l);
            let light_ = l * l * (1.0 - 0.55 * pow(l, 8.0));
            var by = edit.sh.xy * shade * 1.5 + edit.mid.xy * middle + edit.hl.xy * light_;
            // Brightness of a wheel moves its own part and leaves black and white where they are.
            k.x += edit.sh.z * 0.55 * l * shade + edit.mid.z * 0.12 * middle + edit.hl.z * 0.55 * l * l * (1.0 - l);
            let at_ = 0.5 - p.x * 0.3;
            let up = smoothstep(at_ - 0.32, at_ + 0.32, l);
            by += edit.split.xy * (1.0 - up) + edit.split.zw * up;
            // Black stays black, and paper stays nearly white.
            by *= (1.0 - exp(-l * 9.0)) * (1.0 - 0.6 * smoothstep(0.86, 1.0, l));
            k = vec3f(k.x, k.yz + by);
        }
        y = screened(k);
    }
    return vec4f(y, 1.0);
}
