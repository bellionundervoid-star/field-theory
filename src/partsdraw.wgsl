// ---------- drawing the particles ----------
//#include bind
//#include frame
@group(1) @binding(0) var<storage, read> pt: array<vec4f>;
@group(1) @binding(1) var gZ: texture_depth_2d;
@group(1) @binding(2) var sh1T: texture_depth_2d;
const ND = 7168u;
fn quad(v: u32) -> vec2f { return array<vec2f, 6>(vec2f(-1., -1.), vec2f(1., -1.), vec2f(1., 1.), vec2f(-1., -1.), vec2f(1., 1.), vec2f(-1., 1.))[v]; }
fn sunlit(p: vec3f) -> f32 { let q = F.sh1 * vec4f(p, 1.); if (any(abs(q.xy) > vec2f(0.99))) { return 1.; } let t = vec2i((q.xy * vec2f(0.5, -0.5) + 0.5) * vec2f(textureDimensions(sh1T))); return select(1., 0., q.z > textureLoad(sh1T, t, 0) + 0.002); }
struct DO { @builtin(position) pos: vec4f, @location(0) uv: vec2f, @location(1) @interpolate(flat) k: vec4f, @location(2) @interpolate(flat) L: vec3f, @location(3) @interpolate(flat) S: vec3f, @location(4) @interpolate(flat) far: f32, @location(5) @interpolate(flat) q: vec3f };
@vertex fn dustVS(@builtin(vertex_index) v: u32, @builtin(instance_index) i: u32) -> DO {
  var o: DO; let a = pt[3u * i]; let b = pt[3u * i + 1u]; let c = pt[3u * i + 2u]; o.pos = vec4f(2., 2., 2., 1.); if (a.w <= 0.) { return o; }
  let age = 1. - a.w / b.w; let size = c.x * (0.55 + 2.3 * sqrt(age)); let q = quad(v); let an = c.z * 6.28 + age * (c.z - 0.5) * 1.6; let t = vec2f(q.x * cos(an) - q.y * sin(an), q.x * sin(an) + q.y * cos(an));
  let far = dot(a.xyz - F.eye.xyz, F.fwd.xyz); if (far < 0.25) { return o; } let w = a.xyz + (F.right.xyz * t.x + F.up.xyz * t.y) * size; o.pos = F.uvp * vec4f(w, 1.); o.uv = q; o.far = far; o.q = a.xyz;
  let smoke = c.y > 4.5; o.k = vec4f(age, c.z, smoothstep(0., 0.07, age) * (1. - smoothstep(0.35, 1., age)) * smoothstep(0.3, 2.2, far) * select(0.55, 0.75, smoke), size);
  let s = (sunlit(a.xyz) + sunlit(a.xyz + vec3f(size * 0.6, 0.3, 0.)) + sunlit(a.xyz + vec3f(-size * 0.6, 0.6, size * 0.5))) / 3.; var L = mix(F.ambDn.rgb, F.ambUp.rgb, 0.65) * 1.15;
  for (var k = 0; k < 6; k++) { let lp = F.lp[k]; if (lp.w > 0.) { let d2 = dot(lp.xyz - a.xyz, lp.xyz - a.xyz); let m = max(1. - d2 / (lp.w * lp.w), 0.); L += F.lc[k].rgb * m * m / (2.2 + d2 * 0.22) * 0.6; } }
  let tint = select(mix(vec3f(.78, .74, .70), vec3f(.62, .57, .54), c.z), select(vec3f(.42, .33, .27), vec3f(.07, .075, .09), smoke), c.w > 0.5 || smoke); o.L = L * tint; o.S = F.sunC.rgb * s * 0.34 * tint; return o;
}
struct WB { @location(0) a: vec4f, @location(1) r: f32 };
@fragment fn dustFS(i: DO) -> WB {
  let r2 = dot(i.uv, i.uv); if (r2 > 1.) { discard; } let n = vec3f(i.uv, sqrt(1. - r2)); let ca = cos(i.k.y * 71.); let sa = sin(i.k.y * 71.); let P = vec3f((i.uv.x * ca - i.uv.y * sa) * 1.7, (i.uv.x * sa + i.uv.y * ca) * 1.7, i.k.y * 90. + i.k.x * 1.6); let f = n3(P).x * 0.5 + n3(P * 2.3 + 5.).y * 0.3 + n3(P * 5.1 + 2.).z * 0.2;
  var al = smoothstep(0.02, 0.55, (1. - sqrt(r2)) * 1.25 + (f - 0.52) * 1.25 - i.k.x * 0.35) * i.k.z; let z = textureLoad(gZ, vec2i(i.pos.xy * 2.), 0); if (z > 0.) { al *= clamp((metres(z) - i.far + i.k.w * 0.25) / (i.k.w * 0.7), 0., 1.); } if (al < 0.004) { discard; }
  let wn = normalize(F.right.xyz * (n.x + (f - 0.5) * 0.9) + F.up.xyz * (n.y + (f - 0.5) * 0.9) - F.fwd.xyz * n.z); let nl = dot(wn, F.sun.xyz); let back = pow(max(dot(normalize(i.q - F.eye.xyz), F.sun.xyz), 0.), 6.);
  let lit = smoothstep(-0.25, 0.10, nl) * 0.55 + smoothstep(0.25, 0.5, nl) * 0.45; var c = i.L * (0.72 + 0.4 * f + 0.25 * wn.y) + i.S * (lit + back * (1. - r2) * 1.4); let w = al * clamp(6. / (0.4 + i.far * 0.12), 0.05, 12.); var o: WB; o.a = vec4f(c * w, w); o.r = al; return o;
}
struct SO { @builtin(position) pos: vec4f, @location(0) uv: vec2f, @location(1) @interpolate(flat) c: vec4f, @location(2) @interpolate(flat) k: vec4f };
@vertex fn sparkVS(@builtin(vertex_index) v: u32, @builtin(instance_index) ii: u32) -> SO {
  var o: SO; let i = ii + ND; let a = pt[3u * i]; let b = pt[3u * i + 1u]; let c = pt[3u * i + 2u]; o.pos = vec4f(2., 2., 2., 1.); if (a.w <= 0.) { return o; } let kind = u32(c.y); let life = a.w / b.w; let q = quad(v);
  let far = dot(a.xyz - F.eye.xyz, F.fwd.xyz); if (far < 0.15) { return o; } var up = F.up.xyz; var rt = F.right.xyz; var size = vec2f(c.x); o.uv = q; o.k = vec4f(f32(kind), life, c.z, 0.);
  if (kind == 1u || kind == 2u) {                                       // streaks along the way they fly
    let vv = b.xyz; let sp = length(vv); let d = vv / max(sp, 1e-4); let side = normalize(cross(d, a.xyz - F.eye.xyz) + vec3f(1e-5)); up = d; rt = side; size = vec2f(max(c.x * select(1., 0.55, kind == 2u), far * 0.0008), max(c.x, sp * select(0.022, 0.012, kind == 2u)));
    let hot = select(select(mix(vec3f(1., .30, .06), vec3f(1., .78, .42), life), mix(F.heat.rgb * 0.6, vec3f(1.), life * 0.5), c.w > 1.5), mix(F.fx[0].rgb, F.heat.rgb * 0.7, clamp(c.w - 1., 0., 1.)), kind == 2u); o.c = vec4f(hot * select(1.6 + 7. * life * life, 0.9 + 2.2 * life, kind == 2u) * smoothstep(0., 0.15, life) * smoothstep(0.4, 1.7, far), 0.);
  } else {
    let an = c.z * 40. + F.eye.w * (3. + 7. * c.z) * sign(c.z - 0.5); let ax = normalize(vec3f(sin(c.z * 91.), cos(c.z * 57.), sin(c.z * 23.) + 0.2)); let m = cos(an); let s = sin(an); let r1 = normalize(cross(ax, vec3f(0.3, 1., 0.2))); let u1 = cross(ax, r1); rt = r1 * m + u1 * s; up = ax; if (kind == 6u) { rt = mix(rt, F.right.xyz, 0.5); up = mix(up, F.up.xyz, 0.5); }
    let n = normalize(cross(rt, up)); let lit = abs(dot(n, F.sun.xyz)) * 0.8 + 0.2; let light = F.sunC.rgb * lit * 0.3 + F.ambUp.rgb * 1.2; var ext = vec3f(0.); for (var k = 0; k < 6; k++) { let lp = F.lp[k]; if (lp.w > 0.) { let d2 = dot(lp.xyz - a.xyz, lp.xyz - a.xyz); let mm = max(1. - d2 / (lp.w * lp.w), 0.); ext += F.lc[k].rgb * mm * mm / (0.8 + d2 * 0.25); } } ext /= 1. + luma(ext) * 0.22; size *= smoothstep(0.25, 1.5, far);
    if (kind == 4u) { let h = normalize(F.sun.xyz - normalize(a.xyz - F.eye.xyz)); let gl = pow(abs(dot(n, h)), 40.) * 14. + 0.25; o.c = vec4f((F.sunC.rgb * gl * 0.35 + F.ambUp.rgb * 0.7 + ext * (0.3 + gl)) * vec3f(.75, .95, 1.), 1.); size *= smoothstep(0., 0.2, life); }
    else if (kind == 3u) { size *= vec2f(1., 0.72) * smoothstep(0., 0.08, life); o.c = vec4f((light + ext) * mix(vec3f(.92, .42, .52), vec3f(1., .72, .76), c.z), 1.); }
    else { size *= smoothstep(0., 0.15, life); o.c = vec4f((light + ext) * vec3f(.34, .32, .31), 1.); }
  }
  o.pos = F.vp * vec4f(a.xyz + rt * q.x * size.x + up * q.y * size.y, 1.); return o;
}
@fragment fn sparkFS(i: SO) -> @location(0) vec4f {
  let kind = u32(i.k.x); if (kind == 1u || kind == 2u) { let x = abs(i.uv.x); let y = i.uv.y; let f = (1. - x) * smoothstep(-1., 0.7, y) * smoothstep(1., 0.85, y); return vec4f(i.c.rgb * f * f + vec3f(1.) * luma(i.c.rgb) * smoothstep(0.6, 1., f) * 0.6, 0.); }
  if (kind == 3u) { let p = i.uv; let r = length(p * vec2f(1., 1.15)) + 0.18 * max(p.y, 0.) * abs(p.x); if (r > 0.95 || (p.y > 0.62 && abs(p.x) < (p.y - 0.62) * 0.7)) { discard; } }
  else if (kind == 4u) { if (abs(i.uv.x) + max(i.uv.y, -i.uv.y * 0.6) > 0.9) { discard; } } else { if (max(abs(i.uv.x + i.uv.y * 0.3), abs(i.uv.y)) > 0.8) { discard; } } return i.c;
}
