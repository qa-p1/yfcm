// What is not sharp, out of light and depth. Depth is 1 for near and 0 for far, and grows with one over the distance, so
// blur grows evenly with it. Everything here is light, with middle grey at 0.18, and stands as the original lies.

struct Go {
    // from a place in the picture to one in the picture of depth, both from 0 to 1
    map: vec4f, map_by: vec4f,
    // pixels that are drawn, and pixels of what is read
    size: vec2f, from_: vec2f,
    // depth of what is sharp, how blur grows with depth and where it ends (parts of the long side), pixels that a small
    // blur reaches in full size
    focus: f32, gain: f32, most: f32, reach: f32,
    // long side of what is drawn, how many looks, 0 even, 1 cat's eyes, 2 swirl, area of the shape at radius 1
    long: f32, count: f32, kind: f32, area: f32,
    // darker, without colour, how much of another colour
    back: vec4f, colour: vec4f,
    // how quickly light falls off
    fall: vec4f,
    // where the camera went, the depth that stands still, how much of the edge is left out
    moved: vec4f,
}
@group(0) @binding(0) var<uniform> go: Go;
@group(0) @binding(1) var smooth_: sampler;
@group(0) @binding(2) var t0: texture_2d<f32>;
@group(0) @binding(3) var t1: texture_2d<f32>;
@group(0) @binding(4) var t2: texture_2d<f32>;
@group(0) @binding(5) var t3: texture_2d<f32>;
@group(0) @binding(6) var t4: texture_2d<f32>;

struct Two { @location(0) a: vec4f, @location(1) b: vec4f }

@vertex
fn whole(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(f32(i32(i & 1u) * 4 - 1), f32(i32(i >> 1u) * 4 - 1), 0.0, 1.0);
}

fn bright(c: vec3f) -> f32 { return dot(c, vec3f(0.2126, 0.7152, 0.0722)); }
fn eye(c: vec3f) -> vec3f { return pow(clamp(c, vec3f(0.0), vec3f(4.0)), vec3f(1.0 / 3.0)); }
fn inside(p: vec2i, t: texture_2d<f32>) -> vec2i { return clamp(p, vec2i(0), vec2i(textureDimensions(t)) - 1); }

// How strong the blur of something this near is, in pixels of what is drawn. Above 0 it is behind what is sharp.
fn blur(d: f32) -> f32 {
    let x = go.focus - d;
    // Somebody is not flat: a little around the sharp place stays sharp too.
    return clamp(sign(x) * max(abs(x) - 0.045, 0.0) * go.gain, -go.most, go.most) * go.long;
}

// Light of a lamp beside the lens gets less with the square of the way.
fn fell(d: f32) -> f32 {
    if (go.fall.x <= 0.0) { return 1.0; }
    let k = (d + 0.16) / (go.focus + 0.16);
    return mix(1.0, clamp(k * k, 0.012, 2.2), go.fall.x);
}

// A smaller copy.
@fragment
fn small(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let k = go.from_ / go.size;
    let n = i32(clamp(ceil(max(k.x, k.y) / 2.0), 1.0, 7.0));
    var sum = vec3f(0.0);
    var most = 0.0;
    for (var j = 0; j < n; j++) {
        for (var i = 0; i < n; i++) {
            let p = (floor(at.xy) + (vec2f(f32(i), f32(j)) + 0.5) / f32(n)) / go.size;
            let c = textureSampleLevel(t0, smooth_, p, 0.0).rgb;
            sum += c;
            most = max(most, max(c.r, max(c.g, c.b)));
        }
    }
    // The brightest pixel goes along: a small light is hardly seen in a mean.
    return vec4f(sum / f32(n * n), most);
}

// Depth with how far it can be believed. Beside an edge it is neither the one nor the other.
@fragment
fn believed(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let here = vec2i(at.xy);
    let own = textureLoad(t0, here, 0).r;
    var low = own;
    var top = own;
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let d = textureLoad(t0, inside(here + vec2i(i, j), t0), 0).r;
            low = min(low, d);
            top = max(top, d);
        }
    }
    let sure = 1.0 - smoothstep(0.06, 0.16, top - low);
    return vec4f(own, max(sure, 0.004), 0.0, 1.0);
}

// Pictures of depth are small and miss the edge by a few pixels. The colours know where it is: each pixel takes the depth
// of those around it that look like it.
@fragment
fn refine(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let cells = vec2f(textureDimensions(t1));
    let c = eye(textureLoad(t0, vec2i(at.xy), 0).rgb);
    let step = max(go.long / max(cells.x, cells.y) * 1.1, 1.0);
    var sum = 0.0;
    var all = 0.0;
    for (var j = -3; j <= 3; j++) {
        for (var i = -3; i <= 3; i++) {
            let o = vec2f(f32(i), f32(j));
            let p = (at.xy + o * step) / go.size;
            if (any(p < vec2f(0.0)) || any(p > vec2f(1.0))) { continue; }
            let e = c - eye(textureSampleLevel(t0, smooth_, p, 0.0).rgb);
            let w = exp(-dot(o, o) / 6.0 - dot(e, e) / 0.0098) + 1e-6;
            let m = vec2f(dot(go.map.xy, p), dot(go.map.zw, p)) + go.map_by.xy;
            let d = textureSampleLevel(t1, smooth_, m, 0.0);
            sum += d.r * w * d.g;
            all += w * d.g;
        }
    }
    return vec4f(sum / all, 0.0, 0.0, 1.0);
}

// Between near and far there is an edge and no slope. A cell in between goes to the side that it is nearer to.
@fragment
fn crisp(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let here = vec2i(at.xy);
    let own = textureLoad(t0, here, 0).r;
    var low = own;
    var top = own;
    for (var j = -2; j <= 2; j++) {
        for (var i = -2; i <= 2; i++) {
            let d = textureLoad(t0, inside(here + vec2i(i, j), t0), 0).r;
            low = min(low, d);
            top = max(top, d);
        }
    }
    let t = clamp((own - low) / max(top - low, 1e-4), 0.0, 1.0);
    let to = mix(low, top, smoothstep(0.38, 0.62, t));
    return vec4f(mix(own, to, smoothstep(0.08, 0.16, top - low)), 0.0, 0.0, 1.0);
}

// How much of each square of four is so bright that the sensor may have cut it off, and how bright all of it is.
@fragment
fn hot(@builtin(position) at: vec4f) -> @location(0) vec4f {
    var sum = 0.0;
    var mean = 0.0;
    let from_ = vec2i(at.xy) * 4;
    for (var j = 0; j < 4; j++) {
        for (var i = 0; i < 4; i++) {
            let s = textureLoad(t0, inside(from_ + vec2i(i, j), t0), 0);
            sum += smoothstep(0.62, 0.95, s.a) / 16.0;
            mean += min(bright(s.rgb), 1.0) / 16.0;
        }
    }
    return vec4f(sum, mean, 0.0, 1.0);
}

// Light with its blur beside it. A small light that stands alone was cut off by the sensor. It gets back what it needs to
// fill its shape, or there would be no shapes at all. A wall in the sun has enough of it already.
@fragment
fn prepare(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let here = vec2i(at.xy);
    let d = textureLoad(t1, here, 0).r;
    let s = textureLoad(t0, here, 0);
    var k = blur(d);
    var peak = 0.0;
    var next = d;
    for (var j = -1; j <= 1; j++) {
        for (var i = -1; i <= 1; i++) {
            let q = inside(here + vec2i(i, j), t0);
            peak = max(peak, textureLoad(t0, q, 0).a);
            next = max(next, textureLoad(t1, q, 0).r);
        }
    }
    var more = 1.0;
    let bright_ = smoothstep(0.62, 0.95, peak);
    if (bright_ > 0.0 && abs(k) > 1.0) {
        // How much of its shape is as bright as it.
        let r = max(abs(k), 2.0);
        let wide = i32(ceil(r / 4.0));
        var sum = vec2f(0.0);
        var all = 0.0;
        for (var j = -wide; j <= wide; j++) {
            for (var i = -wide; i <= wide; i++) {
                let o = (vec2f(vec2i(here / 4) + vec2i(i, j)) + 0.5) * 4.0 - at.xy;
                let w = clamp((r + 3.0 - length(o)) / 4.0, 0.0, 1.0);
                sum += textureLoad(t2, inside(here / 4 + vec2i(i, j), t2), 0).rg * w;
                all += w;
            }
        }
        let share = max(sum.x / all, 1.0 / (go.area * r * r));
        let alone = smoothstep(0.55, 0.92, 1.0 - sum.y / all / peak);
        more = 1.0 + bright_ * alone * clamp(0.62 / share - 1.0, 0.0, 1800.0);
    }
    // This pixel is a mixture of the wall and somebody before it. It gives its colour to nobody, and gets another one.
    if (k > 0.5 && next - d > 0.10) { k = 0.45; }
    return vec4f(min(s.rgb * more * fell(d), vec3f(3e4)), k);
}

// The strongest blur in each square of eight.
@fragment
fn squares(@builtin(position) at: vec4f) -> @location(0) vec4f {
    var most = 0.0;
    let from_ = vec2i(at.xy) * 8;
    for (var j = 0; j < 8; j++) {
        for (var i = 0; i < 8; i++) {
            most = max(most, abs(textureLoad(t0, inside(from_ + vec2i(i, j), t0), 0).a));
        }
    }
    return vec4f(most, 0.0, 0.0, 1.0);
}

// How strong a blur at `o` has to be until it reaches the middle, for shapes that change over the picture.
fn needed(o: vec2f, g: f32, pos: vec2f) -> f32 {
    if (go.kind < 0.5) { return g; }
    if (go.kind < 1.5) {
        // The barrel of the lens covers a part of the light that comes from the side.
        let c = -pos * 0.62 / max(1.0, length(pos) * 0.80);
        let b = -dot(o, c);
        let a = max(1.0 - dot(c, c), 0.05);
        return max(g, (sqrt(b * b + a * dot(o, o)) - b) / a);
    }
    let out = length(pos);
    if (out < 1e-3) { return g; }
    let u = pos / out;
    return length(vec2f(dot(o, u) / (1.0 - 0.66 * min(out, 1.0)), dot(o, vec2f(-u.y, u.x))));
}

// Looks at all pixels around, and takes what reaches this one. What is sharp reaches nobody, so nobody has a glow of
// their own colours around them.
@fragment
fn gather(@builtin(position) at: vec4f) -> Two {
    let here = vec2i(at.xy);
    let own = textureLoad(t0, here, 0).a;
    var most = 0.0;
    let square = here / 8;
    let wide = i32(ceil(go.most * go.long * 1.45 / 8.0));
    for (var j = -wide; j <= wide; j++) {
        for (var i = -wide; i <= wide; i++) {
            most = max(most, textureLoad(t1, inside(square + vec2i(i, j), t1), 0).r);
        }
    }
    var far = vec4f(0.0);
    var near = vec4f(0.0);
    let size = vec2i(go.size);
    let pos = (at.xy - go.size * 0.5) / (go.long * 0.5);
    let behind = own > 0.5;
    let count = i32(go.count);
    for (var i = 0; i < count; i++) {
        // x, y, and how strong a blur has to be until it reaches this place. A table is too long for the numbers.
        let tap = textureLoad(t2, vec2i(i % 64, i / 64), 0);
        if (tap.z > most + 0.5) { break; }
        let q = here + vec2i(tap.xy);
        if (any(q < vec2i(0)) || any(q >= size)) { continue; }
        let s = textureLoad(t0, q, 0);
        let g = needed(tap.xy, tap.z, pos);
        if (s.a > 0.5) {
            // Something further away does not flow over what stands before it.
            let r = select(s.a, min(s.a, own + 1.0), behind);
            let w = clamp(r - g + 0.5, 0.0, 1.0) / (go.area * r * r + 1.0);
            far += vec4f(s.rgb, 1.0) * w;
        } else if (s.a < -0.5) {
            let w = clamp(-s.a - g + 0.5, 0.0, 1.0) / (go.area * s.a * s.a + 1.0);
            near += vec4f(s.rgb, 1.0) * w;
        }
    }
    var out: Two;
    // Weights are small. They are made larger, or half floats would lose them.
    out.a = far * 256.0;
    out.b = near;
    return out;
}

// All together in full size.
@fragment
fn finish(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let light = textureLoad(t0, vec2i(at.xy), 0).rgb;
    let e = eye(light);
    let uv = at.xy / go.size;
    let cells = vec2f(textureDimensions(t1));
    let s = uv * cells - 0.5;
    let base = floor(s);
    var sum = 0.0;
    var all = 0.0;
    for (var j = -1; j <= 2; j++) {
        for (var i = -1; i <= 2; i++) {
            let q = inside(vec2i(base) + vec2i(i, j), t1);
            let o = base + vec2f(f32(i), f32(j)) - s;
            let c = e - eye(textureLoad(t2, q, 0).rgb);
            let w = exp(-dot(o, o) / 1.3 - dot(c, c) / 0.0128) + 1e-6;
            sum += textureLoad(t1, q, 0).r * w;
            all += w;
        }
    }
    let d = sum / all;
    let k = blur(d);
    var c = light * fell(d);
    let strong = abs(k);
    if (strong > 0.6 && go.gain > 0.0) {
        // A little blur is made here, out of all pixels. More comes from the small picture.
        let much = min(strong, go.reach);
        var near_by = vec4f(c, 1.0);
        for (var i = 0; i < 40; i++) {
            let r = sqrt((f32(i) + 0.5) / 40.0) * much;
            let a = f32(i) * 2.399963;
            let p = (at.xy + vec2f(cos(a), sin(a)) * r) / go.size;
            let dq = textureSampleLevel(t1, smooth_, p, 0.0).r;
            let kq = blur(dq) * sign(k);
            let w = clamp(min(kq, strong + 1.0) - r + 0.5, 0.0, 1.0);
            near_by += vec4f(textureSampleLevel(t0, smooth_, p, 0.0).rgb * fell(dq), 1.0) * w;
        }
        c = near_by.rgb / near_by.a;
        if (k > 0.0) {
            let far = textureSampleLevel(t3, smooth_, uv, 0.0);
            if (far.a > 1e-4) { c = mix(c, far.rgb / far.a, smoothstep(go.reach * 0.55, go.reach, strong)); }
        }
    }
    if (go.gain > 0.0) {
        let near = textureSampleLevel(t4, smooth_, uv, 0.0);
        // What is near itself and only a little soft keeps what was made of all pixels.
        let own = select(1.0, smoothstep(go.reach * 0.55, go.reach, strong), k < -0.6);
        if (near.a > 1e-3) { c = mix(c, near.rgb / near.a, smoothstep(0.04, 0.92, near.a) * own); }
    }
    let behind = smoothstep(0.06, 0.15, go.focus - d);
    if (behind > 0.0) {
        c = mix(c, vec3f(bright(c)), go.back.y * behind);
        c *= mix(1.0, 0.035, smoothstep(0.0, 1.0, go.back.x) * behind);
        let out = length(uv - 0.5);
        c = mix(c, go.colour.rgb * (1.10 - 0.9 * out * out), go.back.z * behind);
    }
    return vec4f(min(c, vec3f(6e4)), 1.0);
}

// The nearest cell and no mixture: between somebody and the wall there is nothing.
fn depth_at(p: vec2f) -> f32 {
    return textureLoad(t1, inside(vec2i(floor(p * vec2f(textureDimensions(t1)))), t1), 0).r;
}

// The same scene from a little aside. Near things move more. What comes out from behind somebody is not known, so the
// ground beside them is drawn out over it.
@fragment
fn aside(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let part = go.long / go.size;
    let p = (at.xy / go.size - 0.5) * (1.0 - go.moved.w) + 0.5;
    let way = go.moved.xy * part;
    let still = go.moved.z;
    var last = p - way * (0.0 - still);
    var found = false;
    var before = vec2f(1.0, depth_at(p - way * (1.0 - still)));
    for (var i = 0; i <= 48; i++) {
        let t = 1.0 - f32(i) / 48.0;
        let q = p - way * (t - still);
        let d = depth_at(q);
        if (d >= t && d < t + 0.10) {
            // Between this look and the one before.
            let a = before.x - before.y;
            let b = t - d;
            let k = select(1.0, clamp(a / (a - b), 0.0, 1.0), a > 0.0 && a - b > 1e-5);
            last = p - way * (mix(before.x, t, k) - still);
            found = true;
            break;
        }
        if (d < t) { last = q; }
        before = vec2f(t, d);
    }
    if (found || length(go.moved.xy) < 1e-6) { return vec4f(textureSampleLevel(t0, smooth_, last, 0.0).rgb, 1.0); }
    // Colours right at the edge are mixed. What lies around the place, as far away as it, is laid over it softly.
    let to = last - normalize(go.moved.xy) * part * 0.008;
    let far = depth_at(to);
    var sum = vec4f(textureSampleLevel(t0, smooth_, to, 0.0).rgb, 1.0) * 0.01;
    for (var i = 0; i < 48; i++) {
        let a = f32(i) * 2.399963;
        let q = to + vec2f(cos(a), sin(a)) * sqrt((f32(i) + 0.5) / 48.0) * 0.014 * part;
        let w = 1.0 - smoothstep(0.05, 0.10, depth_at(q) - far);
        sum += vec4f(textureSampleLevel(t0, smooth_, q, 0.0).rgb, 1.0) * w;
    }
    return vec4f(sum.rgb / sum.a, 1.0);
}
