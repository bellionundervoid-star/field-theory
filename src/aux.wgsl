// ---------- at half size: dark corners, mirror images in wet ground and glass, and shadows of the powers' own light ----------
//#include bind
//#include frame
//#include lightbase
@group(1) @binding(4) var oldT: texture_2d<f32>;                     // last frame
// Is something between here and a power? Big things from the map of walls, small things from the picture itself.
fn reaches(P: vec3f, n: vec3f, lp: vec3f, j: f32, fine: bool) -> f32 {
  let d = lp - P; let l = length(d); let dir = d / l; var T = 1.; let a = 1.35; if (l > 3.) { let n1 = clamp(i32((l - a) / 2.1), 2, 9); let st = (l - a - 0.8) / f32(n1); for (var i = 0; i < n1; i++) { T *= 1. - 0.75 * smoothstep(0.35, 0.85, wallSoft(P + n * 0.55 + dir * (a + st * (f32(i) + j)))); if (T < 0.05) { return 0.; } } }
  if (fine) { let far = min(l * 0.92, 6.5); for (var i = 0; i < 9; i++) { let s = (f32(i) + 0.35 + 0.65 * j) / 9.; let q = P + n * 0.025 + dir * far * s * s; let c = F.uvp * vec4f(q, 1.); if (c.w < 0.05) { break; } let uv = c.xy / c.w * vec2f(0.5, -0.5) + 0.5; if (any(uv < vec2f(0.)) || any(uv > vec2f(1.))) { break; } let sz = metres(textureLoad(gZ, vec2i(uv * F.res.xy), 0)); if (c.w > sz + 0.02 + 0.012 * c.w && c.w < sz + 0.9) { return T * 0.06; } } } return T;
}
struct AO2 { @location(0) m: vec4f, @location(1) s: vec4f };
@fragment fn aux(@builtin(position) fc: vec4f) -> AO2 {
  var o: AO2; o.m = vec4f(0., 0., 0., 1.); o.s = vec4f(1.); let px = min(vec2i(fc.xy) * 2, vec2i(F.res.xy) - 1); let uv = (vec2f(px) + 0.5) * F.res.zw; let z = textureLoad(gZ, px, 0); if (z <= 0.) { return o; } let ray = rayOf(uv); let dir = normalize(ray); let S = spotAt(px, ray, z); let P = S.P; let n = S.n; let V = -dir; let rough = S.rough; let sky1 = S.sky1; let j = ign(fc.xy, F.jit.z + 11.);
  // corners and gaps
  var occ = 0.; let spin = ign(fc.xy, F.jit.z + 17.) * 6.2832; let rad = clamp(1.05 / S.far / F.up.w * 0.5, 0.004, 0.16);
  for (var k = 0; k < 8; k++) { let t = (f32(k) + 0.6) / 8.; let an = spin + f32(k) * 2.4; let s = uv + vec2f(cos(an) * F.up.w / F.right.w, sin(an)) * rad * t; let sz = textureLoad(gZ, vec2i(clamp(s, vec2f(0.001), vec2f(0.999)) * F.res.xy), 0); let d = placeAt(s, sz) - P; let l = length(d); occ += max(dot(n, d / max(l, 1e-3)) - 0.10, 0.) * smoothstep(1.9, 0.4, l); }
  let ao = clamp(1. - occ / 8. * 2.1, 0.08, 1.); o.m.a = ao;
  // the two brightest lights of the powers
  if (S.kind != 3u) { for (var k = 0; k < 2; k++) { let lp = F.lp[k]; if (lp.w <= 0.) { continue; } let d = lp.xyz - P; if (dot(d, d) > lp.w * lp.w || dot(n, d) < -0.1 * length(d)) { continue; } o.s[k] = reaches(P, n, lp.xyz, j, k == 0 && S.dist < 60.); } }
  let gloss = glossOf(S); if (gloss > 0.02) { let f0 = select(0.04, 0.022, rough < 0.2);
      let nn = normalize(n + (vec3f(hash2(fc.xy + F.jit.z), 0.5) - 0.5).xzy * rough * rough * 0.75); let r = reflect(dir, nn); var m = envOf(r) * mix(0.25, 1., sky1) * mix(0.55, 1., ao); let fres = (f0 + (1. - f0) * pow(1. - max(dot(nn, V), 0.), 5.)) * mix(0.30, 1.05, gloss);
      if (fres > 0.012) {
      var t = 0.12 + 0.2 * ign(fc.xy, F.jit.z + 5.); var last = 0.; let from2 = P + n * 0.03;
      for (var k = 0; k < 20; k++) {
        var c = F.uvp * vec4f(from2 + r * t, 1.); if (c.w <= 0.05) { break; } var s = c.xy / c.w * vec2f(0.5, -0.5) + 0.5; if (any(s < vec2f(0.)) || any(s > vec2f(1.))) { break; } var sz = textureLoad(gZ, vec2i(s * F.res.xy), 0);
        if (sz > 0. && c.w > metres(sz)) {                     // went behind something: walk back to where exactly
          var lo = last; var hi = t; for (var i = 0; i < 5; i++) { let md = 0.5 * (lo + hi); c = F.uvp * vec4f(from2 + r * md, 1.); s = c.xy / c.w * vec2f(0.5, -0.5) + 0.5; sz = textureLoad(gZ, vec2i(clamp(s, vec2f(0.), vec2f(0.9999)) * F.res.xy), 0); if (sz > 0. && c.w > metres(sz)) { hi = md; } else { lo = md; } }
          c = F.uvp * vec4f(from2 + r * hi, 1.); s = c.xy / c.w * vec2f(0.5, -0.5) + 0.5; sz = textureLoad(gZ, vec2i(clamp(s, vec2f(0.), vec2f(0.9999)) * F.res.xy), 0);
          if (sz > 0. && abs(c.w - metres(sz)) < 0.14 + hi * 0.06) { let b = F.pvp * vec4f(from2 + r * hi, 1.); let o = b.xy / b.w * vec2f(0.5, -0.5) + 0.5; let fade = smoothstep(0., 0.12, min(min(o.x, 1. - o.x), o.y)); m = mix(m, min(textureSampleLevel(oldT, lin, o, 0.).rgb, vec3f(9.)), fade); break; }
        }
        last = t; t = t * 1.31 + 0.16;
      }
      o.m = vec4f(min(m * fres, vec3f(40.)), ao); }
  }
  return o;
}
