//#frame
// ---------- which blocks each camera can see, and where the lamps are now ----------
@group(0) @binding(0) var<uniform> F: Frame;
@group(0) @binding(1) var<storage, read> pose: array<vec4f>;
@group(0) @binding(2) var<storage, read> info: array<vec4f>;
@group(0) @binding(3) var<storage, read> state: array<u32>;
@group(0) @binding(4) var<storage, read_write> vis: array<u32>;
@group(0) @binding(5) var<storage, read_write> draws: array<atomic<u32>>;
@group(0) @binding(6) var<storage, read> lamps: array<vec4f>;
@group(0) @binding(7) var<storage, read_write> lights: array<vec4f>;
@group(0) @binding(8) var<storage, read> vel: array<vec4f>;
@group(0) @binding(9) var<storage, read> bonds: array<u32>;
@group(0) @binding(10) var<storage, read> sides: array<u32>;
@group(0) @binding(11) var messT: texture_2d<f32>;
@group(0) @binding(12) var lin: sampler;
//#include common_draw
//#include stones
@compute @workgroup_size(1) fn begin() { for (var k = 0u; k < 10u; k++) { atomicStore(&draws[5u * k], array<u32, 10>(36u, 36u, 36u, 408u, 240u, 204u, 432u, 360u, 144u, 36u)[k]); atomicStore(&draws[5u * k + 1u], 0u); atomicStore(&draws[5u * k + 2u], 0u); atomicStore(&draws[5u * k + 3u], 0u); atomicStore(&draws[5u * k + 4u], 0u); } }
fn put(k: u32, i: u32) { vis[k * MAXB + atomicAdd(&draws[5u * k + 1u], 1u)] = i; }
fn put2(k: u32, i: u32) { let n = atomicAdd(&draws[5u * k + 1u], 1u); if (n < 8192u) { vis[3u * MAXB + (k - 3u) * 8192u + n] = i; } else { atomicSub(&draws[5u * k + 1u], 1u); } }   // short lists: leaves, wheels, leaf shadows
// One bit for every side where something was torn off.
fn tornOf(i: u32, st: u32) -> u32 {
  if (((st >> 8u) & 3u) > 0u) { let r = rand3(i, 63u); return (1u << u32(r.x * 5.99)) | (1u << u32(r.y * 5.99)); } let f = sides[i]; if (f == 0u) { return 0u; } var m = 0u; let still = (st & 7u) == STATIC;
  for (var k = 0u; k < 8u; k++) { let n = (f >> (4u * k)) & 15u; if (n == 0u) { continue; } let b = bonds[8u * i + k]; if (b == 0u || (still && (state[U_STATE + b - 1u] & 7u) != STATIC)) { m |= 1u << (n - 1u); } } return m;
}
@compute @workgroup_size(256) fn cull(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x; if (i >= MAXB) { return; } if ((state[U_STATE + i] & 7u) == FREE) { return; }
  let mt = bitcast<u32>(info[2u * i + 1u].w) & 15u; let p = pose[2u * i].xyz; let r = length(info[2u * i + 1u].xyz) + select(0.1, 0.35, mt == M_LEAF); let d = p - F.eye.xyz; let z = dot(d, F.fwd.xyz);
  var hide = false; if ((state[U_STATE + i] & 7u) != STATIC) { let s = F.hero.xyz + vec3f(0., 0.5, 0.) - F.eye.xyz; let t = clamp(dot(d, s) / max(dot(s, s), 1e-3), 0., 0.92); hide = (distance(d, s * t) < r * 0.75 + 0.22 && t < 0.9) || opened(p, r, i, length(vel[2u * i].xyz)) < 0.02; }       // flying debris never blocks the view of you
  if (!hide && z > -r && abs(dot(d, F.right.xyz)) < z * F.right.w + r * sqrt(1. + F.right.w * F.right.w) && abs(dot(d, F.up.xyz)) < z * F.up.w + r * sqrt(1. + F.up.w * F.up.w) && r > z * 0.0007) { if (mt == M_LEAF) { put2(3u, i); } else if (mt == M_TIRE) { put2(4u, i); } else {
    var torn = 0u; let far = length(d); let st = state[U_STATE + i]; if (F.sunC.w > 0.5 && far < 75. && (mt == M_CONCRETE || mt == M_PANEL || mt == M_CAR)) { torn = tornOf(i, st); } put(0u, i | (torn << 17u));
    if (torn != 0u && mt != M_CAR && far < 44.) { let e = info[2u * i + 1u].xyz; for (var k = 0u; k < 6u; k++) { if ((torn & (1u << k)) == 0u) { continue; } let a = e[(k / 2u + 1u) % 3u]; let b = e[(k / 2u + 2u) % 3u]; if (min(a, b) > 0.055 && max(a, b) > 0.14 && max(a, b) > far * 0.009) { let w = i | (k << 17u); if (far < 17.) { put2(6u, w); } else { put2(8u, w); } if (far < 23. && max(a, b) > 0.2) { put2(7u, w); } } } }
  } }
  let a = F.sh0 * vec4f(p, 1.); if (all(abs(a.xy) < vec2f(1. + r * F.shR.x)) && a.z < 1.) { if (mt == M_LEAF) { put2(5u, i); } else { put(1u, i); } }
  let b = F.sh1 * vec4f(p, 1.); if (F.shR.z > 0.5 && r > 0.3 && all(abs(b.xy) < vec2f(1. + r * F.shR.y)) && b.z < 1.) { put(2u, i); }
}
@compute @workgroup_size(64) fn stones(@builtin(global_invocation_id) g: vec3u) {
  if (g.x >= 25600u) { return; } let s = stoneOf(g.x); if (s.sz <= 0.) { return; } let d = s.at - F.eye.xyz; let z = dot(d, F.fwd.xyz); if (z > 0.05 && abs(dot(d, F.right.xyz)) < z * F.right.w + 0.15 && abs(dot(d, F.up.xyz)) < z * F.up.w + 0.15) { put2(9u, g.x); }
}
@compute @workgroup_size(1) fn lampsNow() {
  let n = u32(F.shR.w);
  for (var k = 0u; k < n; k++) {
    let a = lamps[2u * k]; let c = lamps[2u * k + 1u]; let i = u32(a.x); let s = state[U_STATE + i]; var on = 1.;
    if ((s & 7u) == FREE) { on = 0.; } else if ((s & 7u) != STATIC) { on = step(0.5, rand(u32(F.eye.w * 11.), k)) * 0.5 * smoothstep(7., 22., distance(pose[2u * i].xyz, F.eye.xyz)); }      // a torn-off sign flickers
    let h = info[2u * i + 1u].xyz; lights[2u * k] = vec4f(pose[2u * i].xyz + qrot(pose[2u * i + 1u], vec3f(0., -a.w, 0.)), a.z); let even = select(1., clamp(0.34 / max(dot(c.rgb, vec3f(0.2126, 0.7152, 0.0722)), 0.05), 0.25, 1.), (bitcast<u32>(info[2u * i + 1u].w) & 15u) == M_SIGN); lights[2u * k + 1u] = vec4f(c.rgb * a.y * on * even, on);      // a yellow sign must not outshine a red one
  }
}
@compute @workgroup_size(64) fn lampGrid(@builtin(global_invocation_id) g: vec3u) {               // 24 x 24 squares of 8 m, up to 12 lamps each
  let cell = g.x; if (cell >= 576u) { return; } let lo = vec2f(f32(cell % 24u), f32(cell / 24u)) * 8. - 96.; let n = u32(F.shR.w); var m = 0u; var o = array<vec4f, 3>(vec4f(0.), vec4f(0.), vec4f(0.));
  for (var k = 0u; k < n && m < 12u; k++) { let l = lights[2u * k]; if (lights[2u * k + 1u].w > 0. && distance(clamp(l.xz, lo, lo + 8.), l.xz) < l.w) { o[m / 4u][m % 4u] = f32(k + 1u); m++; } }
  for (var k = 0u; k < 3u; k++) { lights[192u + cell * 3u + k] = o[k]; }
}
