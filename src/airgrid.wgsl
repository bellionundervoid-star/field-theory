// ---------- the two grids of the air: walls of the whole arena (fixed), gas around the action (moves with it) ----------
const VN = vec3i(216, 72, 216); const VC = 0.75; const VO = vec3f(-81., -4.5, -81.);
const AN = vec3i(96, 56, 96); const AC = 0.875; const CN = vec3i(48, 28, 48);
fn inGrid(p: vec3f) -> f32 { let q = (p - VO) / VC; return select(0., 1., all(q > vec3f(0.)) && all(q < vec3f(VN))); }
fn wallAt(p: vec3f) -> f32 { let c = vec3i(floor((p - VO) / VC)); if (c.y < 0 || p.y < -2.75) { return 1.; } if (any(c < vec3i(0)) || any(c >= VN)) { return select(0., 1., p.y < 0.); } return textureLoad(voxT, c, 0).r; }
fn wallSoft(p: vec3f) -> f32 { return textureSampleLevel(voxT, lin, (p - VO) / (vec3f(VN) * VC), 0.).r * inGrid(p); }
// Colour of glowing gas. heat: 0 cold, 1 white-hot. hue: 0 Red, 0.5 Purple, 1 Blue
fn gas(heat: f32, hue: f32) -> vec3f {
  let r = array<vec3f, 4>(vec3f(.050, .0006, .0022), vec3f(.80, .0030, .0080), vec3f(4.6, .040, .050), vec3f(9.0, 1.05, .95)); let u = array<vec3f, 4>(vec3f(.030, .003, .090), vec3f(.62, .040, 1.7), vec3f(4.4, .75, 5.4), vec3f(7.6, 5.4, 8.6)); let b = array<vec3f, 4>(vec3f(.002, .016, .12), vec3f(.015, .30, 2.0), vec3f(.42, 2.9, 5.6), vec3f(4.6, 7.2, 8.2));
  let k1 = smoothstep(0.02, 0.34, heat); let k2 = smoothstep(0.30, 0.85, heat); let k3 = smoothstep(0.80, 1.60, heat); let a1 = clamp(hue * 2., 0., 1.); let a2 = clamp(hue * 2. - 1., 0., 1.); var c: array<vec3f, 4>; for (var i = 0; i < 4; i++) { c[i] = mix(mix(r[i], u[i], a1), b[i], a2); }
  return mix(mix(mix(c[0] * smoothstep(0., 0.05, heat), c[1], k1), c[2], k2), c[3], k3);
}
