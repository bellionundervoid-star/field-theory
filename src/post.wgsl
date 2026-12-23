// ---------- smoothing over time, bloom and the final grade ----------
//#include bind
//#include frame
@group(1) @binding(0) var aT: texture_2d<f32>;
@group(1) @binding(1) var bT: texture_2d<f32>;
@group(1) @binding(2) var cT: texture_2d<f32>;
@group(1) @binding(3) var dT: texture_depth_2d;
@vertex fn full(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f { return vec4f(f32(i32(i & 1u) * 4 - 1), f32(i32(i >> 1u) * 4 - 1), 0., 1.); }
fn yc(c: vec3f) -> vec3f { return vec3f(dot(c, vec3f(.25, .5, .25)), dot(c, vec3f(.5, 0., -.5)), dot(c, vec3f(-.25, .5, -.25))); }
fn rgb(c: vec3f) -> vec3f { return vec3f(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z); }
fn squash(c: vec3f) -> vec3f { return c / (1. + luma(c)); }
fn unsquash(c: vec3f) -> vec3f { return c / max(1. - luma(c), 1e-3); }

// a: this frame (small), b: the picture so far (full size), c: motion, d: depth
// Every frame is drawn with a tiny shift, so 32 of them together know far more than one. Each full-size pixel takes the samples that landed close to it.
@fragment fn taa(@builtin(position) fc: vec4f) -> @location(0) vec4f {
  let uv = fc.xy / F.out.xy; let ip = uv * F.res.xy; let shift = F.jit.xy * vec2f(0.5, -0.5) * F.res.xy; let px = vec2i(floor(ip + shift)); let top = vec2i(F.res.xy) - 1; let ratio = F.out.xy.x * F.res.z;
  var m1 = vec3f(0.); var m2 = vec3f(0.); var sum = vec3f(0.); var w = 0.; var best = 0.; var soft = vec3f(0.); var ws = 0.;
  for (var y = -1; y <= 1; y++) { for (var x = -1; x <= 1; x++) { let t = px + vec2i(x, y); let c = yc(squash(textureLoad(aT, clamp(t, vec2i(0), top), 0).rgb)); m1 += c; m2 += c * c; let di = vec2f(t) + 0.5 - shift - ip; let d = di * ratio; let k = exp(-dot(d, d) * 1.15 / max(ratio * 0.62, 1.)); sum += c * k; w += k; best = max(best, k); let q = exp(-dot(di, di) * 1.9); soft += c * q; ws += q; } }
  var now = sum / max(w, 1e-5); let calm = soft / ws; var near = 0.; var at = clamp(px, vec2i(0), top); for (var k = 0; k < 5; k++) { let q = clamp(px + array<vec2i, 5>(vec2i(0), vec2i(-1, -1), vec2i(1, -1), vec2i(-1, 1), vec2i(1, 1))[k], vec2i(0), top); let z = textureLoad(dT, q, 0); if (z > near) { near = z; at = q; } }
  var mv = textureLoad(cT, at, 0).xy; if (near <= 0.) { let c = F.pvp * vec4f(F.eye.xyz + rayOf(uv + F.jit.xy * vec2f(0.5, -0.5)) * 4000., 1.); mv = uv - (c.xy / c.w * vec2f(0.5, -0.5) + 0.5); }
  let o = uv - mv; if (any(o < vec2f(0.)) || any(o > vec2f(1.)) || F.jit.z < 1.) { return vec4f(unsquash(rgb(calm)), 0.); }
  // sharp lookup of the old picture
  let s = 1. / F.out.xy; let p = o * F.out.xy; let c0 = floor(p - 0.5) + 0.5; let f = p - c0; let w0 = f * (-0.5 + f * (1. - 0.5 * f)); let w1 = 1. + f * f * (-2.5 + 1.5 * f); let w2 = f * (0.5 + f * (2. - 1.5 * f)); let w3 = f * f * (-0.5 + 0.5 * f); let w12 = w1 + w2; let t0 = (c0 - 1.) * s; let t3 = (c0 + 2.) * s; let t12 = (c0 + w2 / w12) * s;
  var h = textureSampleLevel(bT, lin, vec2f(t12.x, t0.y), 0.).rgb * (w12.x * w0.y) + textureSampleLevel(bT, lin, vec2f(t0.x, t12.y), 0.).rgb * (w0.x * w12.y) + textureSampleLevel(bT, lin, t12, 0.).rgb * (w12.x * w12.y) + textureSampleLevel(bT, lin, vec2f(t3.x, t12.y), 0.).rgb * (w3.x * w12.y) + textureSampleLevel(bT, lin, vec2f(t12.x, t3.y), 0.).rgb * (w12.x * w3.y);
  h = max(h / (w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y), vec3f(0.));
  let mean = m1 / 9.; let speed = length(mv * F.out.xy); let dev = sqrt(max(m2 / 9. - mean * mean, vec3f(0.))) * mix(1.35, 0.95, clamp(speed / 20., 0., 1.)) + vec3f(0.0015); var old = yc(squash(h)); let d = old - mean; let k = max(max(abs(d.x) / dev.x, abs(d.y) / dev.y), abs(d.z) / dev.z); if (k > 1.) { old = mean + d / k; }
  let lost = clamp((k - 1.15) * 0.8, 0., 1.); now = mix(now, calm, max(lost, clamp(speed / 14. - 0.3, 0., 1.)));      // what is new or fast has no past to learn from: a softer guess instead of blocks
  let blend = clamp(mix(0.075, 0.20, clamp(speed / 24., 0., 1.)) * mix(mix(0.35, 1.25, best), 1., lost) + 0.30 * lost, 0.02, 1.); let trust = mix(min(textureSampleLevel(bT, lin, o, 0.).a + 0.10, 1.), 0., lost); return vec4f(unsquash(rgb(mix(old, now, blend))), trust);
}
fn tap(uv: vec2f, o: vec2f, s: vec2f) -> vec3f { return textureSampleLevel(aT, lin, uv + o * s, 0.).rgb; }
@fragment fn down(@builtin(position) fc: vec4f) -> @location(0) vec4f {
  let s = 1. / vec2f(textureDimensions(aT)); let uv = fc.xy * 2. * s; let a = tap(uv, vec2f(0.), s) * 0.125; let b = (tap(uv, vec2f(-2., -2.), s) + tap(uv, vec2f(2., -2.), s) + tap(uv, vec2f(-2., 2.), s) + tap(uv, vec2f(2., 2.), s)) * 0.03125;
  let c = (tap(uv, vec2f(0., -2.), s) + tap(uv, vec2f(-2., 0.), s) + tap(uv, vec2f(2., 0.), s) + tap(uv, vec2f(0., 2.), s)) * 0.0625; let d = (tap(uv, vec2f(-1., -1.), s) + tap(uv, vec2f(1., -1.), s) + tap(uv, vec2f(-1., 1.), s) + tap(uv, vec2f(1., 1.), s)) * 0.125; return vec4f(a + b + c + d, 1.);
}
@fragment fn first(@builtin(position) fc: vec4f) -> @location(0) vec4f {                          // only bright things bloom
  let s = 1. / vec2f(textureDimensions(aT)); let uv = fc.xy * 2. * s; var sum = vec3f(0.); var w = 0.;
  for (var k = 0; k < 4; k++) { let c = min(tap(uv, vec2f(f32(k & 1) * 2. - 1., f32(k >> 1) * 2. - 1.), s), vec3f(40.)); let q = 1. / (1. + luma(c)); sum += c * q; w += q; } let c = sum / w; let b = max(c.r, max(c.g, c.b)); return vec4f(c * clamp((b - 0.75) / 0.9, 0.02, 1.), 1.);
}
@fragment fn up(@builtin(position) fc: vec4f) -> @location(0) vec4f {
  let s = 1. / vec2f(textureDimensions(aT)); let uv = fc.xy * 0.5 * s; let c = tap(uv, vec2f(0.), s) * 4. + (tap(uv, vec2f(-1., 0.), s) + tap(uv, vec2f(1., 0.), s) + tap(uv, vec2f(0., -1.), s) + tap(uv, vec2f(0., 1.), s)) * 2. + tap(uv, vec2f(-1., -1.), s) + tap(uv, vec2f(1., -1.), s) + tap(uv, vec2f(-1., 1.), s) + tap(uv, vec2f(1., 1.), s); return vec4f(c / 16., 1.);
}
// One power, one colour: brightness decides where on its scale a pixel lands.
fn scale4(l: f32, a: vec3f, b: vec3f, c: vec3f, d: vec3f) -> vec3f { var o = mix(vec3f(0.), a, smoothstep(0., 0.09, l)); o = mix(o, b, smoothstep(0.05, 0.30, l)); o = mix(o, c, smoothstep(0.24, 0.62, l)); return mix(o, d, smoothstep(0.55, 0.97, l)); }
fn film(x: vec3f) -> vec3f { return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), vec3f(0.), vec3f(1.)); }
// a: picture, b: bloom, c: motion, d: depth
@fragment fn final_(@builtin(position) fc: vec4f) -> @location(0) vec4f {
  let size = F.out.xy; let uv = fc.xy / size; let mid = uv - 0.5; let s = 1. / size; let A = F.px[20]; let B = F.px[21]; let C = F.px[22]; let wide = vec2f(size.x / size.y, 1.);
  // everything that smears the picture: speed, a blast, colours that split at the edges
  let q = clamp(vec2i(uv * F.res.xy), vec2i(0), vec2i(F.res.xy) - 1); var mv = textureLoad(cT, q, 0).xy; if (textureLoad(dT, q, 0) <= 0.) { let p = F.pvp * vec4f(F.eye.xyz + rayOf(uv) * 4000., 1.); mv = uv - (p.xy / p.w * vec2f(0.5, -0.5) + 0.5); }
  mv *= 0.55 * C.w; let ml = length(mv * wide); if (ml > 0.035) { mv *= 0.035 / ml; } let away = uv - C.xy; let run = mv - away * 0.16 * A.z; let tint = away * (0.003 + 0.014 * length(away * wide)) * A.y; let len = length(run * size) * 0.6;
  var c = vec3f(0.); if (len > 1.2 || A.y > 0.01) { let n = i32(clamp(len * 0.5, 3., 7.)); let j = ign(fc.xy, F.jit.z); for (var i = 0; i < n; i++) { let p = uv + run * ((f32(i) + j) / f32(n) - 0.5); if (A.y > 0.01) { c += vec3f(textureSampleLevel(aT, lin, p - tint, 0.).r, textureSampleLevel(aT, lin, p, 0.).g, textureSampleLevel(aT, lin, p + tint, 0.).b); } else { c += textureSampleLevel(aT, lin, p, 0.).rgb; } } c /= f32(n); }
  else { let c4 = textureSampleLevel(aT, lin, uv, 0.); c = c4.rgb; let around = (textureSampleLevel(aT, lin, uv + vec2f(s.x, 0.), 0.).rgb + textureSampleLevel(aT, lin, uv - vec2f(s.x, 0.), 0.).rgb + textureSampleLevel(aT, lin, uv + vec2f(0., s.y), 0.).rgb + textureSampleLevel(aT, lin, uv - vec2f(0., s.y), 0.).rgb) * 0.25; let lo = min(c, around); let hi = max(c, around); c = clamp(c + (c - around) * 0.75, lo * 0.72, hi * 1.35); if (c4.a < 0.95) { let g = 0.95 * F.res.zw; let blur = (textureSampleLevel(aT, lin, uv + vec2f(g.x, g.y * 0.4), 0.).rgb + textureSampleLevel(aT, lin, uv - vec2f(g.x, g.y * 0.4), 0.).rgb + textureSampleLevel(aT, lin, uv + vec2f(-g.x * 0.4, g.y), 0.).rgb + textureSampleLevel(aT, lin, uv - vec2f(-g.x * 0.4, g.y), 0.).rgb) * 0.2 + c4.rgb * 0.2; c = mix(blur, c, smoothstep(0.1, 0.95, c4.a)); } }      // no past to learn from: soften the blocks
  let b = textureSampleLevel(bT, lin, uv, 0.).rgb; let bright = smoothstep(0.7, 2.6, luma(c));
  c = mix(c, vec3f(luma(c)) * vec3f(.92, .96, 1.10), A.w * (1. - bright)); c *= mix(1. - B.z * 0.72, 1., bright);          // the world dims evenly, the power doesn't
  c += b * 0.17; { let W0 = F.px[23]; let glow = mix(vec3f(1.), (vec3f(.25, .75, 1.) * W0.x + vec3f(1., .06, .06) * W0.y + vec3f(.85, .35, 1.) * W0.z) / max(W0.x + W0.y + W0.z, 0.01), clamp((W0.x + W0.y + W0.z) * 2., 0., 1.)); c = c * (1. + B.y * 1.5 * mix(vec3f(1.), vec3f(1., .22, .20), clamp(W0.y * 1.4, 0., 1.))) + (glow * 0.9 + b * 0.5) * B.y * exp(-length(away * wide) * 3.0); }      // overexposed, not foggy
  c *= F.jit.w;
  let peak = max(c.r, max(c.g, max(c.b, 1e-4))); var o = mix(film(c), c / peak * film(vec3f(peak)), clamp(0.45 + 0.50 * F.px[23].y, 0., 0.93)); let l = luma(o);           // bright light keeps its colour
  o = mix(vec3f(l), o, 1.14); o = mix(o, o * vec3f(0.94, 0.97, 1.10), (1. - smoothstep(0., 0.45, l)) * 0.7);            // a little richer, cooler shadows
  let dir = normalize(away * wide + vec2f(1e-5)); let tick = floor(F.jit.z / 2.);
  if (B.x > 0.01) { let n = n3(vec3f(dir * 26., tick * 1.7)).x * 0.6 + n3(vec3f(dir * 61., tick * 2.3)).y * 0.4; let r = length(away * wide); o += mix(vec3f(.92, .98, 1.), o * 1.5 + 0.1, 0.4) * smoothstep(0.66, 0.72, n) * smoothstep(0.34, 0.95, r) * B.x * 0.55; }
  var W = F.px[23]; let sum = W.x + W.y + W.z; if (W.x > 0.01 && W.y > 0.01) {      // Blue and Red out at once: each colours its own side of the picture, and they fight where they meet
    let bp = select(F.px[14], F.px[0], F.px[0].w > 0.); let rp = select(F.px[24], F.px[15], F.px[15].w > 0.); if (bp.w > 0. && rp.w > 0.) { let b2 = F.pvp * vec4f(bp.xyz, 1.); let r2 = F.pvp * vec4f(rp.xyz, 1.); let bu = b2.xy / max(b2.w, 0.05) * vec2f(0.5, -0.5) + 0.5; let ru = r2.xy / max(r2.w, 0.05) * vec2f(0.5, -0.5) + 0.5;
      let tear = (n3(vec3f(uv * wide * 5., F.eye.w * 0.9)).x - 0.5) * 0.16 + (n3(vec3f(uv * wide * 17., F.eye.w * 1.7)).y - 0.5) * 0.06; let s = smoothstep(-0.07, 0.07, length((uv - bu) * wide) - length((uv - ru) * wide) + tear); let t = W.x + W.y; W.x = t * (1. - s); W.y = t * s; } }
  if (sum > 0.004) {
    let g = pow(clamp(mix(luma(o), max(o.r, max(o.g, o.b)), 0.38) * 1.02, 0., 1.), 0.95); let blue = scale4(g, vec3f(.0015, .007, .055), vec3f(.006, .065, .56), vec3f(.07, .50, 1.), vec3f(.88, .99, 1.)); var red = scale4(g, vec3f(.026, .0004, .0010), vec3f(.24, .0008, .0030), vec3f(.62, .0022, .0060), vec3f(.97, .020, .023)); red = mix(red, vec3f(1., .16, .14), smoothstep(0.93, 1., g) * smoothstep(1.6, 5., peak)); let purple = scale4(g, vec3f(.008, .004, .090), vec3f(.115, .022, .60), vec3f(.90, .22, 1.), vec3f(1., .94, 1.));
    o *= mix(vec3f(1.), vec3f(1.05, .30, .22), sqrt(clamp(W.y, 0., 1.))); o = mix(o, vec3f(1., .040, .042) * max(o.r, luma(o)) * 0.66, clamp(W.y, 0., 1.) * 0.74);        // what stays of the real colours turns to blood as well
    o = mix(o, (blue * W.x + red * W.y + purple * W.z) / sum, min(sum, 1.) * (0.44 * W.x + 0.78 * W.y + 0.52 * W.z) / sum);
  }
  o *= 1. - dot(mid, mid) * 0.34; o *= 1. - B.w; o = pow(max(o, vec3f(0.)), vec3f(1. / 2.2)); o += (ign(fc.xy, F.jit.z) - 0.5) * 0.018; return vec4f(o, 1.);
}
