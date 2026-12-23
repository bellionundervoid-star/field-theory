//#frame
fn hash1(p: vec2f) -> f32 { var q = fract(vec3f(p.xyx) * 0.1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
fn hash2(p: vec2f) -> vec2f { var q = fract(vec3f(p.xyx) * vec3f(0.1031, 0.1030, 0.0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
fn ign(p: vec2f, k: f32) -> f32 { return fract(52.9829189 * fract(dot(p + 5.588238 * (k % 64.), vec2f(0.06711056, 0.00583715)))); }      // noise that averages out quickly
fn n3(p: vec3f) -> vec4f { let i = floor(p); let f = fract(p); return textureSampleLevel(noiseT, rep, (i + f * f * (3. - 2. * f) + 0.5) / 32., 0.); }   // smooth random field, 4 at once
fn fbm(p: vec3f) -> f32 { return n3(p).x * 0.5 + n3(p * 2.03 + 7.1).y * 0.25 + n3(p * 4.1 + 3.7).z * 0.125 + n3(p * 8.3 + 1.3).w * 0.0625 + 0.03; }
fn luma(c: vec3f) -> f32 { return dot(c, vec3f(0.2126, 0.7152, 0.0722)); }
// Where the ray through this pixel goes, one metre deep. Multiply by the depth in metres.
fn rayOf(uv: vec2f) -> vec3f { let n = vec2f(uv.x * 2. - 1., 1. - uv.y * 2.) - F.jit.xy; return F.fwd.xyz + F.right.xyz * (n.x * F.right.w) + F.up.xyz * (n.y * F.up.w); }
fn metres(z: f32) -> f32 { return F.fwd.w / max(z, 1e-7); }

// ---------- sky ----------
fn skyPlain(d: vec3f) -> vec3f {
  let h = max(d.y, 0.); let s = max(dot(d, F.sun.xyz), 0.); let flat2 = max(dot(normalize(d.xz + vec2f(1e-5)), normalize(F.sun.xz + vec2f(1e-5))), 0.);
  var c = mix(F.skyLow.rgb, F.skyMid.rgb, smoothstep(0., 0.28, h)); c = mix(c, F.skyTop.rgb, smoothstep(0.2, 0.85, h));
  c = mix(c, F.skyGlow.rgb, exp(-h * 7.) * pow(flat2, 3.) * 0.75 + pow(s, 10.) * 0.35);
  return c * mix(0.35, 1., smoothstep(-0.12, 0.02, d.y));
}
// Painted clouds: hard bright rims on the side of the sun, soft dark bellies.
fn cloudAt(p: vec2f) -> f32 {
  let t = F.eye.w * 0.004; let w = n3(vec3f(p * 0.6 + t, 3.)).xy - 0.5; let q = p + w * 0.9;
  let big = n3(vec3f(q * 0.55 + t, 0.5)).x; let f = fbm(vec3f(q * 1.7 + t * 2., 4.)); return smoothstep(0.47 - 0.24 * F.hero.w, 0.78 - 0.16 * F.hero.w, big * 0.55 + f * 0.62);
}
fn sky(d: vec3f) -> vec3f {
  var c = skyPlain(d); let s = max(dot(d, F.sun.xyz), 0.);
  if (d.y > 0.) {
    let q = d.xz / (d.y + 0.35) * 46.; let st = floor(q); let tw = hash2(st); let off = fract(q) - 0.5 - (hash2(st + 9.) - 0.5) * 0.7; let tws = 0.6 + 0.4 * sin(F.eye.w * (1.5 + tw.y * 3.) + tw.y * 40.);
    c += mix(vec3f(0.7, 0.85, 1.), vec3f(1., 0.85, 0.7), tw.y) * step(0.90, tw.x) * exp(-dot(off, off) * 260. / (0.4 + tw.y)) * tws * F.heat.w * F.heat.w * smoothstep(0.03, 0.35, d.y) * 2.6 * (1. - 0.75 * F.hero.w);
  }
  c += F.sunC.rgb * (smoothstep(0.99945, 0.9997, s) * 3. + pow(s, 900.) * 0.6);
  if (d.y > 0.015) {
    let p = d.xz / (d.y + 0.16) * 1.15; let a = cloudAt(p); let toSun = normalize(F.sun.xz) * 0.16;
    if (a > 0.003) {
      let b = cloudAt(p + toSun); let lit = smoothstep(-0.12, 0.45, a - b) ; let rim = smoothstep(0., 0.25, a) * (1. - smoothstep(0.25, 0.75, a));
      var k = mix(F.cloudB.rgb, F.cloudA.rgb, clamp(lit * 0.75 + rim * 0.55 * pow(s, 2.), 0., 1.)); k += F.sunC.rgb * rim * pow(s, 12.) * 0.35; k += vec3f(.060, .036, .040) * F.hero.w * (0.35 + 0.65 * exp(-d.y * 3.2)) * (0.55 + 0.9 * a);      // rain clouds, lit from below by the city
     
      c = mix(c, k, a * smoothstep(0.015, 0.14, d.y) * 0.94);
    }
  }
  return c;
}
fn envOf(d: vec3f) -> vec3f { let a = atan2(d.z, d.x) / 6.2831853 + 0.5; let e = asin(clamp(d.y, -1., 1.)) / 3.1415927 + 0.5; return textureSampleLevel(envT, lin, vec2f(a, 1. - e), 0.).rgb; }
