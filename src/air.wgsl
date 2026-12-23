//#frame
// ---------- the air: a real flow of gas on a grid. It carries dust, smoke and glowing gas, goes round walls and through holes, and feels every power ----------
@group(0) @binding(0) var<uniform> F: Frame;
//#include common_draw
//#include airgrid
struct Puff { a: vec4f, b: vec4f, v: vec4f, k: vec4f };                 // from + radius, to + how fast it fills, speed it gets + dust, soot + heat + hue + mode
struct Air { win: vec4f, old: vec4f, t: vec4f, wind: vec4f, puff: array<Puff, 24> };      // corner of the window + cell, corner one step ago, dt + time + slice + how many puffs
@group(0) @binding(1) var<uniform> A: Air;
@group(0) @binding(2) var<storage, read> pose: array<vec4f>;
@group(0) @binding(3) var<storage, read> info: array<vec4f>;
@group(0) @binding(4) var<storage, read> state: array<u32>;
@group(0) @binding(5) var<storage, read> vel: array<vec4f>;
@group(0) @binding(6) var<storage, read_write> bits: array<atomic<u32>>;        // one bit per voxel of the whole arena: wall or air
@group(0) @binding(7) var<storage, read_write> dyn: array<atomic<i32>>;         // what the flying rubble does to the air
@group(0) @binding(8) var<storage, read> lights: array<vec4f>;
@group(0) @binding(9) var lin: sampler;
@group(0) @binding(10) var rep: sampler;
@group(0) @binding(11) var voxT: texture_3d<f32>;
@group(0) @binding(12) var velT: texture_3d<f32>;
@group(0) @binding(13) var denT: texture_3d<f32>;
@group(0) @binding(14) var prsT: texture_3d<f32>;
@group(0) @binding(15) var divT: texture_3d<f32>;
@group(0) @binding(16) var dynA: texture_3d<f32>;
@group(0) @binding(17) var dynB: texture_3d<f32>;
@group(0) @binding(18) var curlT: texture_3d<f32>;
@group(0) @binding(19) var sh1T: texture_depth_2d;
@group(0) @binding(20) var voxOut: texture_storage_3d<rgba8unorm, write>;
@group(0) @binding(21) var outA: texture_storage_3d<rgba16float, write>;
@group(0) @binding(22) var outB: texture_storage_3d<rgba16float, write>;
@group(0) @binding(23) var outP: texture_storage_3d<r32float, write>;
@group(0) @binding(24) var openT: texture_3d<f32>;

// ---------- 1. where the walls are ----------
fn bitAt(c: vec3i) -> u32 { return u32(c.x + VN.x * (c.z + VN.z * c.y)); }
@compute @workgroup_size(64) fn vox(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x + u32(A.t.z) * (MAXB / 16u); if (i >= MAXB) { return; } let s = state[U_STATE + i] & 7u; if (s == FREE || s == DYN) { return; }
  let e = info[2u * i + 1u].xyz; let mt = bitcast<u32>(info[2u * i + 1u].w) & 15u; let mid = max(min(e.x, e.y), min(max(e.x, e.y), e.z)); if (mt == M_LEAF || mid < 0.15) { return; }
  let p = pose[2u * i].xyz; let R = qmat(pose[2u * i + 1u]); let hb = abs(R[0]) * e.x + abs(R[1]) * e.y + abs(R[2]) * e.z + vec3f(0.36);
  let c0 = max(vec3i(floor((p - hb - VO) / VC)), vec3i(0)); let c1 = min(min(vec3i(floor((p + hb - VO) / VC)), VN - 1), c0 + 5);
  for (var y = c0.y; y <= c1.y; y++) { for (var z = c0.z; z <= c1.z; z++) { for (var x = c0.x; x <= c1.x; x++) {
    let l = (VO + (vec3f(vec3i(x, y, z)) + 0.5) * VC - p) * R; if (all(abs(l) < e + vec3f(0.36))) { let b = bitAt(vec3i(x, y, z)); atomicOr(&bits[b >> 5u], 1u << (b & 31u)); }
  } } }
}
@compute @workgroup_size(8, 1, 8) fn voxShow(@builtin(global_invocation_id) g: vec3u) {              // the bits become a texture, a slab at a time
  let c = vec3i(i32(g.x), i32(g.y + u32(A.t.z) * 5u), i32(g.z)); if (any(c >= VN)) { return; } let b = bitAt(c); let on = f32((atomicLoad(&bits[b >> 5u]) >> (b & 31u)) & 1u); textureStore(voxOut, c, vec4f(on, 0., 0., 1.));
}
// How much sky each place sees: 14 looks around, a few slabs per frame.
@compute @workgroup_size(4, 4, 4) fn open(@builtin(global_invocation_id) g: vec3u) {
  let c = vec3u(g.x, g.y + (u32(A.t.z) >> 1u) * 3u, g.z); let p = VO + (vec3f(c) + 0.5) * VC * 3.; var sky1 = 0.; var all1 = 0.;
  for (var k = 0; k < 14; k++) { let y = (f32(k) + 0.5) / 14.; let up = y * 1.25 - 0.25; let r = sqrt(max(1. - up * up, 0.)); let an = f32(k) * 2.39996 + f32((c.x + c.z * 3u + c.y * 7u) % 97u) * 0.7; let d = vec3f(cos(an) * r, up, sin(an) * r); var free = 1.; var t = 1.3;
    for (var s = 0; s < 9; s++) { let q = p + d * t; free *= 1. - 0.92 * textureSampleLevel(voxT, lin, (q - VO) / (vec3f(VN) * VC), 0.).r * inGrid(q); if (free < 0.05) { break; } t *= 1.42; } sky1 += free * max(up, 0.) * 2.; all1 += free; }
  textureStore(voxOut, vec3i(c), vec4f(clamp(sky1 / 14. / 0.80, 0., 1.), clamp(all1 / 14., 0., 1.), 0., 1.));
}
// ---------- 2. flying rubble drags the air along and leaves dust in it ----------
fn slotOf(p: vec3f) -> i32 { let c = vec3i(floor((p - A.win.xyz) / (2. * AC))); if (any(c < vec3i(0)) || any(c >= CN)) { return -1; } return (c.x + CN.x * (c.z + CN.z * c.y)) * 8; }
fn dusty(m: u32) -> f32 { return array<f32, 16>(1., 0.9, 0.05, 0.10, 0.8, 1., 0.1, 0.35, 0.08, 1., 0.08, 0.1, 0.05, 0.1, 0.8, 0.6)[m]; }
@compute @workgroup_size(64) fn splat(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= state[C_ACTIVE]) { return; } let i = state[U_ACT + g.x]; let p = pose[2u * i].xyz; let k = slotOf(p); if (k < 0) { return; } let v = vel[2u * i]; let e = info[2u * i + 1u].xyz; let mt = bitcast<u32>(info[2u * i + 1u].w) & 15u;
  let w = min(4. * max(e.x * e.y, max(e.y * e.z, e.x * e.z)) / (4. * AC * AC), 1.5); let sp = length(v.xyz); let q = vec3i(v.xyz * w * 256.); atomicAdd(&dyn[k], q.x); atomicAdd(&dyn[k + 1], q.y); atomicAdd(&dyn[k + 2], q.z); atomicAdd(&dyn[k + 3], i32(w * 4096.) + 1);
  atomicAdd(&dyn[k + 4], i32(w * dusty(mt) * clamp((sp - 4.) * 0.02, 0., 0.5) * 4096.)); if (v.w > 0.1) { atomicAdd(&dyn[k + 5], i32(w * v.w * 4096.)); }
}
@compute @workgroup_size(64) fn splatBroke(@builtin(global_invocation_id) g: vec3u) {                  // what broke in the last step lets go of a cloud
  if (g.x >= min(state[C_EVENTS], 4096u)) { return; } let raw = state[U_EVT + g.x]; if ((raw & 0x40000000u) != 0u) { return; } let i = raw & 0x1ffffu; let k = slotOf(pose[2u * i].xyz); if (k < 0) { return; } let e = info[2u * i + 1u].xyz; let mt = bitcast<u32>(info[2u * i + 1u].w) & 15u;
  atomicAdd(&dyn[k + 6], i32(clamp(8. * e.x * e.y * e.z * 0.9 + 0.05, 0.05, 0.7) * dusty(mt) * 4096.));
}
@compute @workgroup_size(4, 4, 4) fn dynShow(@builtin(global_invocation_id) g: vec3u) {
  let c = vec3i(g); let k = (c.x + CN.x * (c.z + CN.z * c.y)) * 8; var v: array<f32, 7>; for (var n = 0; n < 7; n++) { v[n] = f32(atomicExchange(&dyn[k + n], 0)); } let w = v[3] / 4096.; let s = 1. / max(v[3] / 4096. * 256., 1e-3);
  textureStore(outA, c, vec4f(v[0] * s, v[1] * s, v[2] * s, min(w, 6.))); textureStore(outB, c, vec4f(v[4] / 4096. * 0.5, v[5] / 4096. * 0.5, v[6] / 4096., 0.));
}
// ---------- 3. the flow ----------
fn uvwOf(p: vec3f, corner: vec3f) -> vec3f { return (p - corner) / (vec3f(AN) * AC); }
fn curl(p: vec3f) -> vec3f { return textureSampleLevel(curlT, rep, p, 0.).xyz * 2. - 1.; }
// Wind that the powers make themselves, known exactly, so the grid doesn't have to find it.
fn powersFlow(p: vec3f) -> vec3f {
  var u = vec3f(0.); let W = F.px[0];
  if (W.w > 0.) { let d = W.xyz - p; let r = max(length(d), 0.2); let n = d / r; let R = F.px[2].w; let s = 33. * exp(-r / 21.) * smoothstep(0.2 * R, 1.15 * R + 0.5, r) * clamp(F.px[2].z / 5000., 0., 1.6); u += n * s + cross(F.px[1].xyz, n) * s * 0.95 - F.px[1].xyz * dot(F.px[1].xyz, n) * s * 0.35; }
  for (var k = 0u; k < 4u; k++) { let N = F.px[3u + k]; let M = F.px[7u + k]; if (M.x <= 0. || M.x > 2.6) { continue; } let d = p - N.xyz; let r = max(length(d), 0.3); let front = select(N.w, 400., N.w <= 0.); if (r > front) { continue; }
    u += d / r * vec3f(1., 0.8, 1.) * select(26., 88., M.y > 0.) / (1. + r * 0.055) * exp(-M.x * 3.6) * smoothstep(0., 2.5, r); }      // the wind right behind the front of a blast
  let C = F.px[15]; if (C.w > 0.) { let d = p - C.xyz; let r = max(length(d), 0.2); u += d / r * 90. * C.w * exp(-r * 0.55); }
  for (var k = 0u; k < 2u; k++) { let O = F.px[24u + 2u * k]; if (O.w > 0.) { let d = p - O.xyz; let r = max(length(d), 0.2); u += d / r * 26. * exp(-r * 0.42); } }
  let U = F.px[11]; if (U.w > 0.) { let d = p - U.xyz; let r = max(length(d), 0.2); let fired = F.px[28].w > 0.; u += d / r * select(-7. * exp(-r * 0.35), 40. * exp(-max(r - U.w, 0.) * 0.22), fired) + cross(F.px[12].xyz, d / r) * select(8., 30., fired) * exp(-max(r - U.w, 0.) * 0.3); }
  return u;
}
fn slowed(p: vec3f) -> f32 { let Z = F.px[17]; if (Z.w < 0.01) { return 1.; } let q = p - Z.xyz; let d = length(vec3f(q.x, q.y - clamp(q.y, -0.62, 0.62), q.z)); let s = clamp((d - 1.1) / 5., 0., 1.); return mix(1., s * s, Z.w); }
@compute @workgroup_size(4, 4, 4) fn move1(@builtin(global_invocation_id) g: vec3u) {
  let c = vec3i(g); let p = A.win.xyz + (vec3f(c) + 0.5) * AC; let dt = A.t.x; if (wallAt(p) > 0.5) { textureStore(outA, c, vec4f(0.)); textureStore(outB, c, vec4f(0.)); return; }
  let here = uvwOf(p, A.old.xyz); let rate = slowed(p); let u0 = textureSampleLevel(velT, lin, here, 0.).xyz; let U0 = (u0 + powersFlow(p)) * rate; let pm = p - U0 * dt * 0.5; let U1 = (textureSampleLevel(velT, lin, uvwOf(pm, A.old.xyz), 0.).xyz + powersFlow(pm)) * rate;
  let from2 = uvwOf(p - U1 * dt, A.old.xyz); let e2 = min(from2, 1. - from2); let inside = smoothstep(-0.004, 0.012, min(e2.x, min(e2.y, e2.z)));
  var v = textureSampleLevel(velT, lin, from2, 0.).xyz * inside; var d = textureSampleLevel(denT, lin, from2, 0.) * inside;
  let cq = uvwOf(p, A.win.xyz); let ra = textureSampleLevel(dynA, lin, cq, 0.); let rb = textureSampleLevel(dynB, lin, cq, 0.); let speed = length(U1); let time = A.t.y;
  // forces
  v.y += (d.b * 21. - d.r * 1.1 + d.g * 0.9) * dt; if (ra.w > 0.001) { v = mix(v, ra.xyz, 1. - exp(-ra.w * dt * 5.)); }
  let tw = curl(p * 0.021 + vec3f(0., time * 0.011, 0.)) * 0.55 + curl(p * 0.057 + vec3f(time * 0.02, 0., 0.3)) * 0.45; v += tw * (0.9 + speed * 0.85 + d.b * 22. + (d.r + d.g) * 2.) * dt * 2.6; v += (A.wind.xyz - v) * dt * 0.22; v *= exp(-dt * 0.30);
  // what gets into the air
  d.r += rb.x * dt * select(2.2, 0.9, F.px[0].w > 0.) + rb.z * select(1.15, 0.40, F.px[0].w > 0.); let wind1 = length(U1.xz); if (wind1 > 7. && wallAt(p - vec3f(0., AC, 0.)) > 0.5) { d.r += min((wind1 - 7.) * 0.055, 1.3) * dt * (0.25 + max(tw.y * 2.2 + 0.4, 0.)); }      // a hard wind tears dust off the ground
   d.b += rb.y * dt * 0.35; d.a += rb.y * dt * 0.35 * A.wind.w;
  let n = i32(A.t.w); for (var k = 0; k < n; k++) { let P = A.puff[k]; let ab = P.b.xyz - P.a.xyz; let h = clamp(dot(p - P.a.xyz, ab) / max(dot(ab, ab), 1e-5), 0., 1.); let q = p - P.a.xyz - ab * h; let l = length(q); if (l > P.a.w * 1.7 + AC) { continue; }
    let w = (curl(p * 0.07 + f32(k) * 0.37 + time * 0.13).x * 0.5 + curl(p * 0.17 + f32(k) * 0.71).y * 0.3) * 0.9; let f = smoothstep(P.a.w * 1.25 + AC * 0.6, P.a.w * 0.45, l + w * P.a.w * 0.55) * (1. - exp(-P.b.w * dt)); if (f <= 0.) { continue; }
    if (P.k.w > 0.5) { d *= 1. - f; } else { d.r = mix(d.r, max(d.r, P.v.w), f); d.g = mix(d.g, max(d.g, P.k.x), f); let hot = max(d.b, P.k.y); d.a = mix(d.a, mix(d.a, hot * P.k.z, step(d.b, P.k.y)), f); d.b = mix(d.b, hot, f); } v += (P.v.xyz + select(vec3f(0.), q / max(l, 0.3) * length(P.v.xyz) * 0.4, dot(ab, ab) < 0.01)) * f; }
  // what the powers take out of it
  let W = F.px[0]; if (W.w > 0.) { let r = distance(p, W.xyz); d *= exp(-dt * 5. * (1. - smoothstep(F.px[2].w * 0.55, F.px[2].w * 1.05, r))); }
  let Z = F.px[17]; if (Z.w > 0.) { d *= exp(-dt * 2.6 * Z.w * (1. - smoothstep(1.6, 4.4, distance(p, Z.xyz)))); }
  let red1 = 1. - smoothstep(0., 0.4, d.a / max(d.b, 1e-3)); let cool = exp(-dt * (mix(0.95, 0.52, red1) + 0.8 * smoothstep(1.1, 0.12, d.b))); d *= vec4f(exp(-dt * 0.085), exp(-dt * 0.16), cool, cool);       // Red burns out faster and leaves black smoke
   let edge = min(cq, 1. - cq); d *= smoothstep(0., 0.03, min(min(edge.x, edge.z), 1. - cq.y)) ; if (d.r + d.g + d.b < 0.0006) { d = vec4f(0.); }
  let l = length(v); if (l > 60.) { v *= 60. / l; } textureStore(outA, c, vec4f(v, 0.)); textureStore(outB, c, clamp(d, vec4f(0.), vec4f(3., 3., 4., 4.)));
}
// How much more flows out of a cell than in, and which of its six neighbours are air.
@compute @workgroup_size(4, 4, 4) fn diverge(@builtin(global_invocation_id) g: vec3u) {
  let c = vec3i(g); let p = A.win.xyz + (vec3f(c) + 0.5) * AC; var m = 0.; var s = 0.; if (wallAt(p) > 0.5) { textureStore(outA, c, vec4f(0.)); return; } let me = textureLoad(velT, c, 0).xyz;
  for (var a = 0; a < 3; a++) { var o = vec3i(0); o[a] = 1; let ph = p + vec3f(o) * AC; let pl = p - vec3f(o) * AC; let wh = wallAt(ph) > 0.5; let wl = wallAt(pl) > 0.5; let hi = min(c + o, AN - 1); let lo = max(c - o, vec3i(0));
    let vh = select(textureLoad(velT, hi, 0)[a], -me[a], wh); let vl = select(textureLoad(velT, lo, 0)[a], -me[a], wl); s += (vh - vl) * 0.5; if (!wh) { m += f32(1 << u32(2 * a)); } if (!wl) { m += f32(2 << u32(2 * a)); } }
  let hot = textureLoad(denT, c, 0).b; textureStore(outA, c, vec4f(s - hot * 0.10 * AC, m, 0., 0.));        // hot gas takes more room
}
@compute @workgroup_size(4, 4, 4) fn relax(@builtin(global_invocation_id) g: vec3u) {
  let c = vec3i(g); let q = textureLoad(divT, c, 0); let m = u32(q.y); if (m == 0u) { textureStore(outP, c, vec4f(0.)); return; } let me = textureLoad(prsT, c, 0).r; var s = 0.;
  for (var a = 0; a < 3; a++) { var o = vec3i(0); o[a] = 1; let hi = c + o; let lo = c - o; s += select(me, select(0., textureLoad(prsT, hi, 0).r, hi[a] < AN[a]), (m & (1u << u32(2 * a))) != 0u); s += select(me, select(0., textureLoad(prsT, lo, 0).r, lo[a] >= 0), (m & (2u << u32(2 * a))) != 0u); }
  textureStore(outP, c, vec4f((s - q.x) / 6., 0., 0., 0.));
}
@compute @workgroup_size(4, 4, 4) fn project(@builtin(global_invocation_id) g: vec3u) {
  let c = vec3i(g); let q = textureLoad(divT, c, 0); let m = u32(q.y); if (m == 0u) { textureStore(outA, c, vec4f(0.)); return; } let me = textureLoad(prsT, c, 0).r; var v = textureLoad(velT, c, 0).xyz;
  for (var a = 0; a < 3; a++) { var o = vec3i(0); o[a] = 1; let hi = c + o; let lo = c - o; let h = (m & (1u << u32(2 * a))) != 0u; let l = (m & (2u << u32(2 * a))) != 0u; let ph = select(me, select(0., textureLoad(prsT, hi, 0).r, hi[a] < AN[a]), h); let pl = select(me, select(0., textureLoad(prsT, lo, 0).r, lo[a] >= 0), l); v[a] -= (ph - pl) * 0.5; if (!h) { v[a] = min(v[a], 0.); } if (!l) { v[a] = max(v[a], 0.); } }
  textureStore(outA, c, vec4f(v, 0.));
}
// ---------- 4. light in the air: every lamp and every power, with the shadows of walls, rubble and smoke ----------
fn murk(p: vec3f) -> f32 { let q = uvwOf(p, A.win.xyz); if (any(q < vec3f(0.)) || any(q > vec3f(1.))) { return 0.; } let d = textureSampleLevel(denT, lin, q, 0.); return d.r * 0.55 + d.g * 1.1 + min(textureSampleLevel(dynA, lin, q, 0.).w, 2.5) * 0.30; }
@compute @workgroup_size(4, 4, 4) fn glow(@builtin(global_invocation_id) g: vec3u) {
  let c = vec3i(g); let p = A.win.xyz + (vec3f(c) + 0.5) * 2. * AC; if (wallAt(p) > 0.6) { textureStore(outA, c, vec4f(0.)); return; } var L = vec3f(0.); let j = fract(dot(vec3f(c), vec3f(0.754877, 0.569840, 0.362917)) + A.t.y * 7.3);
  for (var k = 0; k < 6; k++) { let lp = F.lp[k]; if (lp.w <= 0.) { continue; } let d = lp.xyz - p; let l = length(d); if (l > lp.w * 1.25) { continue; } let w = max(1. - l * l / (lp.w * lp.w * 1.56), 0.); let at = w * w / (0.9 + l * l * 0.13); var T = 1.;
    let n = clamp(i32(l / 1.4), 1, 14); let st = l / f32(n); for (var s = 0; s < n; s++) { let q = p + d / l * st * (f32(s) + 0.3 + 0.6 * j); T *= exp(-murk(q) * st) * (1. - 0.93 * wallSoft(q)); if (T < 0.02) { break; } } L += F.lc[k].rgb * at * T * 0.42; }
  let c2 = clamp(vec2i((p.xz + 96.) / 8.), vec2i(0), vec2i(23)); let cell = 192u + u32(c2.y * 24 + c2.x) * 3u; for (var k = 0u; k < 12u; k++) { let id = u32(lights[cell + k / 4u][k % 4u]); if (id == 0u) { break; } let lp = lights[2u * (id - 1u)]; let d = lp.xyz - p; let d2 = dot(d, d); let w = max(1. - d2 / (lp.w * lp.w), 0.); L += lights[2u * (id - 1u) + 1u].rgb * w * w / (1. + d2 * 0.55) * exp(-murk(p + d * 0.4) * sqrt(d2) * 0.5) * 0.55; }
  var above = 0.; for (var s = 0; s < 5; s++) { above += murk(p + vec3f(0., 1.2 + 2.6 * f32(s), 0.)) * 2.6; } let q = F.sh1 * vec4f(p, 1.); var sun1 = 1.; if (all(abs(q.xy) < vec2f(0.99))) { let t = vec2i((q.xy * vec2f(0.5, -0.5) + 0.5) * vec2f(textureDimensions(sh1T))); sun1 = select(1., 0., q.z > textureLoad(sh1T, t, 0) + 0.002); } var across = 0.; for (var s = 0; s < 4; s++) { across += murk(p + F.sun.xyz * (1.4 + 3. * f32(s))) * 3.; }
  let op = textureSampleLevel(openT, lin, (p - VO) / (vec3f(VN) * VC), 0.).r; L += F.sunC.rgb * 0.26 * sun1 * exp(-across * 0.8) + mix(F.ambDn.rgb * 0.5, F.ambUp.rgb, op) * (0.25 + 0.75 * exp(-above * 0.35)) * 0.9;
  // glowing gas lights the gas around it
  let u = uvwOf(p, A.win.xyz); var hot = vec2f(0.); for (var k = 0; k < 8; k++) { let o = (vec3f(f32(k & 1), f32((k >> 1) & 1), f32(k >> 2)) * 2. - 1.) * (2.2 + 2.6 * f32(k & 1)); let d = textureSampleLevel(denT, lin, u + o / (vec3f(AN) * AC), 0.); hot += d.ba / 8.; } if (hot.x > 0.003) { L += gas(min(hot.x * 1.5, 1.4), clamp(hot.y / hot.x, 0., 1.)) * 0.55; }
  textureStore(outA, c, vec4f(min(L, vec3f(60.)), 1.));
}
