//#frame
// ---------- what destruction leaves behind: dust, grit and soot, kept on a map of the streets ----------
@group(0) @binding(0) var<uniform> F: Frame;
@group(0) @binding(1) var<uniform> A: array<vec4f, 4>;                  // where the window of moving air is
@group(0) @binding(2) var<storage, read> pose: array<vec4f>;
@group(0) @binding(3) var<storage, read> info: array<vec4f>;
@group(0) @binding(4) var<storage, read> vel: array<vec4f>;
@group(0) @binding(5) var<storage, read> state: array<u32>;
@group(0) @binding(6) var<storage, read_write> got: array<atomic<u32>>; // what fell since the last look: grit, dust
@group(0) @binding(7) var<storage, read_write> kept: array<vec4f>;      // dust, grit, soot
@group(0) @binding(8) var denT: texture_3d<f32>;
@group(0) @binding(9) var lin: sampler;
@group(0) @binding(10) var show: texture_storage_2d<rgba8unorm, write>;
@group(0) @binding(11) var<uniform> M: vec4f;                           // seconds since the last look, rain
//#include common_draw
const MN = 320; const MC = 0.5; const MO = -80.;
fn stony(mt: u32) -> f32 { return array<f32, 16>(1., .9, 0., .05, .7, .8, .05, .15, 0., .6, .05, 0., 0., .05, .7, 1.)[mt]; }
fn drop(c: vec2i, grit: f32, dust: f32) { if (any(c < vec2i(0)) || any(c >= vec2i(MN))) { return; } let k = 2u * u32(c.y * MN + c.x); atomicAdd(&got[k], u32(grit * 4096.)); atomicAdd(&got[k + 1u], u32(dust * 4096.)); }
fn squareOf(p: vec3f) -> vec2i { return vec2i(floor((p.xz - MO) / MC)); }
fn lowest(i: u32) -> f32 { let e = info[2u * i + 1u].xyz; let q = pose[2u * i + 1u]; return pose[2u * i].y - abs(qrot(q, vec3f(e.x, 0., 0.)).y) - abs(qrot(q, vec3f(0., e.y, 0.)).y) - abs(qrot(q, vec3f(0., 0., e.z)).y); }
// Pieces that scrape over the ground wear down.
@compute @workgroup_size(64) fn grind(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= state[C_ACTIVE]) { return; } let i = state[U_ACT + g.x]; let s = stony(bitcast<u32>(info[2u * i + 1u].w) & 15u); if (s <= 0.) { return; } let v = length(vel[2u * i].xyz); let p = pose[2u * i].xyz; if (v < 0.8 || p.y > 3.) { return; }
  if (lowest(i) > 0.32) { return; } let e = info[2u * i + 1u].xyz; let wide = 4. * max(e.x * e.y, max(e.y * e.z, e.x * e.z)); let a = 0.34 * min(v, 10.) * F.sun.w * clamp(wide * 3., 0.15, 2.) * s; let c = squareOf(p + (rand3(i, u32(F.jit.z)) - 0.5) * vec3f(e.x + 0.4, 0., e.z + 0.4)); drop(c, a, a * 0.8);
}
// What breaks or crashes rains crumbs on the ground below it.
@compute @workgroup_size(64) fn landed(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= min(state[C_EVENTS], 4096u)) { return; } let raw = state[U_EVT + g.x]; if ((raw & 0x40000000u) != 0u) { return; } let i = raw & 0x1ffffu; let s = stony(bitcast<u32>(info[2u * i + 1u].w) & 15u); if (s <= 0.) { return; }
  let p = pose[2u * i].xyz; let e = info[2u * i + 1u].xyz; let size = clamp(pow(8. * e.x * e.y * e.z, 0.3333), 0.1, 1.4); let hit = (raw & 0x80000000u) != 0u; if (hit && p.y > 2.5) { return; } let R = 0.5 * size + select(0.35 * sqrt(max(p.y, 0.)), 0., hit);
  for (var k = 0u; k < 9u; k++) { let r = rand3(i + k * 131u, u32(F.jit.z)); let a = r.x * 6.2832; let d = R * 1.6 * sqrt(r.y); drop(squareOf(p + vec3f(cos(a) * d, 0., sin(a) * d)), s * size * select(0.10, 0.17, hit) * (0.4 + r.z), s * size * 0.05); let r2 = rand3(i + k * 131u, u32(F.jit.z) + 7u); let b = r2.x * 6.2832; let w = (R * 2. + 3.5) * sqrt(r2.y); drop(squareOf(p + vec3f(cos(b) * w, 0., sin(b) * w)), 0., s * size * 0.11); }      // the fine dust travels further
}
@compute @workgroup_size(8, 8) fn keep(@builtin(global_invocation_id) g: vec3u) {
  let i = g.y * u32(MN) + g.x; var v = kept[i]; let grit = f32(atomicExchange(&got[2u * i], 0u)) / 4096.; let dust = f32(atomicExchange(&got[2u * i + 1u], 0u)) / 4096.;
  v.y += grit * (1. - 0.7 * v.y); v.x += dust * (1. - 0.6 * v.x); let u = (vec3f(MO + (f32(g.x) + 0.5) * MC, 0.7, MO + (f32(g.y) + 0.5) * MC) - A[0].xyz) / (vec3f(96., 56., 96.) * A[0].w);
  if (all(u > vec3f(0.01)) && all(u < vec3f(0.99))) { let d = textureSampleLevel(denT, lin, u, 0.); v.x += max(d.x - 0.03, 0.) * M.x * 0.45 * (1. - 0.6 * v.x); v.z += max(d.y - 0.03, 0.) * M.x * 0.42 * (1. - 0.5 * v.z); }      // dust and soot sink out of the air
  v.x *= exp(-M.x * 0.010 * M.y); v = clamp(v, vec4f(0.), vec4f(1.)); kept[i] = v; textureStore(show, vec2i(g.xy), v);          // rain slowly washes it away
}
