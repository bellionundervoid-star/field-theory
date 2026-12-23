// ---------- light: moon or sun, open sky, lamps and powers on real surfaces, mirror images, haze ----------
//#include bind
//#include frame
//#include lightbase
@group(1) @binding(4) var sh0T: texture_depth_2d;
@group(1) @binding(5) var sh1T: texture_depth_2d;
@group(1) @binding(6) var cmp: sampler_comparison;
@group(1) @binding(7) var halfM: texture_2d<f32>;                    // half size: mirror images, corners
@group(1) @binding(8) var halfS: texture_2d<f32>;                    // half size: shadows of the powers

fn sunAt(P: vec3f, n: vec3f, px: vec2f) -> f32 {
  let a = ign(px, F.jit.z) * 6.2832; let rot = mat2x2f(cos(a), sin(a), -sin(a), cos(a)); var s = 0.;
  let q = F.sh0 * vec4f(P + n * 0.045, 1.); let near = max(abs(q.x), abs(q.y));
  if (near < 0.97 && q.z < 1.) { let uv = q.xy * vec2f(0.5, -0.5) + 0.5; for (var i = 0; i < 5; i++) { let t = (f32(i) + 0.5) / 5.; let o = rot * vec2f(cos(f32(i) * 2.4), sin(f32(i) * 2.4)) * sqrt(t) * 0.0014; s += textureSampleCompareLevel(sh0T, cmp, uv + o, q.z - 0.0004); } return s / 5.; }
  let w = F.sh1 * vec4f(P + n * 0.16, 1.); if (any(abs(w.xy) > vec2f(0.995)) || w.z > 1.) { return 1.; }
  let uv = w.xy * vec2f(0.5, -0.5) + 0.5; for (var i = 0; i < 4; i++) { let t = (f32(i) + 0.5) / 4.; let o = rot * vec2f(cos(f32(i) * 2.4), sin(f32(i) * 2.4)) * sqrt(t) * 0.0010; s += textureSampleCompareLevel(sh1T, cmp, uv + o, w.z - 0.0009); } return s / 4.;
}
// How much of a light a surface throws back toward the eye (GGX). f0: how much it mirrors when you look straight at it
fn shine(n: vec3f, v: vec3f, l: vec3f, r: f32, f0: f32) -> f32 {
  let h = normalize(v + l); let a2 = max(r * r * r * r, 0.0006); let nl = max(dot(n, l), 0.); let nv = max(dot(n, v), 0.03); let nh = max(dot(n, h), 0.); let d = nh * nh * (a2 - 1.) + 1.; let g = nl * sqrt(nv * nv * (1. - a2) + a2) + nv * sqrt(nl * nl * (1. - a2) + a2);
  return min(a2 / (3.1416 * d * d) * 0.5 / max(g, 1e-3) * (f0 + (1. - f0) * pow(1. - max(dot(v, h), 0.), 5.)) * nl, 24.);
}
@fragment fn light(@builtin(position) fc: vec4f) -> @location(0) vec4f {
  let px = vec2i(fc.xy); let uv = fc.xy * F.res.zw; let z = textureLoad(gZ, px, 0); let ray = rayOf(uv); let dir = normalize(ray);
  var col = vec3f(0.); var dist = 400.;
  if (z <= 0.) { col = sky(dir); }
  else {
    let S = spotAt(px, ray, z); let P = S.P; dist = S.dist; let g = textureLoad(gG, px, 0); let n = S.n; let V = -dir; let alb = S.alb; let rough = S.rough; let me = S.me; let hero = S.kind == 3u; let leaf = S.kind == 1u; let sky1 = S.sky1;
    // the half-size results, taken from neighbours that lie equally deep
    var hm = vec4f(0.); var hs = vec4f(0.); { let h = fc.xy * 0.5 - 0.5; let c = vec2i(floor(h)); let f = h - floor(h); let most = vec2i(F.res.xy * 0.5) - 1; var w = 0.; for (var k = 0; k < 4; k++) { let o = vec2i(k & 1, k >> 1); let q = clamp(c + o, vec2i(0), most); let zz = metres(textureLoad(gZ, q * 2, 0)); let e = (mix(1. - f.x, f.x, f32(o.x)) * mix(1. - f.y, f.y, f32(o.y)) + 0.02) / (0.004 + abs(min(zz, 900.) - S.far) / S.far); hm += textureLoad(halfM, q, 0) * e; hs += textureLoad(halfS, q, 0) * e; w += e; } hm /= w; hs /= w; } let ao = hm.a;
    // ink around the hero only
    var ink = 0.; if (hero) { for (var k = 0; k < 4; k++) { let q = clamp(px + array<vec2i, 4>(vec2i(1, 0), vec2i(-1, 0), vec2i(0, 1), vec2i(0, -1))[k], vec2i(0), vec2i(F.res.xy) - 1); let b = textureLoad(gG, q, 0).a; if (abs(b - floor(b / 2.) * 2. - me) > 0.018) { ink = max(ink, 0.42); } } }
    let f0 = select(0.04, 0.022, rough < 0.2);
    // sun or moon, and the open sky
    let nl = dot(n, F.sun.xyz); var lit = 0.; if (nl > -0.15 || leaf) { lit = sunAt(P, n, fc.xy); }
    let face = select(select(max(nl, 0.), smoothstep(0.0, 0.16, nl) * 0.75 + max(nl, 0.) * 0.25, hero), smoothstep(-0.35, 0.7, nl) * 0.8 + pow(max(dot(-V, F.sun.xyz), 0.), 4.) * 0.7, leaf);
    let amb = mix(F.ambDn.rgb * 0.8, F.ambUp.rgb, smoothstep(-0.9, 0.9, n.y)) * mix(0.10, 1., sky1) + F.skyGlow.rgb * 0.08 * sky1 * smoothstep(-0.2, 1., dot(n, normalize(vec3f(F.sun.x, 0.15, F.sun.z))));
    var L = F.sunC.rgb * face * lit * 0.34 + amb * ao * mix(1., ao, 0.5) * select(1.08, 1.6, hero); var sp = F.sunC.rgb * shine(n, V, F.sun.xyz, max(rough, 0.09), f0) * lit * 0.30;
    // light that already bounced around in the air and off other walls
    let wq = (P + n * 1.5 - A.win.xyz) / (vec3f(AN) * AC); let we = min(wq, 1. - wq); let inside = smoothstep(0., 0.06, min(we.x, min(we.y, we.z))); if (inside > 0.) { L += textureSampleLevel(litT, lin, wq, 0.).rgb * select(0.20, 0.42, me >= 0.5 && !hero && !leaf) * ao * inside; }
    // street lamps and signs
    let c2 = clamp(vec2i((P.xz + 96.) / 8.), vec2i(0), vec2i(23)); let cell = 192u + u32(c2.y * 24 + c2.x) * 3u;
    for (var k = 0u; k < 12u; k++) { let id = u32(lights[cell + k / 4u][k % 4u]); if (id == 0u) { break; } let lp = lights[2u * (id - 1u)]; let lc = lights[2u * (id - 1u) + 1u].rgb; let d = lp.xyz - P; let d2 = dot(d, d); let l = sqrt(d2); let w = max(1. - d2 / (lp.w * lp.w), 0.); let at = w * w / (1. + d2 * 0.55); let ld = d / l;
      L += lc * at * select(max(dot(n, ld) * 0.92 + 0.08, 0.), smoothstep(-0.4, 0.7, dot(n, ld)), leaf); sp += lc * at * shine(n, V, ld, max(rough, 0.14), f0) * 0.9; }
    // light of the powers. What flies in front of it is lit from behind: its edges burn
    let slant = pow(1. - max(dot(n, V), 0.), 2.6); let free = !hero && !leaf && me >= 0.5; var rim = vec3f(0.); var edges = vec3f(0.);
    for (var k = 0; k < 6; k++) { let lp = F.lp[k]; let lc = F.lc[k].rgb; if (lp.w <= 0.) { continue; } let d = lp.xyz - P; let d2 = dot(d, d); let l = sqrt(d2); let w = max(1. - d2 / (lp.w * lp.w), 0.); let at = w * w / (0.9 + d2 * 0.13); let ld = d / l; let nd = dot(n, ld); let full = lc * at; if (luma(full) < 0.004) { continue; }
      var T = 1.; if (!hero && k < 2) { T = hs[k]; } var add = full * select(max(nd, 0.) * 0.95 + 0.05, smoothstep(0.0, 0.20, nd), hero) * T; if (!hero) { add /= 1. + luma(add) * (0.03 + 0.30 * F.px[23].z + 0.06 * F.px[23].y); } rim += full * smoothstep(0.05, 0.85, dot(ld, dir));
      if (k < 2 && (free || hero)) { let c4 = F.uvp * vec4f(lp.xyz, 1.); if (c4.w > 0.2) { let to = (c4.xy / c4.w * vec2f(0.5, -0.5) + 0.5 - uv) * F.res.xy; let q = px + vec2i(round(to / max(length(to), 1.) * clamp(0.026 / (S.far * F.up.w) * 0.5 * F.res.y, 1.2, 4.5))); let zz = min(metres(textureLoad(gZ, clamp(q, vec2i(0), vec2i(F.res.xy) - 1), 0)), 900.); edges += lc * w * w / (0.9 + d2 * 0.030) * smoothstep(0.25, 0.9, zz - S.far) * smoothstep(-0.25, 0.45, dot(ld, dir)); } }
       L += add; sp += full * T * shine(n, V, ld, max(rough, 0.12), f0) * 0.75; }
    if (hero || free) { edges /= 1. + luma(edges) * 0.16; sp += edges * mix(vec3f(0.60), alb, 0.25) * select(1.7, 1.0, hero); rim /= 1. + luma(rim) * 0.30; sp += rim * slant * mix(vec3f(0.42), alb, 0.35) * select(1.25, 0.85, hero); }
    col = alb * L + sp; let edge = pow(1. - max(dot(n, V), 0.), 4.); if (hero) { col += edge * smoothstep(0.1, 0.6, lit * 0.6 + 0.4) * F.sunC.rgb * smoothstep(-0.2, 0.7, dot(-V, F.sun.xyz)) * 0.16 * (0.15 + alb) + edge * amb * 0.35; }
    col += hm.rgb;                                              // mirror images in wet ground, glass and paint
    col += g.rgb; col = mix(col, col * vec3f(.10, .08, .16), ink);
  }
  // haze, warmer toward the sun and thicker near the ground
  let up = dir.y; let y0 = max(F.eye.y, 0.); let fall = 0.035; let thick = F.fog.w * exp(-y0 * fall) * select((1. - exp(-dist * up * fall)) / (up * fall), dist, abs(up) < 1e-3); let s = max(dot(dir, F.sun.xyz), 0.);
  if (z > 0.) { col = mix(F.fog.rgb * (1. + 0.4 * s) + F.skyGlow.rgb * (pow(s, 7.) * 0.55 + pow(s, 40.) * 0.5), col, exp(-max(thick, 0.))); }
  // the air itself glows around a power
  for (var k = 0; k < 6; k++) { let lp = F.lp[k]; if (lp.w <= 0. || F.lc[k].w <= 0.) { continue; } let o = lp.xyz - F.eye.xyz; let t0 = dot(o, dir); let h = sqrt(max(dot(o, o) - t0 * t0, 0.01)) + 0.12; let T = min(dist, 300.); col += F.lc[k].rgb * F.lc[k].w * (atan((T - t0) / h) + atan(t0 / h)) / h * 0.0055; }
  return vec4f(max(col, vec3f(0.)), 1.);
}
@fragment fn env(@builtin(position) fc: vec4f) -> @location(0) vec4f {
  let a = (fc.x / 768. - 0.5) * 6.2831853; let e = (0.5 - fc.y / 384.) * 3.1415927; var d = vec3f(cos(a) * cos(e), sin(e), sin(a) * cos(e)); var c = sky(vec3f(d.x, abs(d.y), d.z)); if (d.y < 0.) { c = mix(c, F.ambDn.rgb * 1.2, 0.75); }
  // a rough skyline, so that glass has something to mirror
  let b = floor(a * 9.); let h = 0.10 + 0.34 * hash1(vec2f(b, 3.)) * smoothstep(0.02, 0.1, abs(fract(a / 6.2831853 + 0.25) - 0.5)); if (d.y < h && d.y > -0.02) { let w = vec2f(floor(a * 150.), floor(e * 90.)); c = mix(F.fog.rgb * 0.5, F.ambUp.rgb * 0.5, 0.5) + step(hash1(w), 0.22) * vec3f(1., .65, .35) * 0.55; }
  return vec4f(min(c, vec3f(14.)), 1.);
}
