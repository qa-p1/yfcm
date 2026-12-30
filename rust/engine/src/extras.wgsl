// What a person adds to a camera: glass in front of the lens, light of a flash, faults, age, date and paper. This file
// stands behind yfcm.wgsl and is only made ready when a recipe asks for one of these, so a plain camera pays nothing.
//
// Places are pixels of the whole picture here too, and sizes are given for a picture 1000 px wide (`u`).

struct Extra {
    // much, round
    fish: vec4f,
    // count, place, angle
    mirrors: vec4f,
    // kind (0 none, 1 double, 2 rainbow, 3 split, 4 facets), place, angle
    prism: vec4f,
    // much of the prism; polariser; edges: much, round
    some: vec4f,
    // kind (0 none, 1 line, 2 circle), place, half of what is sharp
    tilt: vec4f,
    // direction across the line, how far it blurs
    tilt2: vec4f,
    // glass over all of it, and over one side: light and how much; place, edge, direction
    tint: vec4f,
    graded: vec4f,
    graded2: vec4f,
    // two colours of the flash; w: kind (0 none, 1 hard, 2 soft, 3 screen, 4 lamp) and how much
    flash: vec4f,
    flash2: vec4f,
    // swirl, bubbles, portrait, dream
    old: vec4f,
    // ovals, streaks, sparkle, star
    lights: vec4f,
    streak: vec4f,
    // rays: angles of four lines, then how long
    rays: vec4f,
    ray_long: vec4f,
    // halation, bloom, mist, kind of mist
    film: vec4f,
    // blocks, lines, dead, smear
    digital: vec4f,
    // tracking, dropouts, head, colours of the palette
    tape: vec4f,
    // grain: much, size, colour; years
    grain: vec4f,
    // much, place, kind of colour, paper
    leaks: vec4f,
    leak_rim: vec4f,
    leak_hot: vec4f,
    // dust, hair, scratches, folds
    worn: vec4f,
    // dots of the palette
    more: vec4f,
    palette: array<vec4f, 16>,
}
@group(0) @binding(11) var<uniform> extra: Extra;
@group(0) @binding(12) var t5: texture_2d<f32>;
@group(0) @binding(13) var t6: texture_2d<f32>;
@group(0) @binding(14) var t7: texture_2d<f32>;

const PI = 3.14159265;

fn turned(a: f32) -> vec2f { return vec2f(cos(a), sin(a)); }
fn bright(c: vec3f) -> f32 { return dot(c, REC); }

// Smooth noise from -1 to 1, one wave for each whole number.
fn waves(p: vec2f, salt: f32) -> f32 {
    let i = floor(p);
    let f = p - i;
    let s = f * f * (3.0 - 2.0 * f);
    let a = hash(i + vec2f(salt, salt * 1.7)).x;
    let b = hash(i + vec2f(1.0 + salt, salt * 1.7)).x;
    let c = hash(i + vec2f(salt, 1.0 + salt * 1.7)).x;
    let d = hash(i + vec2f(1.0 + salt, 1.0 + salt * 1.7)).x;
    return mix(mix(a, b, s.x), mix(c, d, s.x), s.y) * 2.0 - 1.0;
}
fn cloud(p: vec2f, salt: f32) -> f32 {
    return waves(p, salt) * 0.6 + waves(p * 2.1 + 5.0, salt + 3.0) * 0.28 + waves(p * 4.3 + 9.0, salt + 7.0) * 0.12;
}

// ---- light through glass ----

// There and back again, so that glass that looks past the edge of a picture finds something.
fn folded(q: vec2f) -> vec2f {
    let s = look.work;
    let m = abs(q - 2.0 * s * floor(q / (2.0 * s)));
    return s - abs(m - s);
}

// A real fisheye: what stands at an angle to the middle lands that far from it.
fn bent(q: vec2f) -> vec3f {
    if (extra.fish.x <= 0.0) { return vec3f(q, 1.0); }
    let m = look.work * 0.5;
    let widest = 0.35 + extra.fish.x * 1.0;
    let round = extra.fish.y > 0.5;
    let edge = select(length(m), min(m.x, m.y) * 0.96, round);
    let r = length(q - m) / edge;
    let to = tan(min(r, 1.0) * widest) / tan(widest);
    // Round pictures see all of the short side and a little more.
    let far = select(length(m), min(length(m), min(m.x, m.y) * 1.18), round);
    let at = m + (q - m) / max(r, 1e-4) * to * far / edge;
    var through = 1.0;
    if (round) {
        through = clamp((1.0 - r) * edge / max(1.5 * look.u, 1.0), 0.0, 1.0);
        through *= 1.0 - 0.75 * smoothstep(0.86, 1.0, r);
    }
    return vec3f(at, through);
}

fn mirrored(q: vec2f) -> vec3f {
    if (extra.mirrors.x < 2.5) { return vec3f(q, 1.0); }
    let c = extra.mirrors.yz * look.work;
    let d = q - c;
    let wedge = PI / extra.mirrors.x;
    let a = atan2(d.y, d.x) - extra.mirrors.w + 8.0 * PI;
    let n = floor(a / wedge);
    var into = a - n * wedge;
    if (i32(n) % 2 == 1) { into = wedge - into; }
    // A mirror eats a little light each time, most where two of them meet.
    let seam = 1.0 - 0.10 * exp(-pow(min(into, wedge - into) * length(d) / (5.0 * look.u), 2.0));
    let b = folded(c + turned(into + extra.mirrors.w) * length(d));
    return vec3f(b, seam * (1.0 - 0.10 * f32(i32(n) % 2)));
}

// The colours of a rainbow, red at 0 and violet at 1, black outside.
fn rainbow(t: f32) -> vec3f {
    let c = vec3f(
        exp(-pow((t - 0.16) / 0.17, 2.0)) + 0.32 * exp(-pow((t - 0.95) / 0.10, 2.0)),
        exp(-pow((t - 0.45) / 0.18, 2.0)),
        exp(-pow((t - 0.78) / 0.16, 2.0)));
    return c * smoothstep(-0.05, 0.12, t) * (1.0 - smoothstep(0.90, 1.08, t));
}

// Where a prism takes the light of one place from: up to three other places, how far their colours part, and how much
// each gives. There is one list and one loop over it, because a shader that looks at the picture in twenty places of its
// text takes seconds to make ready.
struct Looks {
    count: i32,
    by: array<vec2f, 3>,
    apart: vec3f,
    weight: vec3f,
    // light on top, by itself and with the brightness of what is there
    more: vec3f, lit: vec3f,
}

fn through_prism(q: vec2f) -> Looks {
    var o = Looks(1, array<vec2f, 3>(vec2f(0.0), vec2f(0.0), vec2f(0.0)), vec3f(0.0), vec3f(1.0, 0.0, 0.0), vec3f(0.0), vec3f(0.0));
    let kind = extra.prism.x;
    if (kind < 0.5) { return o; }
    let wide = look.work.x;
    let much = extra.some.x;
    let d = q - extra.prism.yz * look.work;
    let dir = turned(extra.prism.w);
    let along = dot(d, dir) / wide;
    if (kind < 1.5) {
        // The prism covers one side of the lens. Its ghosts get stronger there.
        let w = much * smoothstep(-0.30, 0.22, along);
        if (w < 0.004) { return o; }
        let step = dir * wide * (0.07 + 0.13 * much);
        o.count = 3;
        o.by[1] = -step;
        o.by[2] = -step * 1.9 + vec2f(dir.y, -dir.x) * wide * 0.03;
        o.apart = vec3f(0.0, 0.035, 0.035);
        o.weight = vec3f(1.0 - 0.52 * w, 0.38 * w, 0.20 * w);
    } else if (kind < 2.5) {
        let across = dot(d, vec2f(-dir.y, dir.x)) / wide;
        // The band bends a little and gets wider on its way.
        let open = 0.075 * (1.0 + 0.9 * smoothstep(-0.7, 0.7, along));
        let t = across + 0.10 * along * along;
        let fades = exp(-pow(along / 0.62, 2.0)) * (0.82 + 0.18 * waves(vec2f(along * 6.0, 1.0), 2.0));
        let c = (rainbow(t / open + 0.5) + rainbow((t + 0.20) / (open * 0.55) + 0.5) * 0.35) * fades * much;
        o.more = c * 0.10;
        o.lit = c * 0.95;
    } else if (kind < 3.5) {
        let side = vec2f(-dir.y, dir.x);
        let across = dot(d, side) / wide;
        if (across < 0.0) { return o; }
        o.by[0] = -side * wide * (0.10 + 0.26 * much) + dir * wide * 0.05 * much;
        o.apart.x = 0.008 + 0.03 * exp(-across * 14.0);
        // The edge of the glass catches light and shows its colours.
        let edge = exp(-pow(across / 0.0035, 2.0));
        o.weight.x = 1.0 - 0.45 * edge;
        let spread = rainbow(across / (0.035 + 0.05 * much)) * exp(-across * 18.0) * much;
        o.more = edge * 0.14 + spread * 0.08;
        o.lit = edge * 0.60 + spread * 0.55;
    } else {
        // Seven faces: one in the middle and six around it.
        let r = length(d) / wide;
        let clear = 0.17;
        if (r < clear - 0.004) { return o; }
        let part = PI / 3.0;
        let a = atan2(d.y, d.x) - extra.prism.w + 8.0 * PI;
        let n = floor(a / part);
        let face = turned((n + 0.5) * part + extra.prism.w);
        let seam = min(a - n * part, (n + 1.0) * part - a) * r;
        let line = 0.45 * max(exp(-pow(seam / 0.005, 2.0)), exp(-pow((r - clear) / 0.005, 2.0)));
        o.by[0] = -face * wide * (0.12 + 0.22 * much);
        o.apart.x = 0.016;
        o.weight.x = 0.94 * (1.0 - line);
        o.more = vec3f(0.05 * line);
        o.lit = vec3f(0.80 * line);
    }
    return o;
}

// The light of a flash dies on its way, and the ground gets less than faces.
fn flashed(q: vec2f) -> vec3f {
    let kind = extra.flash2.w;
    if (kind < 0.5) { return vec3f(1.0); }
    let half_short = min(look.work.x, look.work.y) * 0.5;
    let n = (q - look.work * vec2f(0.5, 0.45)) / half_short;
    let r = length(n * vec2f(1.0, 0.92));
    var fall = 0.0;
    var left = 0.0;
    var strong = 0.0;
    if (kind < 1.5) {
        fall = 1.0 / (1.0 + pow(r * 1.05, 2.8) * 1.7);
        left = 0.13;
        strong = 1.52;
    } else if (kind < 2.5) {
        fall = 1.0 / (1.0 + pow(r * 0.72, 2.2) * 0.8);
        left = 0.42;
        strong = 0.88;
    } else if (kind < 3.5) {
        fall = 1.0 / (1.0 + pow(r * 0.80, 2.0) * 1.2);
        left = 0.62;
        strong = 0.52;
    } else {
        fall = exp(-pow(r * 1.25, 2.4)) * 0.9 + 0.1 / (1.0 + r * r);
        left = 0.24;
        strong = 1.25;
    }
    let ground = 1.0 - 0.45 * smoothstep(0.25, look.work.y / look.work.x * 1.15, n.y);
    let gel = mix(extra.flash.rgb, extra.flash2.rgb, smoothstep(-0.16, 0.16, n.x + 0.03 * n.y));
    // Coloured glass colours what the flash lights. Light that was there before stays as it was, and there is little of it.
    let sum = left * mix(1.0, ground, 0.4) + strong * fall * ground * gel;
    return mix(vec3f(1.0), sum, extra.flash.w);
}

// How far a place is from the middle, 0 to 1 in the corners.
fn far_out(q: vec2f, round: f32) -> f32 {
    let n = (q - look.work * 0.5) / (look.work.x * 0.5);
    let tall = look.work.y / look.work.x;
    let circle = length(n) / length(vec2f(1.0, tall));
    let oval = length(n / vec2f(1.0, tall)) / 1.41421;
    return mix(oval, circle, round);
}

fn gained(c: vec3f, q: vec2f) -> vec3f {
    var x = c;
    let polar = extra.some.y;
    if (polar > 0.0) {
        // What a polariser does and a picture still shows: blue skies get deeper, and the grey shine on coloured things goes.
        let top = max(x.r, max(x.g, x.b));
        let low = min(x.r, min(x.g, x.b));
        let strong = (top - low) / max(top, 1e-4);
        let blue = smoothstep(0.02, 0.45, (x.b - x.r) / max(top, 1e-4)) * smoothstep(0.03, 0.20, top);
        let shine = smoothstep(0.10, 0.45, strong) * (1.0 - blue);
        x = mix(x, x * vec3f(0.36, 0.50, 0.76), blue * polar);
        x = max(x - low * 0.42 * shine * polar, vec3f(0.0)) * (1.0 + 0.10 * shine * polar);
    }
    if (extra.tint.w > 0.0) { x *= extra.tint.rgb; }
    if (extra.graded.w > 0.0) {
        let n = q / look.work - vec2f(0.5, extra.graded2.x);
        let d = dot(n, extra.graded2.zw) / max(extra.graded2.y, 0.02);
        x *= mix(extra.graded.rgb, vec3f(1.0), smoothstep(-0.5, 0.5, d));
    }
    x *= flashed(q);
    let edges = extra.some.z;
    if (edges != 0.0) {
        let w = pow(clamp((far_out(q, extra.some.w) - 0.28) / 0.72, 0.0, 1.0), 1.7);
        if (edges > 0.0) { x *= pow(1.0 - 0.94 * edges * w, 1.35); }
        else { x = x * (1.0 - 2.6 * edges * w) - edges * w * 0.50; }
    }
    return x;
}

// In place of `scene` when any of these is on.
@fragment
fn scene_glass(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let q = place(at) - 0.5;
    let n = i32(now.extra);
    let edge = look.ca * 0.010 + extra.fish.x * 0.0035;
    let side = look.split * 14.0 * look.u;
    let reach = select(1.0, now.sigma * 6.0, now.sigma > 0.0);
    let m = look.work * 0.5;
    var sum = vec3f(0.0);
    var all = 0.0;
    for (var i = 0; i < n * n; i++) {
        let d = ((vec2f(f32(i % n), f32(i / n)) + 0.5) / f32(n) - 0.5) * reach;
        let w = select(1.0, exp(-dot(d, d) / (2.0 * now.sigma * now.sigma)), now.sigma > 0.0);
        let b = bent(q + d * now.scale);
        let looks = through_prism(b.xy);
        var c = vec3f(0.0);
        for (var j = 0; j < looks.count; j++) {
            let apart = looks.apart[j];
            // Red, green and blue go their own way only where they have to.
            let parts = select(1, 3, edge > 0.0 || side > 0.0 || apart > 0.0);
            for (var k = 0; k < parts; k++) {
                let s = select(0.0, f32(k) - 1.0, parts == 3);
                let p = m + (b.xy - m) * (1.0 + edge * s) - vec2f(side * s, 0.0) + looks.by[j] * (1.0 + apart * s);
                let seen = mirrored(select(p, folded(p), extra.prism.x > 0.5));
                let light = taken(seen.xy) * seen.z * looks.weight[j];
                if (parts == 1) { c += light; } else { c[k] += light[k]; }
            }
        }
        c += looks.more + looks.lit * bright(c);
        sum += c * w * b.z;
        all += w;
    }
    let light = gained(sum / all * look.gain, q);
    return vec4f(clamp(light, vec3f(0.0), vec3f(1000.0)), 1.0);
}

// ---- lights: points of it, made small ----

// Light that is much stronger than what is around it. A white sky is no lamp.
fn lamp(uv: vec2f) -> vec3f {
    let c = textureSampleLevel(t0, smooth_, uv, 0.0).rgb;
    let around_ = textureSampleLevel(t1, smooth_, uv, 0.0).rgb;
    return max(c - around_ * 1.35, vec3f(0.0));
}

// red: lamps for stars, green: glitter, blue: lamps for streaks. t0 and t1 hold what is bright, sharp and soft, t2 and t3
// everything, sharp and soft.
@fragment
fn sparks(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let uv = p / look.work;
    let c = lamp(uv);
    let l = bright(c);
    let star = 2.6 * (1.0 - exp(-max(l - 0.45, 0.0) * 0.42));
    // Each small place of the picture flashes for itself.
    let field = floor(p / (9.0 * look.u));
    let h = hash(field + floor(look.dice.xy * 997.0));
    let whole = bright(textureSampleLevel(t2, smooth_, uv, 0.0).rgb);
    let near = bright(textureSampleLevel(t3, smooth_, uv, 0.0).rgb);
    let glint = smoothstep(0.75, 1.9, whole) * min(max(whole - near * 1.2 - 0.05, 0.0) * 2.0, 2.2) * pow(h.x, 4.0) * 3.0 * step(0.35, h.y);
    return vec4f(star, glint, min(max(l - 0.6, 0.0), 6.0), 1.0);
}

// Four lines, one in each channel. `extra` 0: the star. 1: two of the glitter, the streak, nothing.
fn ray_angles() -> vec4f { return select(extra.rays, vec4f(0.0, PI * 0.5, 0.0, 0.0), now.extra > 0.5); }
fn ray_longs() -> vec4f { return select(extra.ray_long, vec4f(26.0, 26.0, 420.0, 0.0), now.extra > 0.5) * look.u; }
const RAY_STEPS = 12;

@fragment
fn rays_near(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let angles = ray_angles();
    let longs = ray_longs() / f32(RAY_STEPS);
    var out = vec4f(0.0);
    for (var k = 0; k < 4; k++) {
        if (longs[k] <= 0.0) { continue; }
        let by = turned(angles[k]) * longs[k];
        var sum = 0.0;
        for (var i = -4; i <= 4; i++) {
            let s = from0(p + by * f32(i) / 9.0);
            if (now.extra < 0.5) { sum += s.r; } else if (k < 2) { sum += s.g; } else { sum += s.b; }
        }
        out[k] = sum / 9.0;
    }
    return out;
}

@fragment
fn rays_far(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let angles = ray_angles();
    let longs = ray_longs() / f32(RAY_STEPS);
    var out = vec4f(0.0);
    for (var k = 0; k < 4; k++) {
        if (longs[k] <= 0.0) { continue; }
        let by = turned(angles[k]) * longs[k];
        var sum = 0.0;
        for (var i = -RAY_STEPS; i <= RAY_STEPS; i++) {
            let far = abs(f32(i)) / f32(RAY_STEPS);
            // Bright at the lamp, thin and long after it.
            let w = (1.0 - far) * (1.0 - far) * (0.05 + 0.95 / (1.0 + far * far * 70.0));
            let uv = in_part(p + by * f32(i), now.from0);
            if (any(uv < vec2f(0.0)) || any(uv > vec2f(1.0))) { continue; }
            sum += textureSampleLevel(t0, smooth_, uv, 0.0)[k] * w;
        }
        out[k] = sum;
    }
    return out;
}

// Lamps as upright ovals, as behind a lens that presses the picture together.
@fragment
fn ovals(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    var sum = vec3f(0.0);
    var all = 0.0;
    for (var i = 0; i < 44; i++) {
        let r = sqrt((f32(i) + 0.5) / 44.0);
        let d = turned(f32(i) * 2.39996) * r;
        let w = 0.55 + 0.75 * smoothstep(0.72, 0.95, r);
        sum += min(lamp((p + d * vec2f(8.5, 19.0) * look.u) / look.work), vec3f(5.0)) * w;
        all += w;
    }
    return vec4f(sum / all, 1.0);
}

// The strongest lamps of each column. The target is one pixel high.
@fragment
fn column(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let x = place(at).x;
    var sum = vec3f(0.0);
    for (var i = 0; i < 160; i++) {
        sum += min(lamp(vec2f(x / look.work.x, (f32(i) + 0.5) / 160.0)), vec3f(6.0));
    }
    return vec4f(sum / 160.0, 1.0);
}

// How far the picture is out of focus at a place, for a picture 1000 px wide.
fn out_of_focus(q: vec2f) -> f32 {
    var far = 0.0;
    if (extra.tilt.x > 0.5) {
        let d = (q - extra.tilt.yz * look.work) / look.work.x;
        let away = select(length(d), abs(dot(d, extra.tilt2.xy)), extra.tilt.x < 1.5);
        let t = clamp((away - extra.tilt.w) / 0.42, 0.0, 1.0);
        far = extra.tilt2.z * 30.0 * t * (2.0 - t);
    }
    if (extra.old.x > 0.0 || extra.old.y > 0.0) {
        let r = far_out(q, 0.5);
        let t = clamp((r - 0.24) / 0.76, 0.0, 1.0);
        far = max(far, (extra.old.x * 15.0 + extra.old.y * 13.0) * t * (2.0 - t));
    }
    return far;
}

// The blurred parts of the picture, small. Each lens has its own shape of blur.
@fragment
fn blurred_far(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let far = out_of_focus(p);
    if (far < 0.4) { return vec4f(from0(p), 1.0); }
    let m = normalize(p - look.work * 0.5 + 0.01);
    let swirl = extra.old.x * smoothstep(0.15, 0.8, far_out(p, 0.5));
    let ring = extra.old.y;
    var sum = vec3f(0.0);
    var all = 0.0;
    for (var i = 0; i < 64; i++) {
        let r = sqrt((f32(i) + 0.5) / 64.0);
        let k = turned(f32(i) * 2.39996) * r;
        // Around the middle long, towards it short.
        let d = (vec2f(-m.y, m.x) * k.x * (1.0 + 0.55 * swirl) + m * k.y * (1.0 - 0.72 * swirl)) * far * look.u;
        let there = p + d;
        // What is sharp keeps its light to itself.
        var w = smoothstep(0.0, 0.6, out_of_focus(there) / far - r * 0.55 + 0.15);
        w *= 1.0 + ring * (4.5 * smoothstep(0.74, 0.93, r) - 0.55);
        let c = from0(there);
        sum += (c + hot(c) * (0.35 + 1.5 * ring)) * w;
        all += w;
    }
    return vec4f(sum / max(all, 1e-3), 1.0);
}

// All light that is added to the picture. t1 to t4: soft pictures of what is bright (small and wide) and of everything (small and
// wide), t5 the star, t6 glitter and streak, t7 the ovals, t0 the columns.
@fragment
fn veil(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let uv = place(at) / look.work;
    let middle = textureSampleLevel(t1, smooth_, uv, 0.0).rgb;
    // Film gives in slowly: ten times the light does not make a glow ten times as strong.
    let far = textureSampleLevel(t2, smooth_, uv, 0.0).rgb;
    let wide = far / (1.0 + bright(far) * 0.9);
    let soft = textureSampleLevel(t3, smooth_, uv, 0.0).rgb;
    let mist = textureSampleLevel(t4, smooth_, uv, 0.0).rgb;
    let halation = extra.film.x;
    let bloom = extra.film.y;
    let step_ = extra.film.z;
    let portrait = extra.old.z;
    let dream = extra.old.w;
    var x = bloom * (middle * 0.26 + wide * 0.62);
    if (step_ > 0.0) {
        if (extra.film.w < 0.5) { x += step_ * (mist * 0.17 + wide * 0.55 + middle * 0.10); }
        else if (extra.film.w < 1.5) { x += step_ * (mist * 0.36 + wide * 0.62 + 0.035); }
        else { x += step_ * (wide * 0.95 + middle * 0.22); }
    }
    x += portrait * (soft * 0.46 + middle * 0.10) + dream * (mist * 0.52 + soft * 0.10 + wide * vec3f(0.72, 0.60, 0.52) + 0.012);
    // Rays take the colour of the lamp, washed out by its strength.
    let tone = mix(vec3f(1.0), wide / max(bright(wide), 0.02), 0.45);
    let star = textureSampleLevel(t5, smooth_, uv, 0.0);
    x += extra.lights.w * dot(star, vec4f(1.0)) * tone * 0.85;
    let other = textureSampleLevel(t6, smooth_, uv, 0.0);
    x += extra.lights.z * (other.x + other.y) * 0.95 * mix(vec3f(1.0), tone, 0.5);
    x += extra.lights.y * other.z * extra.streak.rgb * 1.15;
    x += extra.lights.x * textureSampleLevel(t7, smooth_, uv, 0.0).rgb * 1.6;
    if (extra.digital.w > 0.0) {
        let c = textureSampleLevel(t0, smooth_, vec2f(uv.x, 0.5), 0.0).rgb * 7.0;
        x += extra.digital.w * mix(c, vec3f(bright(c)), 0.6) / (1.0 + bright(c) * 1.6) * vec3f(1.0, 0.94, 1.08);
    }
    // Light that went through the film and came back from behind, wider than the lamp itself.
    let back = halation * (bright(middle) * 0.75 + bright(wide) * 0.55);
    return vec4f(x, back);
}

// Four looks that make a small picture smooth when it is drawn large.
fn rounded(t: texture_2d<f32>, uv: vec2f) -> vec4f {
    let size = vec2f(textureDimensions(t));
    let p = uv * size - 0.5;
    let i = floor(p);
    let f = p - i;
    let a = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0;
    let b = (4.0 - 6.0 * f * f + 3.0 * f * f * f) / 6.0;
    let d = f * f * f / 6.0;
    let c = 1.0 - a - b - d;
    let g0 = a + b;
    let g1 = c + d;
    let h0 = (i - 0.5 + b / g0) / size;
    let h1 = (i + 1.5 + d / g1) / size;
    return (textureSampleLevel(t, smooth_, vec2f(h0.x, h0.y), 0.0) * g0.x + textureSampleLevel(t, smooth_, vec2f(h1.x, h0.y), 0.0) * g1.x) * g0.y
        + (textureSampleLevel(t, smooth_, vec2f(h0.x, h1.y), 0.0) * g0.x + textureSampleLevel(t, smooth_, vec2f(h1.x, h1.y), 0.0) * g1.x) * g1.y;
}

// Joins sharp light with the blurred one, and adds the veil. t1 the blurred picture, t2 the veil. `extra`: 1 blurred, 2 veil.
@fragment
fn glass_over(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let uv = p / look.work;
    var x = from0(p);
    let which = i32(now.extra);
    if ((which & 1) == 1) {
        let far = out_of_focus(p);
        if (far > 0.15) {
            // A small blur is made here from all pixels, a large one was made small.
            let own = min(far, 4.0) * look.u;
            var sum = x;
            for (var i = 0; i < 12; i++) {
                sum += from0(p + turned(f32(i) * 2.39996) * sqrt((f32(i) + 0.5) / 12.0) * own);
            }
            x = mix(sum / 13.0, rounded(t1, uv).rgb, smoothstep(2.0, 5.5, far));
        }
    }
    if ((which & 2) == 2) {
        let v = rounded(t2, uv);
        var keep = 1.0 - 0.44 * extra.old.z - 0.52 * extra.old.w;
        if (extra.film.w < 0.5) { keep -= 0.17 * extra.film.z; }
        else if (extra.film.w < 1.5) { keep -= 0.34 * extra.film.z; }
        // The red ring is seen only where the picture is darker than the lamp.
        let ring = v.a * smoothstep(1.6, 0.15, bright(x));
        x = x * max(keep, 0.1) + v.rgb + ring * vec3f(1.0, 0.13, 0.03);
    }
    return vec4f(x, 1.0);
}

// ---- faults of machines ----

const HEAD_ROWS = 0.030;

@fragment
fn faults(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let q = place(at) - 0.5;
    let u = look.out_u;
    var p = q;
    var white = 0.0;
    var grey = 0.0;
    let row = floor(q.y / (2.0 * u));
    let tracking = extra.tape.x;
    if (tracking > 0.0) {
        // A band of torn lines that wanders, and a second one that comes and goes.
        for (var i = 0; i < 2; i++) {
            let h = hash(vec2f(f32(i) * 5.0 + 1.0, 3.0) + look.dice2.xy * 100.0);
            let y = fract(h.x + look.dice.x * 0.02) * look.out.y;
            let tall = (18.0 + 46.0 * h.y) * u * (0.6 + 0.6 * tracking);
            let d = (q.y - y) / tall;
            let w = exp(-d * d * 3.0) * tracking * select(1.0, step(0.45, h.z), i == 1);
            let r = hash(vec2f(row, f32(i)) + look.dice.xy * 50.0);
            p.x += w * ((r.x - 0.5) * 90.0 + sin(d * 5.0) * 26.0 + 30.0 * d) * u;
            let dash = hash(vec2f(floor(q.x / (13.0 * u) + r.w * 40.0), row) + look.dice.zw * 70.0);
            white += w * step(1.0 - 0.34 * w, dash.x) * step(abs(d), 0.95) * (0.35 + 0.65 * dash.y);
            grey = max(grey, w * 0.65);
        }
    }
    let head = extra.tape.z;
    if (head > 0.0) {
        let from_low = (look.out.y - q.y) / (HEAD_ROWS * look.out.x);
        if (from_low < 1.0) {
            let r = hash(vec2f(row, 9.0) + look.dice.xy * 50.0);
            let t = 1.0 - from_low;
            p.x -= head * (t * t * 170.0 + (r.x - 0.5) * 60.0 * t + 18.0) * u;
            let dash = hash(vec2f(floor(q.x / (5.0 * u) + r.y * 30.0), row) + look.dice.zw * 90.0);
            white += head * t * step(0.80, dash.x) * 0.55;
            grey = max(grey, 0.6 * head);
        }
    }
    let lines = extra.digital.y;
    var parts = 0.0;
    if (lines > 0.0) {
        // A few rows arrived wrong.
        let thick = floor(q.y / (5.0 * u));
        let h = hash(vec2f(floor(thick / 3.0), 21.0) + look.dice2.xy * 100.0);
        if (h.x < 0.055 * lines) {
            p.x += (h.y - 0.5) * 160.0 * lines * u;
            parts = (6.0 + 16.0 * h.z) * u;
        }
    }
    let coloured_ = i32(extra.tape.w);
    let blocks = extra.digital.x;
    if (blocks > 0.0) {
        // Some large squares slip.
        let big = 64.0 * u;
        let h = hash(floor(p / big) + look.dice2.zw * 100.0);
        if (h.x < 0.05 * blocks) { p += (h.yz - 0.5) * vec2f(2.0, 0.5) * big * 0.8; }
    }
    let edge = look.out - 1.0;
    p = clamp(p, vec2f(0.0), edge);
    var y = from0(p + 0.5);
    if (parts > 0.0) {
        y = vec3f(from0(p + 0.5 + vec2f(parts, 0.0)).r, y.g, from0(p + 0.5 - vec2f(parts, 0.0)).b);
    }
    if (blocks > 0.0) {
        // Squares of 8 pixels, as in a file that was made too small: few steps inside, colour over four of them.
        let side = 9.0 * u;
        let c = floor(p / side);
        let h = hash(c + 17.0);
        var mean = vec3f(0.0);
        for (var i = 0; i < 4; i++) {
            mean += from0((c + vec2f(0.27 + 0.46 * f32(i & 1), 0.27 + 0.46 * f32(i >> 1))) * side) * 0.25;
        }
        var wide_ = vec3f(0.0);
        for (var i = 0; i < 4; i++) {
            wide_ += from0((floor(c / 2.0) + vec2f(0.25 + 0.5 * f32(i & 1), 0.25 + 0.5 * f32(i >> 1))) * side * 2.0) * 0.25;
        }
        let rough = abs(bright(y) - bright(mean));
        // Even squares lose what little they had. Edges ring.
        let flat_ = blocks * smoothstep(0.16, 0.01, rough) * (0.75 + 0.25 * h.x);
        let steps_ = mix(64.0, 14.0, blocks);
        var l = mix(bright(y), round(bright(mean) * steps_) / steps_, flat_);
        let ring = sin((p.x + p.y) / side * PI * 4.0) * rough * 0.32 * blocks;
        l += ring;
        let c1 = mix(y - bright(y), wide_ - bright(wide_), blocks * 0.92);
        y = vec3f(l) + round(c1 * mix(40.0, 14.0, blocks)) / mix(40.0, 14.0, blocks);
    }
    if (extra.tape.y > 0.0) {
        // Short white scratches where the tape lost its layer.
        let r = hash(vec2f(row, 31.0) + look.dice.xy * 90.0);
        if (r.x < 0.040 * extra.tape.y) {
            let from_ = r.y * look.out.x;
            let long = (12.0 + 150.0 * r.z * r.z) * u;
            let d = (q.x - from_) / long;
            if (d > 0.0 && d < 1.0) { white += pow(1.0 - d, 1.5) * (0.6 + 0.4 * r.w); }
        }
    }
    y = mix(y, vec3f(bright(y)), clamp(grey, 0.0, 0.9));
    y = mix(y, vec3f(0.93, 0.94, 0.96), clamp(white, 0.0, 0.92));
    if (lines > 0.0) {
        // Columns of the sensor that always say the same.
        let x = floor(q.x / (1.6 * u));
        let h = hash(vec2f(x, 41.0));
        if (h.x < 0.0060 * lines) { y = mix(y, vec3f(step(0.5, h.y), step(0.5, h.z), step(0.4, h.w)), 0.30 + 0.35 * h.y); }
    }
    if (extra.digital.z > 0.0) {
        // Always at the same places: the sensor is the same in each shot.
        let side = look.out.x / 9.0;
        let c = floor(q / side);
        let h = hash(c + 211.0);
        let fields = 9.0 * ceil(look.out.y / side);
        if (h.x < 46.0 * extra.digital.z / fields) {
            let d = abs(q - floor((c + 0.1 + 0.8 * h.yz) * side) - 0.5) / max(1.5 * u, 0.7);
            let m = max(d.x, d.y);
            let tint = normalize(vec3f(step(0.5, h.w), step(0.5, fract(h.w * 7.0)), step(0.45, fract(h.w * 13.0))) + 0.12);
            y = mix(y, tint * 1.25, clamp(1.6 - m, 0.0, 1.0) * 0.95);
            y += tint * exp(-dot(d, d) * 0.22) * 0.16;
        }
    }
    if (coloured_ > 1) { y = few_colours(y, q, coloured_); }
    else { y += (hash(q + look.dice.xy * 97.0).rgb - 0.5) * now.extra; }
    return vec4f(clamp(y, vec3f(0.0), vec3f(1.0)), 1.0);
}

// How different two colours look: brightness counts more than colour.
fn unlike(d: vec3f) -> f32 {
    let l = bright(d);
    let c = d - l;
    return 3.2 * l * l + 0.55 * dot(c, c);
}

// The nearest two colours of a small palette, mixed by a pattern of dots as large as the pixels.
fn few_colours(c: vec3f, q: vec2f, n: i32) -> vec3f {
    let k = select(1.0, look.k, look.k < 1.0);
    let at = vec2u(floor(q * k)) % 4u;
    var order = array<f32, 16>(0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
    let t = (order[at.y * 4u + at.x] + 0.5) / 16.0;
    var best = 0;
    var far = 1e9;
    for (var i = 0; i < n; i++) {
        let e = unlike(c - extra.palette[i].rgb);
        if (e < far) { far = e; best = i; }
    }
    let a = extra.palette[best].rgb;
    if (extra.more.x < 0.5) { return a; }
    // The second colour is the one that brings the mix closest. Only a pattern of up to half of it.
    var second = a;
    var least = far;
    for (var i = 0; i < n; i++) {
        if (i == best) { continue; }
        let b = extra.palette[i].rgb;
        // Brightness decides how much of it, as the eye does.
        let v = bright(b - a);
        let part = clamp(bright(c - a) * v / max(v * v, 1e-5), 0.0, 0.5);
        // Colours that are far from each other make an ugly pattern.
        let e = unlike(c - mix(a, b, part)) + 0.018 * unlike(b - a);
        if (e < least && t < part) { second = b; }
        if (e < least) { least = e; if (t >= part) { second = a; } }
    }
    return second;
}

// ---- age: grain, leaks, dust, paper, and what was printed or stuck on ----

fn near_line(p: vec2f, a: vec2f, b: vec2f) -> f32 {
    let d = b - a;
    return length(p - a - d * clamp(dot(p - a, d) / dot(d, d), 0.0, 1.0));
}

fn leaked(q: vec2f) -> vec3f {
    // Everything in parts of the width, so that a leak is as large in a tall picture as in a wide one.
    let size = vec2f(1.0, look.out.y / look.out.x);
    let n = q / look.out.x;
    var sum = vec3f(0.0);
    let wanted = i32(extra.leaks.y);
    let rainbow_ = extra.leaks.z > 0.5;
    for (var i = 0; i < 3; i++) {
        let h = hash(vec2f(f32(i) * 3.0 + 2.0, 13.0) + look.dice2.zw * 1000.0);
        let g = hash(vec2f(f32(i) * 3.0 + 9.0, 29.0) + look.dice2.wz * 1000.0);
        // The first one is always there and strong, the others are not always.
        let strong = select(0.75 * step(0.42, g.w) * (0.4 + 0.6 * h.w), 1.0, i == 0);
        if (strong <= 0.0) { continue; }
        var place_ = wanted;
        if (place_ == 0) { place_ = 1 + i32(h.x * 5.99); }
        var t = 0.0;
        if (place_ <= 4) {
            // From one side: `d` away from it, `a` along it.
            var d = n.x;
            var a = n.y;
            var long = size.y;
            if (place_ == 2) { d = 1.0 - n.x; }
            if (place_ == 3) { d = n.y; a = n.x; long = 1.0; }
            if (place_ == 4) { d = size.y - n.y; a = n.x; long = 1.0; }
            let salt = h.z * 90.0 + f32(i) * 7.0;
            // The light came through a slit: it is strong at one place and dies along the edge.
            let middle = (h.y * 0.9 + 0.05) * long;
            let along = exp(-pow((a - middle) / (0.20 + 0.65 * g.x), 2.0));
            let reach = (0.07 + 0.30 * g.y * g.y) * (0.55 + 0.75 * along) * (1.0 + 0.55 * cloud(vec2f(a * 2.6, salt), salt));
            let soft = max(d, 0.0) / max(reach, 0.02);
            t = along * (exp(-soft * soft * 0.9) * 0.62 + exp(-soft * 0.85) * 0.40);
        } else if (place_ == 5) {
            let corner = vec2f(step(0.5, h.y), step(0.5, g.x) * size.y);
            let d = n - corner - (vec2f(0.5, 0.5 * size.y) - corner) * 0.10;
            let a = turned(g.y * PI);
            let e = vec2f(dot(d, a), dot(d, vec2f(-a.y, a.x))) / vec2f(0.24 + 0.36 * h.z, 0.14 + 0.18 * g.z);
            let r = length(e) * (1.0 + 0.22 * cloud(n * 2.5, h.z * 50.0));
            t = exp(-r * r * 0.8);
        } else {
            // Right through: a soft band that is hot in its middle, a little bent.
            let a = turned((h.y - 0.5) * 0.9);
            let d = dot(n - vec2f(0.15 + 0.7 * h.z, size.y * 0.5), a);
            let along = dot(n, vec2f(-a.y, a.x));
            let wide_ = (0.035 + 0.11 * g.y) * (1.0 + 0.45 * cloud(vec2f(along * 1.8, 1.0), h.z * 70.0));
            let e = (d + 0.03 * sin(along * 3.0 + g.x * 6.0)) / wide_;
            t = exp(-e * e) * 0.85 + 0.30 * exp(-abs(e) * 0.75);
            t *= 0.65 + 0.35 * cloud(vec2f(along * 1.3, 7.0), g.z * 40.0);
        }
        t = clamp(t * strong, 0.0, 1.0);
        var rim = extra.leak_rim.rgb;
        var core = extra.leak_hot.rgb;
        if (rainbow_) {
            // From red over gold and pink to blue and back. Film never leaks green.
            let c = fract(n.y * 0.55 + n.x * 0.45 + g.z + t * 0.25) * 4.0;
            let near = vec4f(c, abs(c - 1.0), abs(c - 2.0), abs(c - 3.0));
            let w = max(1.0 - min(near, 4.0 - near), vec4f(0.0));
            rim = w.x * vec3f(1.0, 0.16, 0.08) + w.y * vec3f(1.0, 0.56, 0.10) + w.z * vec3f(0.96, 0.18, 0.62) + w.w * vec3f(0.20, 0.34, 1.0);
            core = mix(rim, vec3f(1.0, 0.94, 0.86), 0.6);
        }
        // Little light turns the film red, a lot burns it to yellow and white.
        let c = mix(rim, core, smoothstep(0.30, 0.95, t)) * pow(t, 0.85);
        sum = 1.0 - (1.0 - sum) * (1.0 - min(c, vec3f(1.0)));
    }
    return sum;
}

fn dusty(q: vec2f) -> vec2f {
    // x is light, y is dark.
    var m = vec2f(0.0);
    let u = look.out_u;
    let soft = max(0.7, 0.5 * u);
    if (extra.worn.x > 0.0) {
        for (var k = 0; k < 2; k++) {
            let across = select(26.0, 11.0, k == 1);
            let field = look.out.x / across;
            let at = floor(q / field);
            let h = hash(at + look.dice2.xy * 1000.0 + f32(k) * 57.0);
            if (h.x > select(0.30, 0.22, k == 1) * extra.worn.x) { continue; }
            let g = hash(at * 1.3 + look.dice2.yx * 1000.0 + f32(k) * 91.0);
            let d = q - (at + 0.22 + 0.56 * h.yz) * field;
            let r = length(d);
            let a = atan2(d.y, d.x);
            // Many small ones and a few large ones, none of them round.
            let s = select(0.7 + 1.9 * g.x * g.x, 1.6 + 5.2 * g.x * g.x * g.x, k == 1) * u;
            let wobble = 0.72 + 0.26 * sin(a * 2.0 + g.y * 6.28) + 0.20 * sin(a * 3.0 + g.z * 6.28) + 0.06 * sin(a * 5.0 + g.w * 6.28);
            let c = clamp((s * wobble - r) / soft + 0.5, 0.0, 1.0) * min(s / 0.6, 1.0) * (0.50 + 0.5 * h.w);
            if (g.y > 0.24) { m.x = max(m.x, c); } else { m.y = max(m.y, c * 0.8); }
        }
    }
    if (extra.worn.y > 0.0) {
        let count = 1 + i32(extra.worn.y * 4.0);
        for (var i = 0; i < count; i++) {
            let h = hash(vec2f(f32(i) + 3.0, 71.0) + look.dice2.xy * 1000.0);
            let g = hash(vec2f(f32(i) + 3.0, 83.0) + look.dice2.yx * 1000.0);
            let c = h.xy * look.out;
            let long = (28.0 + 95.0 * h.z * h.z) * u;
            if (length(q - c) > long * 1.6) { continue; }
            // Two bends, as a hair lies when nobody put it there.
            let a = h.w * 6.28;
            let t1_ = turned(a) * long * 0.5;
            let p0 = c - t1_ + turned(a + 1.5) * long * (g.x - 0.5) * 1.1;
            let p3 = c + t1_ + turned(a + 1.5) * long * (g.y - 0.5) * 1.1;
            let p1 = c - t1_ * 0.4 + turned(a + 1.5) * long * (g.z - 0.5) * 2.0;
            let p2 = c + t1_ * 0.4 + turned(a + 1.5) * long * (g.w - 0.5) * 2.0;
            var d = 1e9;
            var from_ = p0;
            for (var j = 1; j <= 14; j++) {
                let s = f32(j) / 14.0;
                let r = 1.0 - s;
                let to = p0 * r * r * r + p1 * 3.0 * r * r * s + p2 * 3.0 * r * s * s + p3 * s * s * s;
                d = min(d, near_line(q, from_, to));
                from_ = to;
            }
            let thin = (0.55 + 0.5 * g.x) * u;
            let v = clamp((max(thin, 0.35) - d) / soft + 0.5, 0.0, 1.0) * 0.85 * min(thin / 0.35, 1.0);
            if (g.z > 0.35) { m.x = max(m.x, v); } else { m.y = max(m.y, v); }
        }
    }
    return m;
}

fn scratched(q: vec2f) -> vec3f {
    var out = vec3f(0.0);
    let u = look.out_u;
    let much = extra.worn.z;
    // Film runs along the long side, and what scratches it stays where it is.
    let lying = look.out.x > look.out.y;
    let a = select(q.y, q.x, lying);
    let b = select(q.x, q.y, lying);
    let long = max(look.out.x, look.out.y);
    let short = min(look.out.x, look.out.y);
    let count = 2 + i32(much * 9.0);
    for (var i = 0; i < count; i++) {
        let h = hash(vec2f(f32(i), 7.0) + look.dice2.zw * 1000.0);
        let g = hash(vec2f(f32(i), 17.0) + look.dice2.wz * 1000.0);
        let x = h.x * short + sin(a / long * (2.0 + 3.0 * g.x) + g.y * 6.0) * 2.5 * u;
        let d = abs(b - x);
        let thin = (0.35 + 0.75 * g.z * g.z) * u;
        if (d > thin + 3.0) { continue; }
        // It starts and stops, and is deeper here than there.
        let s = a / long * (2.0 + 5.0 * g.w) + h.y * 20.0;
        let there = smoothstep(-0.12, 0.42, waves(vec2f(s, f32(i)), 5.0) + 0.55 * h.z - 0.10) * (0.65 + 0.35 * waves(vec2f(a / (7.0 * u), f32(i)), 8.0));
        let v = clamp((max(thin, 0.35) - d) / max(0.7, 0.5 * u) + 0.5, 0.0, 1.0) * min(thin / 0.35, 1.0);
        // A shallow one takes only the top layer and is greenish.
        out = max(out, v * there * (0.35 + 0.55 * h.w) * select(vec3f(1.0), vec3f(0.45, 0.95, 0.78), g.x > 0.72));
    }
    return out * min(0.45 + much, 1.0);
}

// Creases: x is what the light does on both sides, y how much of the colour came off.
fn folded_paper(q: vec2f) -> vec2f {
    var out = vec2f(0.0);
    let u = look.out_u;
    let count = 1 + i32(extra.worn.w * 2.6);
    for (var i = 0; i < count; i++) {
        let h = hash(vec2f(f32(i), 47.0) + look.dice2.xy * 1000.0);
        let turn = select(0.0, PI * 0.5, i % 2 == 1) + (h.x - 0.5) * 0.06;
        var c = look.out * (vec2f(0.5) + (h.yz - 0.5) * 0.36);
        var n = turned(turn);
        if (i > 1) {
            // The third one is a dog-eared corner.
            let corner = vec2f(step(0.5, h.y), step(0.5, h.w));
            let into = 1.0 - 2.0 * corner;
            n = normalize(into * vec2f(1.0, 0.8 + 0.4 * h.z));
            c = corner * look.out + into * look.out.x * (0.09 + 0.06 * h.x);
        }
        let along = dot(q - c, vec2f(-n.y, n.x)) / u;
        let d = dot(q - c, n) / u + waves(vec2f(along / 34.0, f32(i)), 3.0) * 1.3 + waves(vec2f(along / 6.0, f32(i)), 9.0) * 0.4;
        let deep = 0.60 + 0.40 * waves(vec2f(along / 160.0, f32(i)), 6.0);
        out.x += (exp(-abs(d - 2.0) / 9.0) - exp(-abs(d + 2.0) / 9.0)) * 0.11 * deep;
        out.x += -0.035 * exp(-d * d / 900.0);
        let crack = clamp(1.25 - abs(d) / (0.8 + 0.9 * abs(waves(vec2f(along / 9.0, 2.0), f32(i)))), 0.0, 1.0);
        out.y = max(out.y, crack * smoothstep(-0.35, 0.35, waves(vec2f(along / 13.0, f32(i)), 12.0) + 0.25) * deep);
    }
    return out * min(0.35 + extra.worn.w, 1.0);
}

fn worn_grain(q: vec2f, l: f32) -> vec3f {
    let u = max(look.out_u, 0.45);
    let size = (0.62 + extra.grain.y * 2.5) * u;
    let a = dice(q + 77.0, size);
    let b = dice(q + 501.0, size * 0.5);
    // Dense shadows hide it, bright paper has none left: it is strongest in dark greys.
    let amp = (0.30 + 0.95 * smoothstep(0.0, 0.26, l)) * (1.0 - 0.80 * smoothstep(0.34, 1.0, l));
    let grey = a.a * 0.82 + b.a * 0.55;
    let spots = a.rgb * vec3f(1.0, 0.72, 1.25) * 0.95;
    return mix(vec3f(grey), vec3f(grey) * 0.45 + spots, extra.grain.z) * extra.grain.x * 0.085 * amp;
}

// t1 the date, in the part `from1`. t2 what lies on the whole picture. `dir` says which of them there are.
@fragment
fn worn(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let q = place(at) - 0.5;
    let u = look.out_u;
    var y = from0(q + 0.5);
    if (now.dir.y > 0.5) {
        // Light of the numbers on the film. They grow the grain as everything does.
        let uv = in_part(q + 0.5, now.from1);
        if (all(uv >= vec2f(0.0)) && all(uv <= vec2f(1.0))) {
            let s = textureSampleLevel(t1, smooth_, uv, 0.0);
            y = min(y * (1.0 - s.a) + s.rgb, vec3f(1.0));
        }
    }
    if (extra.grain.w > 0.0) {
        // The layers of old film age in clouds.
        let c = vec3f(cloud(q / (150.0 * u), look.dice2.x * 40.0), cloud(q / (120.0 * u), look.dice2.y * 40.0 + 9.0), cloud(q / (170.0 * u), look.dice2.z * 40.0 + 21.0));
        y += c * vec3f(0.050, 0.042, 0.060) * extra.grain.w * (1.0 - 0.6 * bright(y));
    }
    if (extra.leaks.x > 0.0) {
        y = 1.0 - (1.0 - clamp(y, vec3f(0.0), vec3f(1.0))) * (1.0 - min(leaked(q) * extra.leaks.x * 1.12, vec3f(1.0)));
    }
    if (extra.grain.x > 0.0) { y += worn_grain(q, bright(clamp(y, vec3f(0.0), vec3f(1.0)))); }
    if (extra.leaks.w > 0.0) {
        // Paper: long fibres, fine tooth, and a little light from the upper left.
        let f = q / u;
        let tooth = waves(f / 1.5, 1.0) * 0.6 + waves(f / 4.0, 2.0) * 0.4;
        let fibre = waves(vec2f(f.x / 28.0 + f.y / 90.0, f.y / 4.0), 3.0) * 0.5 + waves(vec2f(f.x / 4.5, f.y / 34.0 - f.x / 70.0), 4.0) * 0.5;
        let lit = waves(f / 2.4, 5.0) - waves((f + 0.8) / 2.4, 5.0);
        let v = tooth * 0.026 + fibre * 0.026 + lit * 0.030;
        y = y * (1.0 + v * extra.leaks.w * 1.5) + v * extra.leaks.w * 0.35;
        y = mix(y, 0.035 + y * 0.945, extra.leaks.w * 0.7);
    }
    if (extra.worn.w > 0.0) {
        let f = folded_paper(q);
        y = y * (1.0 + f.x) + max(f.x, 0.0) * 0.12;
        y = mix(y, vec3f(0.92, 0.90, 0.86), f.y * 0.80);
    }
    if (extra.worn.z > 0.0) { y = 1.0 - (1.0 - y) * (1.0 - scratched(q)); }
    if (extra.worn.x > 0.0 || extra.worn.y > 0.0) {
        let m = dusty(q);
        y = mix(y, vec3f(0.95, 0.94, 0.91), m.x);
        y = mix(y, y * 0.18, m.y);
    }
    if (now.dir.x > 0.5) {
        let s = textureSampleLevel(t2, smooth_, (q + 0.5) / look.out, 0.0);
        y = y * (1.0 - s.a) + s.rgb;
    }
    y += (hash(q + look.dice.xy * 97.0).rgb - 0.5) * now.extra;
    return vec4f(clamp(y, vec3f(0.0), vec3f(1.0)), 1.0);
}

// The next exposure on those that are there already: t1 holds them for the whole picture, as `join/mix.rs` added them up.
// `extra` is the way: 0 film, 1 screen, 2 lighten, 3 darken, 4 average.
@fragment
fn under(@builtin(position) at: vec4f) -> @location(0) vec4f {
    let p = place(at);
    let l = from0(p);
    let was = textureSampleLevel(t1, smooth_, p / look.work, 0.0);
    let much = max(was.a + 1.0, 1.0);
    if (now.extra < 0.5) { return vec4f((was.rgb + l) / much, 1.0); }
    let v = film(l);
    var y = (was.rgb + v) / much;
    if (now.extra < 1.5) { y = 1.0 - was.rgb * (1.0 - v); }
    else if (now.extra < 2.5) { y = max(was.rgb, v); }
    else if (now.extra < 3.5) { y = min(was.rgb, v); }
    return vec4f(film_back(min(y, vec3f(0.998))), 1.0);
}
