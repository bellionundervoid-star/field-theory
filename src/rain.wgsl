// ---------- rain: every drop falls on its own, hits what is there, and feels every power ----------
//#include bind
//#include frame
struct AirView { win: vec4f, k: vec4f };
@group(1) @binding(0) var<storage, read_write> dropsW: array<vec4f>;       // 2 per drop: place + state (above 0: falling, below 0: splashing), speed + how long it has been held
@group(1) @binding(1) var<storage, read> drops: array<vec4f>;
@group(1) @binding(2) var voxT: texture_3d<f32>;
@group(1) @binding(3) var openT: texture_3d<f32>;
@group(1) @binding(4) var litT: texture_3d<f32>;
@group(1) @binding(5) var<uniform> A: AirView;
//#include airgrid
fn hashU(v: u32) -> u32 { let s = v * 747796405u + 2891336453u; let w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (w >> 22u) ^ w; }
fn rnd3(a: u32, b: u32) -> vec3f { let x = hashU(a ^ hashU(b * 0x9e3779b9u + 17u)); let y = hashU(x); let z = hashU(y); return vec3f(f32(x >> 8u), f32(y >> 8u), f32(z >> 8u)) / 16777216.; }
const NEAR = 15000u;                                                       // these stay close to you
fn slowed(p: vec3f) -> f32 { let Z = F.px[17]; if (Z.w < 0.01) { return 1.; } let q = p - Z.xyz; let d = length(vec3f(q.x, q.y - clamp(q.y, -0.62, 0.62), q.z)); let s = clamp((d - 0.62) / 5.4, 0., 1.); return mix(1., s * s, Z.w); }
@compute @workgroup_size(256) fn shower(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x; if (i >= arrayLength(&dropsW) / 2u) { return; } var a = dropsW[2u * i]; var b = dropsW[2u * i + 1u]; let dt = F.sun.w; let close = i < NEAR; let half = select(23., 6.5, close); let c = F.eye.xyz + F.fwd.xyz * vec3f(1., 0., 1.) * select(15., 3.6, close); let me = rnd3(i, 3u);
  if (me.x > F.hero.w) { dropsW[2u * i] = vec4f(0.); return; } let r = rnd3(i, u32(F.jit.z) + 77u); let fallTo = vec3f(-0.5 + F.fx[1].x * 60., -8.2 - 1.6 * me.y, 0.4 + F.fx[1].z * 60.);
  if (a.w < 0.) { a.w += dt * 7.; if (a.w < 0.) { dropsW[2u * i] = a; return; } a.w = 0.; b.w = 1e4; }
  if (a.w == 0.) {                                                         // a new one, high up, if the sky is open there
    let first = b.w < 1e3; let top = select(clamp(F.eye.y + 17., 15., 38.), F.eye.y + 5.5, close); let y = select(top - r.y * 1.5, mix(0.2, top, r.y), first); let p = vec3f(c.x + (r.x * 2. - 1.) * half, y, c.z + (r.z * 2. - 1.) * half);
    if (textureSampleLevel(openT, lin, (p - VO) / (vec3f(VN) * VC), 0.).r * inGrid(p) + (1. - inGrid(p)) < 0.34 || wallAt(p) > 0.5) { dropsW[2u * i] = vec4f(p, -0.4 - r.x); return; } a = vec4f(p, 1.); b = vec4f(fallTo, 0.); }
  var p = a.xyz; var v = b.xyz; let rate = slowed(p); v += (fallTo - v) * (1. - exp(-dt * 4.5 * rate));
  let W = F.px[0]; if (W.w > 0.) { let d = W.xyz - p; let r2 = dot(d, d) + 6.; let l = sqrt(r2); let gr = d * (F.px[2].z * 1.5 / (r2 * l)); v += (gr + cross(F.px[1].xyz, gr) * 0.9) * dt * 2.2 * rate; if (l < F.px[2].w * 0.9 + 1.) { dropsW[2u * i] = vec4f(p, -0.02); return; } }
  for (var k = 0u; k < 4u; k++) { let N = F.px[3u + k]; let M = F.px[7u + k]; if (N.w > 0.) { let d = p - N.xyz; let l = length(d); let band = 1. - smoothstep(0., 9., abs(l - N.w)); v += d / max(l, 0.5) * band * dt * rate * 5200. / (l + 12.) * select(0.4, 1., M.y > 0.); } }
  let C = F.px[15]; if (C.w > 0.) { let d = p - C.xyz; let l = length(d); v += d / max(l, 0.2) * exp(-l * 0.42) * C.w * 2600. * dt * rate; } let U = F.px[11]; if (U.w > 0.) { let d = p - U.xyz; let l = max(length(d), 0.2); v += (d / l * 120. + cross(F.px[12].xyz, d / l) * 160.) * exp(-max(l - U.w, 0.) * 0.35) * dt * rate; }
  let sp = length(v); if (sp > 60.) { v *= 60. / sp; } p += v * dt * rate; b.w += dt * (1. - rate); if (b.w > 9. + 6. * me.z) { a.w = 0.; b.w = 1e4; dropsW[2u * i] = vec4f(p, 0.); dropsW[2u * i + 1u] = b; return; }      // held long enough: it evaporates
  let q = p - c; if (abs(q.x) > half) { p.x -= 2. * half * sign(q.x); } if (abs(q.z) > half) { p.z -= 2. * half * sign(q.z); }
  if (p.y < 0.02 && wallAt(vec3f(p.x, -0.2, p.z)) > 0.5) { a = vec4f(p.x, 0.02, p.z, -1.); } else if (wallAt(p) > 0.5) { let up1 = floor((p.y - VO.y) / VC) * VC + VO.y + VC; let roof = wallAt(vec3f(p.x, up1 + 0.1, p.z)) < 0.5; a = vec4f(p.x, up1 - select(0., 0.30, roof && up1 > 1.), p.z, select(-0.02, -1., roof)); } else if (p.y < -2.7) { a = vec4f(p.x, -2.7, p.z, -1.); } else if (p.y > F.eye.y + 40.) { a.w = 0.; b.w = 1e4; } else { a = vec4f(p, 1.); }
  dropsW[2u * i] = a; dropsW[2u * i + 1u] = vec4f(v, b.w);
}
struct RO { @builtin(position) pos: vec4f, @location(0) uv: vec2f, @location(1) @interpolate(flat) c: vec4f, @location(2) @interpolate(flat) k: f32 };
@vertex fn rainVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) i: u32) -> RO {
  var o: RO; o.pos = vec4f(2., 2., 2., 1.); let a = drops[2u * i]; if (a.w == 0. || (a.w < 0. && a.w < -1.) || F.hero.w <= 0.) { return o; } let v = drops[2u * i + 1u].xyz; let q = array<vec2f, 6>(vec2f(-1., -1.), vec2f(1., -1.), vec2f(1., 1.), vec2f(-1., -1.), vec2f(1., 1.), vec2f(-1., 1.))[vi]; let view = a.xyz - F.eye.xyz; let far = dot(view, F.fwd.xyz); if (far < 0.12) { return o; }
  let px = far * 2. * F.up.w * F.res.w; let uvw = (a.xyz - A.win.xyz) / (vec3f(AN) * AC); let e = min(uvw, 1. - uvw); let inside = step(0., min(e.x, min(e.y, e.z))); let li = textureSampleLevel(litT, lin, uvw, 0.).rgb * inside + F.ambUp.rgb * 0.5 + F.sunC.rgb * 0.03; o.uv = q;
  if (a.w < 0.) { let age = 1. + a.w; if (far > 22. || a.w > -0.05) { return o; } let big = 0.35 + 0.9 * rnd3(i, 5u).x; let s = (0.010 + 0.040 * age) * big; let w = a.xyz + F.right.xyz * q.x * s + vec3f(0., 1., 0.) * (q.y * 0.5 + 0.5) * s * 0.75; o.pos = F.vp * vec4f(w, 1.); o.c = vec4f(li * 0.55 * (1. - age) * smoothstep(20., 5., far), 1.); o.k = 2. + age; return o; }
  let rate = slowed(a.xyz); let run = v * rate * 0.021; let l = length(run); let still = smoothstep(0.05, 0.012, l); var ax = run / max(l, 1e-4); if (l < 1e-3) { ax = vec3f(0., 1., 0.); } let side = normalize(cross(ax, view) + vec3f(1e-6)); let real = mix(0.0013, 0.0052, still); let wide = max(real, px * mix(0.42, 0.75, still)); let long = max(l * 0.5, wide); let up1 = mix(ax, F.up.xyz, still); let sd = normalize(mix(side, F.right.xyz, still));
  o.pos = F.vp * vec4f(a.xyz + sd * q.x * wide + up1 * q.y * long, 1.); let thin = min(real / wide, 1.); o.c = vec4f(li * mix(0.85, 2.6, still) * thin * smoothstep(0.12, 0.7, far) + vec3f(.55, .75, 1.) * 0.35 * still * thin, 1.); o.k = still; return o;
}
@fragment fn rainFS(i: RO) -> @location(0) vec4f {
  if (i.k >= 2.) { let x = i.uv.x; let y = i.uv.y * 0.5 + 0.5; let age = i.k - 2.; let bead = smoothstep(0.16, 0., length(vec2f(x * 0.8, y - 0.75 * sin(age * 3.1)))); let crown = smoothstep(0.30, 0., y) * smoothstep(0.30, 0., abs(abs(x) - 0.25 - 0.70 * age)) * 0.7 + bead * 0.8 + smoothstep(0.13, 0., length(vec2f(abs(x) - 0.55 * age - 0.1, y - 0.45 * sin(age * 3.1)))) * 0.6; return vec4f(i.c.rgb * crown, 0.); }
  let r = length(i.uv * vec2f(1., mix(0.9, 1., i.k))); let streak = (1. - abs(i.uv.x)) * (1. - i.uv.y * i.uv.y); let ball = smoothstep(1., 0.55, r) * (0.35 + 0.9 * smoothstep(0.45, 0.95, r)) + 1.6 * smoothstep(0.34, 0., length(i.uv - vec2f(-0.28, 0.34))); return vec4f(i.c.rgb * mix(streak, ball, i.k), 0.);
}
