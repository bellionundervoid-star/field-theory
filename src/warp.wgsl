// ---------- what the powers do to the picture itself ----------
//#include bind
//#include frame
@group(1) @binding(0) var aT: texture_2d<f32>;                        // the lit picture
@group(1) @binding(1) var dT: texture_2d<f32>;                        // dust: colour
@group(1) @binding(2) var rT: texture_2d<f32>;                        // dust: how much shines through
@group(1) @binding(3) var gZ: texture_depth_2d;
//#include hole
@vertex fn full(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f { return vec4f(f32(i32(i & 1u) * 4 - 1), f32(i32(i >> 1u) * 4 - 1), 0., 1.); }
@fragment fn dust(@builtin(position) fc: vec4f) -> @location(0) vec4f { let uv = min(fc.xy * F.res.zw, 1. - 1.01 * F.res.zw) * F.out.zw; let r = textureSampleLevel(rT, lin, uv, 0.).r; if (r > 0.996) { discard; } let a = textureSampleLevel(dT, lin, uv, 0.); return vec4f(a.rgb / max(a.a, 1e-4), 1. - r); }

fn onScreen(p: vec3f) -> vec3f { let c = F.uvp * vec4f(p, 1.); return vec3f(c.xy / max(c.w, 1e-3) * vec2f(0.5, -0.5) + 0.5, c.w); }
// The picture at a place in the world. What is not on screen comes from the sky map.
fn look(p0: vec3f, d: vec3f, safe: vec3f) -> vec3f {
  var p = p0; var s = onScreen(p); if (all(s.xy > vec2f(0.)) && all(s.xy < vec2f(1.))) { let q = textureLoad(gZ, vec2i(s.xy * F.res.xy), 0); if (q > 0. && metres(q) < 0.45 * s.z) { p = safe; s = onScreen(p); } }       // don't bend what stands in front
  let m = min(min(s.x, 1. - s.x), min(s.y, 1. - s.y)); let k = select(0., smoothstep(-0.32, -0.12, m), s.z > 0.05); var c = vec3f(0.); if (k > 0.) { let t = 1. - abs(1. - abs(s.xy)); c = min(textureSampleLevel(aT, lin, clamp(t, vec2f(0.001), 1. - 0.51 * F.res.zw) * F.out.zw, 0.).rgb, vec3f(24.)); } if (k < 1.) { c = mix(envOf(d), c, k); } return c;
}
// ---------- the balls themselves: flat shapes with torn edges, as if cut out and painted, redrawn 15 times a second ----------
// d: direction from the middle, seen on screen. x: distance from it in ball radii. sharp: how wide an edge is. heat: 0 cold, 1 full
struct Paint { c: vec3f, a: f32 };
fn cutAt(l: f32, at: f32, w: f32) -> f32 { return smoothstep(at - w, at + w, l); }
fn paintBlue(d: vec2f, x: f32, t: f32, sd: f32, sharp: f32, heat: f32) -> Paint {
  let ls = log(max(x, 0.03)); let a = atan2(d.y, d.x) + ls * 1.45 - t * 1.25; let e = vec2f(cos(a), sin(a));                  // everything turns inward along a spiral
  let f1 = n3(vec3f(e * 1.35, ls * 1.5 + t * 1.1 + sd)).x; let f2 = n3(vec3f(e * 3.3 + 4., ls * 3.4 + t * 1.9 + sd)).y; let f3 = n3(vec3f(e * 9.0 + 9., ls * 4.2 + t * 2.8)).z; let f = f1 * 0.52 + f2 * 0.31 + f3 * 0.17 - 0.5;
  let hole = n3(vec3f(e * 2.1 + 17., ls * 2.3 + t * 0.9 + sd)).w + f3 * 0.12; var L = 1.30 - x * 0.50 + f * 2.35; L -= smoothstep(0.62, 0.66, hole) * smoothstep(0.22, 0.42, x) * 0.42 * smoothstep(1.9, 1.2, x);
  var c = vec3f(.004, .045, .55); c = mix(c, vec3f(.008, .19, 1.45), cutAt(L, 0.27, sharp)); c = mix(c, vec3f(.03, .92, 2.0), cutAt(L, 0.50, sharp)); c = mix(c, vec3f(.62, 2.3, 2.8), cutAt(L, 0.76, sharp)); c = mix(c, vec3f(6.2, 7.6, 8.0), cutAt(L, 0.96, sharp));
  var o: Paint; o.a = cutAt(L, 0.08, sharp * 1.5) * 0.90; let glow = vec3f(.03, .34, 1.6) * (exp(-x * 1.15) * 2.7 + exp(-x * 0.40) * 0.20) + vec3f(.8, 1.2, 1.3) * exp(-x * x * 1.1) * 3.4; o.c = (c * o.a + glow) * heat; return o;
}
fn paintRed(d: vec2f, x: f32, p: vec3f, t: f32, sharp: f32, heat: f32) -> Paint {
  var o: Paint; let cs = cos(t * 4.5); let sn = sin(t * 4.5); let u = vec3f(p.x * cs + p.z * sn, p.y, p.z * cs - p.x * sn);                                    // the skin spins; dark bands run round it
  let w1 = n3(u * 1.6 + vec3f(0., t * 0.5, 0.)).xyz - 0.5; let f = n3(vec3f(u.x * 1.2, u.y * 3.2 + t * 0.7, u.z * 1.2) + w1 * 1.6 + 3.).x * 0.62 + n3(u * 4.2 + w1 * 2.4 - vec3f(0., t * 1.1, 0.)).y * 0.38 - 0.5; let v1 = 1. - abs(n3(u * 2.3 + w1 * 2.2 + vec3f(t * 0.6, 0., 0.)).z * 2. - 1.); let vein = pow(v1, 10.);
  // a ball of dark blood under pressure: black folds, veins that burn, a rim on fire
  let L = f * 1.7 + 0.34 + 0.26 * min(heat, 1.2); var c = vec3f(.012, .0002, .0006); c = mix(c, vec3f(.20, .0010, .0036), smoothstep(0.10, 0.34, L)); c = mix(c, vec3f(.72, .0040, .0095), smoothstep(0.34, 0.66, L)); c = mix(c, vec3f(1.9, .0130, .0210), smoothstep(0.66, 1.05, L)); c += vec3f(4.6, .16, .17) * vein * (0.25 + 0.75 * min(heat, 1.2)) * smoothstep(1.02, 0.5, x);
  c += vec3f(2.4, .030, .045) * pow(clamp(x, 0., 1.), 5.) * (0.35 + 0.75 * heat) + vec3f(5.2, .55, .52) * exp(-pow((x - 0.975) / 0.020, 2.)) * heat; let g0 = normalize(vec3f(0.45, 0.65, 0.6)); c += vec3f(1.0, .34, .32) * pow(clamp(dot(vec3f(d * min(x, 1.), sqrt(max(1. - x * x, 0.))), g0), 0., 1.), 46.) * 1.5 * step(x, 1.);
  let ball = 1. - cutAt(x, 1., sharp); let ls = log(max(x, 0.1)); let a = atan2(d.y, d.x) - t * 1.7 - ls * 0.9; let e = vec2f(cos(a), sin(a)); let g = n3(vec3f(e * 2.6, ls * 2.2 - t * 2.6)).x * 0.62 + n3(vec3f(e * 8.5, ls * 5. - t * 4.4)).y * 0.38 - 0.5;
  let K = 0.92 - (x - 1.) * 1.55 + g * 2.5; let out1 = cutAt(K, 0.60, sharp * 1.4) * smoothstep(2.8, 1.7, x); var h = vec3f(.80, .004, .010); h = mix(h, vec3f(3.0, .035, .045), cutAt(K, 0.84, sharp)); h = mix(h, vec3f(5.6, .70, .66), cutAt(K, 1.14, sharp));
  let q = n3(vec3f(e * 21., ls * 9. + floor(t * 15.) * 0.77)).z * n3(vec3f(e * 37., ls * 23. - floor(t * 15.) * 0.53)).x; let grain = smoothstep(0.42, 0.46, q) * exp(-abs(x - 1.10) * 5.5) * step(0.93, x);                                 // sparkling dust on the rim
  o.a = max(max(ball, out1 * 0.92), grain); o.c = mix(h * out1 * 0.92, c, ball) * (0.50 + 0.30 * heat) + vec3f(7.5, 2.4, 2.3) * grain * heat + vec3f(1.1, .008, .016) * (exp(-max(x - 1., 0.) * 1.5) * 0.75 * step(1., x) + exp(-x * 0.32) * 0.10) * heat; return o;
}
fn rays(an: f32, x: f32, t: f32, n: i32) -> f32 {
  var s = 0.; for (var k = 0; k < n; k++) { let h = hash2(vec2f(f32(k) * 3.17 + 1.3, 7.7)); let a = an - (f32(k) + h.x * 0.8) / f32(n) * 6.2832 - t * (h.y - 0.5) * 0.35; if (cos(a) > 0.) { s += exp(-abs(sin(a)) * x * (5. + 9. * h.x)) * exp(-x / (1.2 + 6.5 * h.y * h.y)) * (0.75 + 0.25 * sin(t * (9. + 7. * h.x) + f32(k))); } } return s;
}
fn paintPurple(d: vec2f, x: f32, p: vec3f, t: f32, sharp: f32, spikes: f32, calm: f32) -> Paint {
  var o: Paint; let cs = cos(t * 1.3); let sn = sin(t * 1.3); let u = vec3f(p.x * cs + p.z * sn, p.y, p.z * cs - p.x * sn); let ball = 1. - cutAt(x, 1., sharp);
  if (ball > 0.) {                                                      // a shell of violet glass, lightning inside, white heat in the middle
    let w = n3(u * 1.7 + vec3f(0., t * 0.9, 0.)).xyz - 0.5; let v1 = 1. - abs(n3(u * 1.9 + w * 1.7 + vec3f(t * 0.5, 0., 0.)).x * 2. - 1.); let v2 = 1. - abs(n3(u * 4.3 + w * 3.1 - vec3f(0., t * 0.8, 0.)).y * 2. - 1.); let vein = pow(v1, 9.) * 1.1 + pow(v2, 12.) * 0.75; let cloud = n3(u * 1.4 + w * 1.2 + vec3f(5., t * 0.4, 0.)).z;
    var c = mix(vec3f(1.55, .10, 1.95), vec3f(.13, .012, .62), smoothstep(0.15, 0.95, x + (cloud - 0.5) * 0.7)); c = mix(c, vec3f(.030, .004, .16), cutAt(cloud, 0.63, 0.03) * smoothstep(0.25, 0.6, x) * 0.85); let core = exp(-x * x * mix(5.5, 9., calm)) * 1.7; let L = core + vein * (1.25 - x * 0.75) + (cloud - 0.5) * 0.5;
    c = mix(c, vec3f(3.5, .62, 3.6), cutAt(L, 0.50, sharp * 1.5)); c = mix(c, vec3f(8.2, 7.0, 8.8), cutAt(L, 0.92, sharp * 1.5)); c += vec3f(1.1, .42, 2.6) * pow(x, 7.) * 1.6 + vec3f(3.6, 2.2, 5.2) * exp(-pow((x - 0.965) / 0.022, 2.)); o.c = c * ball; o.a = ball;
  }
  let out1 = max(x - 1., 0.); let an = atan2(d.y, d.x); let lick = n3(vec3f(d * 2.4, out1 * 1.1 - t * 2.4)).x * 0.6 + n3(vec3f(d * 7., out1 * 2.4 - t * 4.)).y * 0.4; let K = 0.98 - out1 * 1.7 + (lick - 0.5) * 2.6; let fl = cutAt(K, 0.62, sharp * 1.5) * step(1., x); o.c += mix(vec3f(.55, .05, 1.5), vec3f(3.2, .9, 3.8), cutAt(K, 0.98, sharp)) * fl * (1. - o.a) * 0.9; o.a = max(o.a, fl * 0.8);
  o.c += (vec3f(.62, .10, 1.45) * (exp(-out1 * 1.15) * 1.25 + exp(-out1 * 0.33) * 0.20) + vec3f(1., .62, 1.) * rays(an, x, t, 11) * spikes * 1.5) * step(1., x); return o;
}
// ---------- matter falling into Blue: a thin glowing disc, seen along rays that bend ----------
// p: where a ray crosses the disc, in horizon radii. v: where the ray is going. Matter near the middle circles faster (Kepler), and glows brighter where it comes toward you.
fn discAt(p: vec3f, ax: vec3f, v: vec3f, t: f32) -> vec4f {
  let r = length(p); if (r < 1.7 || r > 12.5) { return vec4f(0.); } let e1 = normalize(cross(ax, vec3f(0.31, 0.12, 0.94))); let e2 = cross(ax, e1); let an = atan2(dot(p, e2), dot(p, e1)); let ls = log(r); let w = 13. * pow(r, -1.5); let T = 2.4; var f = 0.;
  for (var k = 0; k < 2; k++) { let ph = fract(t / T + 0.5 * f32(k)); let a = an - w * (ph - 0.5) * T - t * 1.1 + ls * 1.3; let e = vec2f(cos(a), sin(a)); let q = n3(vec3f(e * 1.7, ls * 3.2 + 9. * f32(k))).x * 0.45 + n3(vec3f(e * 4.6, ls * 8.5 + 3.)).y * 0.33 + n3(vec3f(e * 11., ls * 21. + 5.)).z * 0.22; f += q * (1. - abs(ph * 2. - 1.)); }
  let d = smoothstep(0.36, 0.66, f + 0.16 * smoothstep(5., 1.8, r)) * smoothstep(1.7, 2.3, r) * smoothstep(12.5, 5., r); let vt = cross(ax, p) / r; let boost = pow(max(1. - 0.95 / sqrt(r) * dot(vt, v), 0.05), 3.); let hot = pow(2.3 / r, 0.8);
  let c = mix(mix(vec3f(.012, .16, 1.15), vec3f(.10, 1.05, 2.6), smoothstep(0.22, 0.6, hot)), vec3f(2.6, 4.4, 5.2), smoothstep(0.62, 1.05, hot)); return vec4f(c * d * boost * (1.0 + 2.6 * hot), d * 0.66);
}
struct Fell { p: vec3f, gone: f32, d: vec3f, len: f32, glow: vec3f, keep: f32 };
// The same steps as in `follow`, and every time the ray crosses the disc it picks up its light.
fn fall(ro: vec3f, rd: vec3f, far: f32, edge: f32, n: i32, ax: vec3f, t: f32) -> Fell {
  var o: Fell; o.keep = 1.; var p = ro; var v = rd; let hv = cross(p, v); let h2 = 1.5 * dot(hv, hv); var len = 0.; var r = length(p); var a = p * (-h2 / (r * r * r * r * r)); var side = dot(p, ax);
  for (var i = 0; i < n; i++) {
    if (r < 1.) { o.gone = 1.; break; } if ((r > edge && dot(p, v) > 0.) || len > far) { break; }
    let ds = 0.16 * max(r - 0.70, 0.22); let vm = v + a * (0.5 * ds); let q = p + vm * ds; let r1 = length(q); a = q * (-h2 / (r1 * r1 * r1 * r1 * r1)); v = vm + a * (0.5 * ds); let s1 = dot(q, ax);
    if (s1 * side < 0. && len + ds < far) { let g = discAt(mix(p, q, side / (side - s1)), ax, normalize(v), t); o.glow += g.rgb * o.keep; o.keep *= 1. - g.a; } side = s1; p = q; r = r1; len += ds;
  }
  o.p = p; o.d = normalize(v); o.len = len; return o;
}
// Colours of a blast as it cools. 0: Red, 1: Blue, 2: Purple
fn fire(t: f32, k: u32) -> vec3f {
  let A = select(select(vec3f(.025, .003, .08), vec3f(.002, .014, .11), k == 1u), vec3f(.055, .001, .003), k == 0u); let B = select(select(vec3f(.42, .03, 1.05), vec3f(.010, .17, 1.2), k == 1u), vec3f(.80, .006, .012), k == 0u); let C = select(select(vec3f(3., .60, 3.4), vec3f(.28, 1.9, 3.1), k == 1u), vec3f(4.4, .085, .090), k == 0u); let D = select(select(vec3f(9.4, 7.6, 9.8), vec3f(7.2, 9., 9.6), k == 1u), vec3f(9.8, 3.6, 3.3), k == 0u);
  var c = mix(vec3f(.0), A, smoothstep(0.02, 0.22, t)); c = mix(c, B, smoothstep(0.20, 0.42, t)); c = mix(c, C, smoothstep(0.42, 0.66, t)); return mix(c, D, smoothstep(0.66, 1.0, t));
}
@fragment fn warp(@builtin(position) fc: vec4f) -> @location(0) vec4f {
  let px = vec2i(fc.xy); let uv = fc.xy * F.res.zw; let z = textureLoad(gZ, px, 0); let ray = rayOf(uv); let L = length(ray); let dir = ray / L; let D = select(metres(z) * L, 3000., z <= 0.); let eye = F.eye.xyz; let time = F.eye.w; let me = eye + dir * D; let drawn = time; let foot = 2. * F.up.w * F.res.w;
  var T = me; var d2 = dir; var over = vec3f(0.); var keep = 1.; var split = 0.; var bent = false; let W = F.px[0];
  // ---- Blue: light really is bent, by 4GM / (c^2 b)
  if (W.w > 0.) {
    let rs = W.w; let o = W.xyz - eye; let tc = dot(o, dir); let bv = o - dir * tc; let b = max(length(bv), 1e-3); let x = b / rs; let R0 = 14.;
    if (tc > -2. * rs && D > tc - R0 * rs) {
      let s = D - tc; let soft = 1. - smoothstep(26., 60., x); let sag = (rs / b) * (s + sqrt(s * s + b * b)) * soft;    // weak bending, exact to first order
      var weak = me + bv / b * min(sag, 60. + b);
      if (x < 12.8) {
        let t0 = max(tc - sqrt(max(R0 * R0 - x * x, 0.)) * rs, 0.); let h = fall((eye + dir * t0 - W.xyz) / rs, dir, (D - t0) / rs, R0, 64, F.px[1].xyz, time); over += h.glow * F.px[2].y; keep *= h.keep;
        if (h.gone > 0.5) { keep = 0.; } else { if (h.len < (D - t0) / rs - 0.05) { d2 = h.d; let far = W.xyz + h.p * rs + h.d * max(D - t0 - h.len * rs, 0.); weak = mix(far, weak, smoothstep(9., 12.8, x)); } else { weak = me; } }
      }
      T = weak; bent = true; split = 0.009 * soft;
    }
  }
  // ---- a blast: the shock front is a shell of squeezed air, so it works like a lens
  for (var k = 0u; k < 4u; k++) {
    let N = F.px[3u + k]; if (N.w <= 0.) { continue; } let M = F.px[7u + k]; let style = u32(M.w * 0.5); let o = N.xyz - eye; let tc = dot(o, dir); let bv = dir * tc - o; let b = length(bv); let R = N.w;
    if (b < R) {
      let w = 0.05 * R + 0.35; let half = sqrt(R * R - b * b); let g = (half - sqrt(max((R - w) * (R - w) - b * b, 0.))) / sqrt(2. * R * w); let seen = 0.5 * step(0., tc - half) * smoothstep(0., 1., D - tc + half) + 0.5 * step(0., tc + half) * smoothstep(0., 1., D - tc - half);
      let f = g * g * seen * exp(-R * 0.016); T += normalize(bv + vec3f(1e-4)) * f * min(R * 0.16, 7.) * clamp(D / 40., 0.4, 1.6); bent = true; split = max(split, f * 0.25); over += mix(vec3f(1.), fire(0.62, style) * 0.4, 0.6) * pow(g, 5.) * seen * exp(-R * 0.045) * 0.9;
    }
  }
  let U = F.px[11]; let uo = U.xyz - eye; let ut = dot(uo, dir); let ub = dir * ut - uo; let ux = length(ub) / max(U.w, 1e-3); let onU = U.w > 0. && ut > 0. && D > ut - U.w && ux < 16.;
  if (onU && ux > 1.) { T += normalize(ub) * -(U.w * 0.75 / (ux * ux)) * smoothstep(14., 5., ux); bent = true; split = max(split, 0.10 / ux); }        // Purple pushes space out of its way
  // ---- Infinity: faint lines where the way that is left has halved again, and ripples where things hang in the air
  let Z = F.px[17]; if (Z.w > 0.) {
    let q = F.px[18]; let r = distance(me, Z.xyz); let pale = vec3f(.62, .84, 1.);
    if (r < q.y && r > q.x && z > 0.) { let s = (r - q.x) / (q.y - q.x); let l = log2(s); let lf = D * foot * L / (0.693 * (r - q.x)); let e = abs(fract(l + 0.5) - 0.5); let ln = (1. - smoothstep(lf * 0.6, lf * 1.7, e)) * (1. - smoothstep(0.12, 0.45, lf)); over += keep * pale * (ln * 0.55 + 0.015) * Z.w * smoothstep(1., 0.75, s) * q.z; }
    for (var k = 0u; k < 8u; k++) { let H = F.hold[k]; if (H.w <= 0.) { continue; } let rr = distance(H.xyz, Z.xyz); let o = Z.xyz - eye; let tc = dot(o, dir); let b2 = dot(o, o) - tc * tc; if (b2 > rr * rr) { continue; } let hf = sqrt(rr * rr - b2);
      for (var side = -1.; side < 2.; side += 2.) { let t = tc + hf * side; if (t < 0.05 || t > D + 0.35) { continue; } let p = eye + dir * t; let dd = distance(p, H.xyz); if (dd > 1.9) { continue; } let wave = dd * 21. - time * 9.; let rip = sin(wave) * exp(-dd * 2.3) * H.w; T += (p - H.xyz) / max(dd, 0.02) * rip * 0.075 * (D - t + 1.); bent = true; split = max(split, 0.05 * H.w * exp(-dd * 2.)); over += pale * smoothstep(0.72, 1., sin(wave)) * exp(-dd * 2.6) * 0.16 * H.w; } }
  }
  var c = vec3f(0.); if (keep > 0.003) { if (!bent) { c = textureLoad(aT, px, 0).rgb; } else { let off = T - me; if (split > 0.002) { c = vec3f(look(me + off * (1. - split), d2, me).r, look(T, d2, me).g, look(me + off * (1. + split), d2, me).b); } else { c = look(T, d2, me); } } }
  c = c * keep + over;
  // ---- the balls: Blue out in the world, Purple, then the ones in the hands and in flight
  if (W.w > 0.) { let B = F.px[2]; let o = W.xyz - eye; let tc = dot(o, dir); let bv = dir * tc - o; let b = length(bv); let x = b / B.x; if (tc > 0. && x < 14.) {
    let d = vec2f(dot(bv, F.right.xyz), dot(bv, F.up.xyz)) / max(b, 1e-4); let p = paintBlue(d, x, drawn, 3., clamp(tc * foot / B.x * 6., 0.10, 0.4), B.y); let v = smoothstep(-0.8, 0.5, (D - tc) / B.x) * smoothstep(14., 8., x);
    // the ball of rubble is full of light: it bursts out of every gap between the slabs
    let R = B.w; let full = F.px[1].w; let y = b / R; let ls = log(max(y, 0.05)); let a = atan2(d.y, d.x) + ls * 1.6 - drawn * 1.1; let f = n3(vec3f(cos(a) * 2.6, sin(a) * 2.6, ls * 3. + drawn * 1.4)).x * 0.6 + n3(vec3f(cos(a) * 7., sin(a) * 7., ls * 5. + drawn * 2.)).y * 0.4; let gap = smoothstep(-0.35, 0.15, (D - tc) / R) * full;
    let inside = mix(mix(vec3f(.02, .34, 1.6), vec3f(.35, 1.7, 2.7), smoothstep(0.32, 0.54, f + (1. - y) * 0.35)), vec3f(3.2, 4.4, 4.9), smoothstep(0.52, 0.78, f + (1. - y) * 0.42)); c = mix(c, inside * B.y, gap * smoothstep(1.03, 0.90, y) * 0.96);
    c = c * (1. - p.a * v * (1. - full * 0.45)) + p.c * v * (1. + full * 0.55); c += vec3f(.03, .30, 1.2) * (exp(-y * y * 1.1) * 0.10 + exp(-y * 1.3) * 0.16) * full * B.y * smoothstep(-3., -1.2, (D - tc) / R);
  } }
  if (onU) {
    let V2 = F.px[12]; let Q = F.px[13]; let b = length(ub); let d = vec2f(dot(ub, F.right.xyz), dot(ub, F.up.xyz)) / max(b, 1e-4); let q = ub / U.w - dir * sqrt(max(1. - ux * ux, 0.)); let v = smoothstep(-1., 0.3, (D - ut) / U.w) * smoothstep(16., 9., ux); let p = paintPurple(d, ux, q, mix(time, drawn, 0.), clamp(ut * foot / U.w * 2.5, 0.010, 0.3), Q.z, Q.w); c = c * (1. - p.a * v) + p.c * v * V2.w;
    let ring = exp(-pow((b - Q.x) / (0.004 + Q.x * 0.009), 2.)) * Q.y; let n = n3(vec3f(d * 11., floor(time * 12.) * 0.37)).z; c += vec3f(1., .60, 1.) * ring * (0.35 + 2.4 * smoothstep(0.55, 0.75, n)) * step(1., ux) * smoothstep(-0.2, 0.2, D - ut) * 1.4;
  }
  for (var k = 0u; k < 4u; k++) {
    let H = F.px[array<u32, 4>(14u, 15u, 24u, 26u)[k]]; if (H.w <= 0.) { continue; } let o = H.xyz - eye; let tc = dot(o, dir); let bv = dir * tc - o; let b = length(bv); let x = b / H.w; if (tc <= 0. || x > 20.) { continue; } let q = F.px[array<u32, 4>(16u, 19u, 25u, 27u)[k]]; let d = vec2f(dot(bv, F.right.xyz), dot(bv, F.up.xyz)) / max(b, 1e-5); let sharp = clamp(tc * foot / H.w * 2.5, 0.016, 0.35);
    var p: Paint; if (k == 0u) { p = paintBlue(d, x, drawn, 11., sharp, q.w); } else { p = paintRed(d, x, bv / H.w - dir * sqrt(max(1. - x * x, 0.)), drawn, sharp, q.w); } let v = smoothstep(-1.1, 0.5, (D - tc) / H.w) * smoothstep(20., 9., x); c = c * (1. - p.a * v) + p.c * v;
  }
  return vec4f(max(c, vec3f(0.)), 1.);
}
