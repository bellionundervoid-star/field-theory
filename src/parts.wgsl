//#frame
// ---------- dust, sparks, petals and glitter: born from what breaks, moved by the powers ----------
@group(0) @binding(0) var<uniform> F: Frame;
@group(0) @binding(1) var<storage, read_write> pt: array<vec4f>;       // 3 per particle: place + life left, speed + whole life, size + kind + seed + glow
@group(0) @binding(2) var<storage, read_write> hd: array<atomic<u32>>;
struct Em { p: vec4f, v: vec4f, k: vec4f, c: vec4f };                  // place + radius, direction + speed, count + kind + life + size, spread + mode + first index
@group(0) @binding(3) var<uniform> em: array<Em, 32>;
@group(0) @binding(4) var<storage, read> pose: array<vec4f>;
@group(0) @binding(5) var<storage, read> vel: array<vec4f>;
@group(0) @binding(6) var<storage, read> info: array<vec4f>;
@group(0) @binding(7) var<storage, read> state: array<u32>;
@group(0) @binding(8) var noiseT: texture_3d<f32>;
@group(0) @binding(9) var rep: sampler;
//#include common_draw
const ND = 7168u; const NB = 40960u;                                    // big soft ones, small bright ones
const DUST = 0u; const SPARK = 1u; const MOTE = 2u; const PETAL = 3u; const GLITTER = 4u; const SMOKE = 5u; const CHIP = 6u;
fn ball(r: vec3f) -> vec3f { let z = r.x * 2. - 1.; let a = r.y * 6.2831853; let s = sqrt(max(1. - z * z, 0.)); return vec3f(s * cos(a), z, s * sin(a)) * pow(r.z, 0.3333); }
fn born(kind: u32, p: vec3f, v: vec3f, life: f32, size: f32, seed: f32, glow: f32) {
  var j: u32; if (kind == DUST || kind == SMOKE) { j = atomicAdd(&hd[0], 1u) % ND; } else { j = ND + atomicAdd(&hd[1], 1u) % NB; }
  pt[3u * j] = vec4f(p, life); pt[3u * j + 1u] = vec4f(v, life); pt[3u * j + 2u] = vec4f(size, f32(kind), seed, glow);
}
// Everything that broke or crashed in the last step leaves dust, sparks, glass or petals.
@compute @workgroup_size(64) fn broke(@builtin(global_invocation_id) g: vec3u) {
  let n = min(state[C_EVENTS], 4096u); if (g.x >= n) { return; } let raw = state[U_EVT + g.x]; let hit = (raw & 0x80000000u) != 0u; let i = raw & 0x1ffffu; let fr = u32(F.jit.z); let few = clamp(700. / f32(max(n, 1u)), 0.08, 1.) * select(1., 0.45, F.px[0].w > 0.);
  let p = pose[2u * i].xyz; let v = vel[2u * i].xyz; let e = info[2u * i + 1u].xyz; let mt = bitcast<u32>(info[2u * i + 1u].w) & 15u; let q = pose[2u * i + 1u]; let big = max(e.x, max(e.y, e.z)); let sp = length(v);
  if (distance(p, F.eye.xyz) > 170.) { return; }
  if ((raw & 0x40000000u) != 0u) { let U0 = F.px[11]; let m = u32(ceil(clamp(5200. / f32(max(n, 1u)), 1., 12.) * clamp(big, 0.3, 1.4))); for (var k = 0u; k < m; k++) { let r = rand3(i + k * 77u, fr); let at = p + qrot(q, (r * 2. - 1.) * e); let d = at - U0.xyz; born(MOTE, at, normalize(d + vec3f(1e-3)) * (3. + 9. * r.x) + cross(F.px[12].xyz, normalize(d + vec3f(1e-3))) * 13. * r.y + F.px[12].xyz * 14. * r.z, 0.5 + 1.5 * r.y, 0.03 + 0.05 * r.z, r.x, 2.); } return; }      // erased by Purple
  if (mt == M_GLASS || mt == M_CARGLASS) { let m = u32(ceil(select(9., 3., hit) * clamp(2200. / f32(max(n, 1u)), 0.25, 1.))); for (var k = 0u; k < m; k++) { let r = rand3(i + k * 77u, fr); born(GLITTER, p + qrot(q, (r * 2. - 1.) * e), v * 0.6 + ball(rand3(i + k, fr + 9u)) * 3.5, 1.2 + r.x * 1.6, 0.03 + 0.045 * r.y, r.z, 0.); } return; }
  if (mt == M_LEAF) { for (var k = 0u; k < 9u; k++) { let r = rand3(i + k * 77u, fr); born(PETAL, p + ball(r) * big, v * 0.5 + ball(rand3(i + k, fr + 9u)) * 2.5, 5. + r.x * 4., 0.045 + 0.03 * r.y, r.z, 0.); } return; }
  if (mt == M_METAL || mt == M_CAR || mt == M_LAMP || mt == M_SIGN) { let m = select(7u, 4u, hit); for (var k = 0u; k < m; k++) { let r = rand3(i + k * 77u, fr); born(SPARK, p + qrot(q, (r * 2. - 1.) * e), v * 0.4 + ball(rand3(i + k, fr + 9u)) * (5. + 7. * r.x) + vec3f(0., 3., 0.), 0.35 + r.y * 0.8, 0.022, r.z, 1.); } if (hit) { return; } }
  if (!hit) { for (var k = 0u; k < 5u; k++) { let r = rand3(i + k * 77u, fr); if (r.x < few) { born(CHIP, p + qrot(q, (r * 2. - 1.) * e), v * 0.8 + ball(rand3(i + k, fr + 9u)) * 4.5 + vec3f(0., 2., 0.), 2.0 + r.y * 2.5, 0.022 + 0.055 * r.z * r.z, r.y, 0.); } } }
}
// Hot rubble trails embers.
@compute @workgroup_size(64) fn trail(@builtin(global_invocation_id) g: vec3u) {
  let n = state[C_ACTIVE]; let fr = u32(F.jit.z); let a = g.x * 11u + (fr % 11u); if (a >= n) { return; } let i = state[U_ACT + a]; let v = vel[2u * i].xyz; let sp = length(v); let r = rand3(i, fr + 21u); let mt = bitcast<u32>(info[2u * i + 1u].w) & 15u;
  if (sp < 5. || mt == M_GLASS || mt == M_LEAF || r.x > clamp(sp * 0.03, 0., 0.6) * clamp(2500. / f32(max(n, 1u)), 0.1, 1.) * select(1., 0.4, F.px[0].w > 0.)) { return; } let e = info[2u * i + 1u].xyz; let p = pose[2u * i].xyz; if (distance(p, F.eye.xyz) > 150.) { return; }
  let heat = vel[2u * i].w; if (heat > 0.25) { born(MOTE, p, v * 0.4 + ball(r) * 1.5, 0.5 + r.y, 0.05 + 0.05 * r.z, r.z, 2.); }
}
@compute @workgroup_size(64) fn emit(@builtin(global_invocation_id) g: vec3u) {
  var b = 0u; for (; b < 32u; b++) { if (em[b].k.x <= 0.) { return; } if (g.x < u32(em[b].c.z + em[b].k.x)) { break; } } if (b == 32u) { return; }
  let E = em[b]; let fr = u32(F.jit.z) * 13u + b; let r = rand3(g.x, fr); let r2 = rand3(g.x + 5000u, fr); let kind = u32(E.k.y); let mode = u32(E.c.y); let dir = E.v.xyz; let sp = E.v.w; var p = E.p.xyz; var v = vec3f(0.);
  if (mode == 0u) { p += ball(r) * E.p.w; v = normalize(dir + ball(r2) * E.c.x + vec3f(1e-5)) * sp * (0.35 + 0.9 * r.x); }                                    // a burst
  else if (mode == 1u) { let d = normalize(ball(vec3f(r.xy, 1.)) + vec3f(1e-4)); p += d * E.p.w * (0.55 + 0.45 * r.z); v = -d * sp * (0.7 + 0.6 * r2.x) + cross(d, normalize(dir + ball(r2) * 0.4)) * sp * 0.8; }   // streaming inward
  else if (mode == 2u) { let a = r.x * 6.2832; let d = vec3f(cos(a), 0., sin(a)); p += d * E.p.w * (0.8 + 0.4 * r.y); v = d * sp * (0.6 + 0.8 * r2.x) + vec3f(0., sp * E.c.x * r2.y, 0.); }                     // a ring along the ground
  else if (mode == 3u) { p += dir * r.x + ball(r2) * E.p.w; v = ball(r2.zxy) * sp; }                                                                         // along a line
  else { p += (r * 2. - 1.) * vec3f(E.p.w, E.p.w * 0.45, E.p.w); v = dir * sp + ball(r2) * E.c.x; }                                                           // a box, for petals in the wind
  born(kind, p, v, E.k.z * (0.6 + 0.8 * r2.z), E.k.w * (0.6 + 0.8 * r2.y), r.z, E.c.w);
}
fn n3(p: vec3f) -> vec4f { return textureSampleLevel(noiseT, rep, p / 32., 0.); }
@compute @workgroup_size(256) fn flow(@builtin(global_invocation_id) g: vec3u) {
  let j = g.x; if (j >= ND + NB) { return; } var a = pt[3u * j]; if (a.w <= 0.) { return; } var b = pt[3u * j + 1u]; let c = pt[3u * j + 2u]; let kind = u32(c.y); let dt = F.sun.w; var v = b.xyz; var p = a.xyz; var rate = 1.;
  let Z = F.px[17]; if (Z.w > 0.5) { rate = clamp((distance(p, Z.xyz) - F.px[18].x) / (F.px[18].y - F.px[18].x), 0., 1.); }
  let tw = n3(p * 1.7 + vec3f(0., F.eye.w * 0.5, 0.)).xyz - 0.5; var drag = 0.7; var acc = vec3f(0., -9.81, 0.);
  if (kind == DUST) { drag = 1.5; acc = vec3f(0.35, 0.22, 0.2) + tw * 5.; } else if (kind == SMOKE) { drag = 1.1; acc = vec3f(0.3, 1.5, 0.2) + tw * 6.; } else if (kind == MOTE) { drag = 1.2; acc = tw * 22. + vec3f(0., 0.8, 0.); }
  else if (kind == PETAL) { drag = 1.9; acc = vec3f(0.9 + sin(F.eye.w * 2.2 + c.z * 40.) * 1.6, -1.25, 0.5 + cos(F.eye.w * 1.7 + c.z * 60.) * 1.6) + tw * 7.; } else if (kind == GLITTER) { drag = 0.9; } else if (kind == CHIP) { drag = 0.35; }
  let W = F.px[0]; if (W.w > 0.) { let d = W.xyz - p; let r2 = dot(d, d) + 5.; let gr = d * (F.px[2].z / (r2 * sqrt(r2))); let r = sqrt(r2); let k = select(0.35, 1., kind == DUST || kind == MOTE || kind == PETAL); acc += (gr + cross(F.px[1].xyz, gr) * 0.75) * k; drag += 1.6 * smoothstep(12., 2., r); let R = F.px[2].w; if (r2 < (W.w * W.w) * 2.2 + 5.) { a.w = 0.; } else if (kind == DUST || kind == SMOKE) { a.w -= dt * 5. * (1. - smoothstep(R * 1.2, R * 2.2 + 2., r)); } }
  for (var k = 0u; k < 4u; k++) { let N = F.px[3u + k]; let M = F.px[7u + k]; if (N.w > 0.) { let d = p - N.xyz; let r = length(d); let band = 1. - smoothstep(0., 9., abs(r - N.w)); v += d / max(r, 0.5) * band * dt * (M.w - 2. * floor(M.w * 0.5)) * 900. / max(r, 3.); } }
  v += acc * dt * rate; v *= exp(-drag * dt * rate); p += v * dt * rate;
  if (p.y < F.px[22].z + 0.02 && kind != DUST && kind != SMOKE) { let pit = abs(p.x) < 80. && abs(p.z) < 80.; if (!pit || p.y < -2.75) { p.y = select(0.02, -2.73, pit); v.y = abs(v.y) * 0.35; v *= 0.7; } }
  a.w -= dt * select(max(rate, select(0.35, 1., kind == MOTE || kind == SPARK)), 1. + 3. * (1. - rate), kind == DUST || kind == SMOKE); pt[3u * j] = vec4f(p, a.w); pt[3u * j + 1u] = vec4f(v, b.w);
}
