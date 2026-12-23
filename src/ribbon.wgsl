// ---------- brush strokes, ribbons, needles of light and lightning ----------
//#include bind
//#include frame
struct Wind { c: vec4f, col: vec4f, ax: vec4f, k: vec4f, s: vec4f };  // centre + radius, colour + strength, axis + kind, time + width + turns + how many, cover + torn edge + dashes + white core
@group(1) @binding(0) var<storage, read> winds: array<Wind>;
@group(1) @binding(1) var gZ: texture_depth_2d;
const SEG = 40.;
fn rnd(a: f32, b: f32) -> vec3f { return fract(sin(vec3f(a * 12.99 + b * 78.2, a * 39.3 + b * 11.1, a * 73.2 + b * 52.2)) * 43758.5453); }
fn path(W: Wind, k: f32, u: f32) -> vec3f {
  let r = rnd(k, 1.); let r2 = rnd(k, 7.); let R = W.c.w; let T = W.k.x; let kind = u32(W.ax.w); let C = W.c.xyz; let A = normalize(W.ax.xyz); let ax = normalize(A * select(0.55, 1.35, kind == 7u) + (r * 2. - 1.)); let e1 = normalize(cross(ax, vec3f(0.31, 0.77, 0.55))); let e2 = cross(ax, e1);
  switch kind {
    case 0u {                                                          // thin threads winding in
      let q = 1. - u; let rad = R * (0.05 + 0.95 * pow(q, 1.35)) * (0.5 + 0.6 * r2.x); let an = r2.y * 6.283 + W.k.z * 6.283 * (0.35 + 0.9 * u * u) * (0.8 + 0.5 * r2.z) + T * 0.7; let w = n3(vec3f(k * 3.7, u * 2.3, T * 0.8)).xyz - 0.5; return C + (e1 * cos(an) + e2 * sin(an)) * rad + w * R * 0.30 * q + ax * sin(u * 5. + k) * rad * 0.16;
    }
    case 1u {                                                          // curls that burst out and fall back
      let len = R * (0.35 + 0.75 * r2.x); let d = normalize(r * 2. - 1.); let s = normalize(cross(d, ax)); let arc = sin(u * 3.1416); let w = n3(vec3f(k * 5.1, u * 3., T * 2.2)).xyz - 0.5; let w2 = n3(vec3f(k * 9.1, u * 8., T * 1.4)).xyz - 0.5; return C + d * len * arc * 0.9 + s * (u - 0.5) * len * 1.1 + (w * 0.5 + w2 * 0.28) * R * arc;
    }
    case 2u {                                                          // lightning: every third one is a side branch of the one before
      let twig = u32(k) % 3u == 2u; let m = select(k, k - 1., twig); let r0 = rnd(m, 1.); let tk = floor(T * 15. + r0.x * 3.); let d = normalize(rnd(m, tk) * 2. - 1. + vec3f(0.001)); let u0 = select(u, 0.38 + 0.3 * r.y, twig); let far = R * (0.6 + 0.7 * r0.z);
      let zz = vec2f(9., 23.); var o = d * far * (0.10 + 0.9 * u0); for (var q = 0; q < 2; q++) { let g = zz[q]; let i = floor(u0 * g); let j = rnd(m + i, tk + 3. + 7. * f32(q)) * 2. - 1.; let j2 = rnd(m + i + 1., tk + 3. + 7. * f32(q)) * 2. - 1.; o += mix(j, j2, fract(u0 * g)) * far * select(0.15, 0.045, q == 1) * smoothstep(0., 0.15, u0) * smoothstep(1.05, 0.75, u0); }
      if (twig) { let d3 = normalize(d + (rnd(k, tk + 5.) * 2. - 1.) * 0.9); let i = floor(u * 7.); let j = rnd(k + i, tk + 9.) * 2. - 1.; let j2 = rnd(k + i + 1., tk + 9.) * 2. - 1.; o += d3 * far * 0.42 * u + mix(j, j2, fract(u * 7.)) * far * 0.06 * smoothstep(0., 0.2, u); } return C + o;
    }
    case 5u {                                                          // long ellipses with the ball in one focus, as orbits have. The far end lies behind it
      let an = (k + r.x * 0.7) * 2.39996; let s0 = normalize(cross(A, vec3f(0.31, 0.94, 0.13))); let s1 = cross(A, s0); let t1 = normalize(A + (r2 - 0.5) * 0.75); var t2 = s0 * cos(an) + s1 * sin(an) * 0.62; t2 = normalize(t2 - t1 * dot(t2, t1));
      let ec = 0.42 + 0.30 * r.y; let a = R * (0.34 + 0.66 * r.z); let M = (u - 0.5) * 6.2832; let E = M + ec * sin(M) + 0.5 * ec * ec * sin(2. * M); return C + t1 * (a * (cos(E) - ec)) + t2 * (a * sqrt(1. - ec * ec) * sin(E)) + cross(t1, t2) * sin(E * 2. + k) * a * 0.05;
    }
    case 6u {                                                          // needles that point at the middle
      let tk = floor(T * 9. + r.x * 7.); let q = rnd(k, tk + 2.); let d = normalize(rnd(k, tk) * 2. - 1. + vec3f(0.001)); return C + d * R * mix(0.30 + 0.25 * q.x, 0.75 + 0.6 * q.y, u);
    }
    case 7u {                                                          // wide ribbons that sweep round and fall in
      let rad = R * (0.10 + 0.90 * pow(1. - u, 0.85)) * (0.62 + 0.50 * r2.x); let an = r2.y * 6.283 + W.k.z * 6.283 * (0.30 + 0.35 * r2.z) * u * (0.7 + 0.8 * u) + T * 0.35; return C + e1 * cos(an) * rad + e2 * sin(an) * rad * (0.55 + 0.45 * r.y) + ax * sin(u * 3. + k * 2.) * rad * 0.22;
    }
    case 8u {                                                          // strokes that fly out of a blast and bend over
      let z = rnd(k, 5. + W.k.z); let d = normalize(vec3f(z.x * 2. - 1., z.y * 1.5 - 0.42, z.z * 2. - 1.)); let s = normalize(cross(d, ax)); let len = R * (0.45 + 0.65 * r2.x); return C + d * len * u + s * len * u * u * (r2.y - 0.5) * 1.1 - vec3f(0., 1., 0.) * len * u * u * 0.12;
    }
    default { }
  }
  let d = (r * 2. - 1.); let off = normalize(cross(A, d) + vec3f(1e-4)) * R * (0.10 + 0.90 * r2.x);      // straight streaks along the axis, closing in on the ball
  return C + off * (0.35 + 0.75 * u) - W.ax.xyz * (u * (0.35 + 0.65 * r2.z) + r2.y * 0.25 * u);
}
struct RO { @builtin(position) pos: vec4f, @location(0) uv: vec2f, @location(1) @interpolate(flat) c: vec4f, @location(2) far: f32, @location(3) a: f32, @location(4) @interpolate(flat) s: vec4f, @location(5) @interpolate(flat) k: vec4f, @location(6) u: f32 };
@vertex fn vs(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> RO {
  var o: RO; o.pos = vec4f(2., 2., 2., 1.); let W = winds[ii / 40u]; let k = f32(ii % 40u); if (W.col.w <= 0. || k >= W.k.w) { return o; } let kind = u32(W.ax.w); let T = W.k.x; let s = f32(vi >> 1u) / SEG; let sd = f32(vi & 1u) * 2. - 1.; let r = rnd(k, 3.); var u = s; var a = 1.; var form = pow(max(sin(s * 3.1416), 0.), 0.8); var size = 0.45 + 0.9 * r.z;
  if (kind == 0u || kind == 7u || kind == 5u) {
    let h = fract(T * (0.55 + 0.5 * r.x) + r.y); let L = select(select(0.30, 0.42, kind == 7u), 0.30, kind == 5u) + 0.25 * r.z; let q = h * (1. + L) - L + s * L; u = clamp(q, 0., 1.); a = step(0., q) * step(q, 1.);
    if (kind == 0u) { a *= smoothstep(0., 0.1, h); } else { form = pow(s, 0.65) * pow(1. - s, 0.32) * 1.75; size = 0.22 + 1.25 * r.z * r.z; if (kind == 7u) { size *= mix(0.25, 1., pow(1. - u, 0.6)); } }
  } else if (kind == 1u) { let h = fract(T * (1.1 + r.x) + r.y); let q = h * 1.6 - 0.6 + s * 0.6; u = clamp(q, 0., 1.); a = step(0., q) * step(q, 1.); }
  else if (kind == 2u) { let twig = u32(k) % 3u == 2u; form = pow(1. - s, select(0.35, 0.8, twig)) * smoothstep(0., 0.04, s); size = select(1., 0.55, twig) * (0.5 + 0.8 * r.z); let r0 = rnd(select(k, k - 1., twig), 1.); let age = fract(T * 15. + r0.x * 3.); a = step(rnd(select(k, k - 1., twig), floor(T * 15. + r0.x * 3.) + 0.5).x, W.k.z) * (1. - 0.75 * age); }      // it flares up and dies within a fifteenth of a second
  else if (kind == 6u) { form = pow(s, 0.9) * pow(1. - s, 0.45) * 1.9; size = 0.3 + 1.1 * r.z * r.z; }
  else if (kind == 8u) { let q = clamp(T * (0.75 + 0.6 * r.x), 0., 2.); let e = 1. - exp(-q * 3.2); let b = 1. - exp(-max(q - 0.16, 0.) * 2.6); u = mix(b, e, s); form = pow(s, 0.7) * pow(1. - s, 0.30) * 1.7; size = 0.3 + 1.4 * r.z * r.z; }
  else if (kind == 3u) { form = pow(1. - s, 0.7) * smoothstep(0., 0.05, s); size = 0.3 + 1.2 * r.z * r.z; }
  if (kind == 5u || kind == 7u || kind == 8u) { size *= 0.45 + 1.1 * n3(vec3f(u * 4.5 + k * 3.7, k * 1.3, 5.)).x; }                                                    // the pressure of the brush
  let p = path(W, k, u); let p2 = path(W, k, u + 0.015); let tan = normalize(p2 - p + vec3f(1e-6)); let view = p - F.eye.xyz; let side = normalize(cross(tan, view) + vec3f(1e-6)); let far = length(view); let w = max(W.k.y * size * form, far * 0.0006 * step(0.02, form));
  o.pos = F.vp * vec4f(p + side * sd * w, 1.); o.uv = vec2f(sd, s); o.c = vec4f(W.col.rgb, W.col.w * (0.6 + 0.7 * r.y)); o.far = dot(view, F.fwd.xyz); let own = F.fx[2].x > 0.5; o.a = a * smoothstep(0.25, 0.9, far) * select(select(1., 1. - smoothstep(0.045, 0.11, w / max(far, 0.05)), W.c.w < 3.), 1. - smoothstep(0.009, 0.026, w / max(far, 0.05)), own);      // a stroke that passes right in front of the eye would only be a coloured wall
  o.s = W.s; o.k = vec4f(r.x + k * 0.37, f32(kind), T, w); o.u = u; return o;
}
@fragment fn fs(i: RO) -> @location(0) vec4f {
  let z = textureLoad(gZ, vec2i(i.pos.xy), 0); let soft = select(1., clamp((metres(z) - i.far + 0.05) * 6., 0., 1.), z > 0.) * i.a; let x = abs(i.uv.x); let sd = i.k.x;
  // the hairs of the brush pull the edge apart, most of all at both ends
  let hair = n3(vec3f(i.uv.x * 2.4 + sd * 31., i.uv.y * 2.6 + sd * 17., sd * 57.)).x * 0.6 + n3(vec3f(i.uv.x * 6.5 + sd * 13., i.uv.y * 4.5 + 3., sd * 91.)).y * 0.4; let ends = pow(abs(i.uv.y * 2. - 1.), 2.2);
  let cut = (1. - x) - hair * (0.22 + 1.05 * ends) * i.s.y; let aa = clamp(fwidth(cut), 0.004, 0.5); let holes = n3(vec3f(i.u * 21. + sd * 11., i.uv.x * 0.9 + sd, floor(F.eye.w * 9.) * 0.31)).z;
  if (i.s.x > 0.) {                                                     // painted: flat colour, hard edge, a light core
    let dry = n3(vec3f(i.uv.x * 3.4 + sd * 19., i.u * 2.2 + sd * 7., sd * 23.)).x * 0.65 + n3(vec3f(i.uv.x * 9. + sd * 5., i.u * 3.5 + sd * 3., sd * 41.)).y * 0.35; let line = i.s.z * 0.62; let m = smoothstep(-aa, aa, cut - 0.03) * smoothstep(line - 0.03, line + 0.03, holes + (1. - ends) * 0.10) * mix(1., smoothstep(0.37, 0.43, dry + (1. - ends) * 0.13), i.s.y) * soft; if (m < 0.003) { discard; } let core = smoothstep(-aa, aa, cut - mix(0.62, 0.24, i.s.w)) * mix(1., smoothstep(0.42, 0.48, dry + 0.06), 0.75 * i.s.y); let light = mix(i.c.rgb, mix(vec3f(1.), i.c.rgb, 0.10), i.s.w); let warm = select(light, light * vec3f(1.15, 0.13, 0.14), i.c.r > i.c.b * 3.);
    return vec4f(mix(i.c.rgb * i.c.w * 1.05, warm * (0.55 + i.c.w * 0.55), core) * m, m * i.s.x);
  }
  let e = (1. - x) * soft; let core = smoothstep(0.55, 0.95, e); return vec4f((i.c.rgb * e * e * 1.1 + mix(i.c.rgb, vec3f(1.), 0.55) * core * 1.5) * i.c.w * smoothstep(0., 0.2, i.uv.y) * smoothstep(1., 0.75, i.uv.y), 0.);
}
