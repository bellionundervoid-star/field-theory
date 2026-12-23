// ---------- light near a great mass, followed step by step ----------
// Lengths are in horizon radii. Around a mass that does not spin, light moves exactly as if pulled by a = -3/2 h^2 r / |r|^5.
struct Bent { p: vec3f, gone: f32, d: vec3f, len: f32 };
// far: stop here, something solid is in the way.
fn follow(ro: vec3f, rd: vec3f, far: f32, edge: f32, n: i32) -> Bent {
  var o: Bent; var p = ro; var v = rd; let hv = cross(p, v); let h2 = 1.5 * dot(hv, hv); var len = 0.; var r = length(p); var a = p * (-h2 / (r * r * r * r * r));
  for (var i = 0; i < n; i++) {
    if (r < 1.) { o.gone = 1.; break; } if ((r > edge && dot(p, v) > 0.) || len > far) { break; }
    let ds = 0.16 * max(r - 0.70, 0.22); let vm = v + a * (0.5 * ds); let q = p + vm * ds; let r1 = length(q); a = q * (-h2 / (r1 * r1 * r1 * r1 * r1)); v = vm + a * (0.5 * ds); p = q; r = r1; len += ds;
  }
  o.p = p; o.d = normalize(v); o.len = len; return o;
}
