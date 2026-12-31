// What moves in a film camera, laid on a finished picture, and the ways of that picture to the screen and into a file.

struct Reel {
  shift: vec2f,
  turn: f32,
  grow: f32,
  wash: vec4f,
  // Middle, height and strength of a torn band, and how far the picture runs through.
  tear: vec4f,
  size: vec2f,
  gain: f32,
  trail: f32,
  snow: f32,
  blocks: f32,
  squeeze: f32,
  dice: f32,
  // Places as left, top, wide, high from 0 to 1. Wide is 0 when there is none.
  words: vec4f,
  inset: vec4f,
  // Corners of the inset as a part of its shorter side, 1 when both pictures share the frame and none lies on the other.
  round: f32,
  split: f32,
  spare: vec2f,
}

@group(0) @binding(0) var<uniform> u: Reel;
@group(0) @binding(1) var smooth_: sampler;
@group(0) @binding(2) var pic: texture_2d<f32>;
@group(0) @binding(3) var before: texture_2d<f32>;
@group(0) @binding(4) var words: texture_2d<f32>;
@group(0) @binding(5) var other: texture_2d<f32>;

@vertex
fn whole(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
  return vec4f(f32(i & 1u) * 4.0 - 1.0, f32(i >> 1u) * 4.0 - 1.0, 0.0, 1.0);
}

fn rand(p: vec2f, salt: f32) -> f32 {
  var v = vec3u(vec3i(vec3f(p, u.dice * 65536.0 + salt * 977.0)));
  v = v * 1664525u + 1013904223u;
  v.x += v.y * v.z;
  v.y += v.z * v.x;
  v.z += v.x * v.y;
  v ^= v >> vec3u(16u);
  v.x += v.y * v.z;
  return f32(v.x >> 8u) / 16777216.0;
}

fn inside(uv: vec2f) -> f32 {
  let d = step(vec2f(0.0), uv) * step(uv, vec2f(1.0));
  return d.x * d.y;
}

// The picture with what lies on it: the second camera, and the words of a recorder.
fn seen(uv: vec2f) -> vec3f {
  var c = textureSampleLevel(pic, smooth_, uv, 0.0).rgb;
  if (u.inset.z > 0.0) {
    let q = (uv - u.inset.xy) / u.inset.zw;
    let px = u.inset.zw * u.size;
    let r = u.round * min(px.x, px.y);
    let d = abs(q - 0.5) * px - (px * 0.5 - r);
    let away = length(max(d, vec2f(0.0))) + min(max(d.x, d.y), 0.0) - r;
    let there = clamp(0.5 - away, 0.0, 1.0);
    let rim = clamp(0.5 - (abs(away + 1.0) - max(1.0, u.size.x * 0.0012)), 0.0, 1.0) * step(u.split, 0.5);
    c = mix(c, textureSampleLevel(other, smooth_, q, 0.0).rgb, there);
    c = mix(c, vec3f(1.0), rim * there * 0.55);
  }
  if (u.words.z > 0.0) {
    let q = (uv - u.words.xy) / u.words.zw;
    let w = textureSampleLevel(words, smooth_, q, 0.0) * inside(q);
    c = c * (1.0 - w.a) + w.rgb;
  }
  return c;
}

@fragment
fn reel(@builtin(position) p: vec4f) -> @location(0) vec4f {
  let at = p.xy / u.size;
  let shape = u.size.x / u.size.y;
  var uv = at;
  var there = 1.0;
  var snow = u.snow;
  if (u.squeeze < 1.0) {
    uv.y = (uv.y - 0.5) / u.squeeze + 0.5;
    there *= inside(uv);
  }
  var stale = 0.0;
  if (u.blocks > 0.0) {
    let cell = floor(uv * vec2f(18.0 * shape, 18.0));
    if (rand(cell, 1.0) < u.blocks * 0.8) {
      uv += (vec2f(rand(cell, 2.0), rand(cell, 3.0)) - 0.5) * 0.22;
      uv = clamp(uv, vec2f(0.0), vec2f(1.0));
      stale = step(0.55, rand(cell, 4.0));
    }
  }
  if (u.tear.z > 0.0) {
    let d = 1.0 - abs(uv.y - u.tear.x) / max(u.tear.y, 0.001);
    if (d > 0.0) {
      let row = floor(uv.y * 240.0);
      uv.x += u.tear.z * d * (rand(vec2f(row, 1.0), 5.0) * 1.6 - 0.4);
      snow = max(snow, d * d * 0.7);
    }
  }
  var seam = 1.0;
  if (u.tear.w > 0.0) {
    uv.y = uv.y + u.tear.w;
    let y = fract(uv.y);
    // Between two pictures runs a dark line.
    seam = smoothstep(0.0, 0.03, min(y, 1.0 - y));
    uv.y = y;
  }
  var q = (uv - 0.5) * vec2f(shape, 1.0);
  let c_ = cos(u.turn);
  let s_ = sin(u.turn);
  q = vec2f(q.x * c_ - q.y * s_, q.x * s_ + q.y * c_) / u.grow;
  uv = q / vec2f(shape, 1.0) + 0.5 - u.shift;
  there *= inside(uv);
  var c = seen(uv) * u.gain * seam;
  if (stale > 0.0) {
    c = textureSampleLevel(before, smooth_, uv, 0.0).rgb;
  }
  if (snow > 0.0) {
    let grain = rand(floor(p.xy * vec2f(400.0, 560.0) / u.size.xx * vec2f(0.5, 1.0)), 6.0);
    c = mix(c, vec3f(grain), snow * 0.75 * step(0.35, grain + snow * 0.5));
  }
  c *= there;
  c = mix(c, u.wash.rgb, u.wash.a);
  if (u.trail > 0.0) {
    // A tube lets go of blue first.
    c = max(c, textureSampleLevel(before, smooth_, at, 0.0).rgb * u.trail * vec3f(1.0, 0.97, 0.90) - 0.012);
  }
  return vec4f(clamp(c, vec3f(0.0), vec3f(1.0)), 1.0);
}

// ---- to the screen: `shift` and `wash` say how it is turned

@fragment
fn show(@builtin(position) p: vec4f) -> @location(0) vec4f {
  let at = p.xy / u.size;
  let uv = vec2f(dot(u.wash.xy, at), dot(u.wash.zw, at)) + u.shift;
  // Four looks, so that small screens do not flicker with large films.
  let d = vec2f(textureDimensions(pic));
  let far = max(vec2f(0.0), (vec2f(abs(u.wash.x) + abs(u.wash.y), abs(u.wash.z) + abs(u.wash.w)) / u.size - 1.0 / d) * 0.5);
  var c = vec3f(0.0);
  for (var i = 0; i < 4; i++) {
    let o = vec2f(f32(i & 1) - 0.5, f32(i >> 1u) - 0.5) * far;
    c += textureSampleLevel(pic, smooth_, uv + o, 0.0).rgb;
  }
  return vec4f(c * 0.25, 1.0);
}

// ---- into a file: `wash` has the weights of red and blue, black and how much light there is, `gain` the same for colour

@fragment
fn luma(@builtin(position) p: vec4f) -> @location(0) vec4f {
  let c = textureLoad(pic, vec2i(p.xy), 0).rgb;
  let y = c.r * u.wash.x + c.g * (1.0 - u.wash.x - u.wash.y) + c.b * u.wash.y;
  return vec4f(u.wash.z + y * u.wash.w, 0.0, 0.0, 1.0);
}

@fragment
fn chroma(@builtin(position) p: vec4f) -> @location(0) vec4f {
  // Between the four pixels, so the sampler gives their mean.
  let c = textureSampleLevel(pic, smooth_, p.xy * 2.0 / u.size, 0.0).rgb;
  let y = c.r * u.wash.x + c.g * (1.0 - u.wash.x - u.wash.y) + c.b * u.wash.y;
  let half_ = 128.0 / 255.0;
  return vec4f(half_ + (c.b - y) * u.gain / (2.0 * (1.0 - u.wash.y)), half_ + (c.r - y) * u.gain / (2.0 * (1.0 - u.wash.x)), 0.0, 1.0);
}
