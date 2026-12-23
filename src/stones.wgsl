// ---------- loose stones: where each one lies follows from the map of the streets. Needs F, state, pose, info, messT, lin ----------
// How high the ground is here: the street, or the earth below it where the street is gone. -9 where there is nothing left
fn groundAt(p: vec2f) -> f32 { let c = vec2i(floor((p + 80.) / 2.)); if (any(c < vec2i(0)) || any(c >= vec2i(80))) { return -9.; } let i = u32(c.x * 80 + c.y) * 3u; for (var k = 0u; k < 3u; k++) { if ((state[U_STATE + i + k] & 7u) == STATIC) { return pose[2u * (i + k)].y + info[2u * (i + k) + 1u].y; } } return -9.; }
struct Stone { at: vec3f, sz: f32, an: f32, tint: f32, soot: f32, key: u32 };
fn stoneOf(ii: u32) -> Stone {
  var o: Stone; let c = vec2i(i32((ii / 4u) % 80u), i32((ii / 4u) / 80u)) - 40 + vec2i(floor((F.eye.xz + normalize(F.fwd.xz + vec2f(1e-4)) * 12.) / 0.40)); o.key = pcg(u32(c.x + 4096) * 8192u + u32(c.y + 4096)) + ii % 4u; let r = rand3(o.key, 1u); let r2 = rand3(o.key, 2u); let at = (vec2f(c) + r.xy) * 0.40;
  let big = 0.009 + 0.075 * r.z * r.z * r.z * r.z; let flat1 = distance(at, F.eye.xz); if (big * 1.2 < flat1 * 0.0009) { return o; } let M = textureSampleLevel(messT, lin, (at + 80.) / 160., 0.); if (M.y * 1.25 < r2.x + 0.04) { return o; } let y = groundAt(at); if (y < -8.) { return o; }
  let rim = max(abs(at.x - F.eye.x - F.fwd.x * 12.), abs(at.y - F.eye.z - F.fwd.z * 12.)); o.at = vec3f(at.x, y, at.y); let far = distance(o.at, F.eye.xyz); o.sz = big * smoothstep(15.6, 11., rim) * smoothstep(0.2, 0.8, far) * smoothstep(0.0009, 0.0015, big / far) * (0.7 + 0.5 * M.y); o.an = r2.y * 6.2832; o.tint = r2.z; o.soot = M.z; return o;
}
