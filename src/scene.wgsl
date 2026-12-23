// ---------- blocks: shape, paint and what is behind the windows ----------
//#include bind
@group(1) @binding(0) var<storage, read> vis: array<u32>;
@group(1) @binding(1) var messT: texture_2d<f32>;                    // what lies on the ground: dust, grit, soot
//#include frame
//#include common_draw
//#include stones

struct VO { @builtin(position) pos: vec4f, @location(0) w: vec3f, @location(1) l: vec3f, @location(2) @interpolate(flat) id: u32, @location(3) now: vec3f, @location(4) old: vec3f, @location(5) @interpolate(flat) torn: u32 };

// Moves the 8 corners: car parts get their slope, broken pieces become jagged shards.
fn corner(id: u32, vi: u32, e: vec3f, bits: u32, st: u32, torn: u32) -> vec3f {
  let c = vec3f(f32(vi & 1u), f32((vi >> 1u) & 1u), f32(vi >> 2u)) * 2. - 1.; var l = c * e; let mt = bits & 15u; let sh = (bits >> 8u) & 15u;
  if ((mt == M_CAR || mt == M_CARGLASS) && sh > 0u) {
    let top = c.y > 0.;
    if (sh == 1u && top) { l.y -= select(0., 0.12, c.x > 0.); l.z *= 0.93; } else if (sh == 2u && top) { l.y -= select(0.05, 0., c.x > 0.); l.z *= 0.93; }
    else if (sh == 3u) { if (top) { l.x -= select(-0.22, 0.42, c.x > 0.); } let side = sign(info[2u * id].z); l.z -= side * select(-0.03, 0.12, top); }
    else if (sh == 4u) { l.x += select(0.20, -0.32, top); l.z *= select(1.08, 0.86, top); } else if (sh == 5u) { l.x += select(-0.14, 0.18, top); l.z *= select(1.08, 0.86, top); }
    else if (sh == 6u) { l.x += select(0.2, -0.36, c.x > 0.); l.z *= 0.9; }
  }
  if (mt == M_CAR && torn != 0u) { let r = rand3(id + 3u, vi + 40u); l *= 1. - r * r * vec3f(0.30, 0.52, 0.30); let t = rand3(id, 71u) - 0.5; l.y += c.x * c.z * t.x * 0.5 * e.y; l.x += c.y * t.y * 0.22; }      // a car that was torn apart is crushed as well
  if ((st & F_BROKEN) != 0u && (st & 7u) != STATIC && mt != M_CAR && mt != M_TIRE && mt != M_LEAF && mt != M_LAMP && mt != M_SIGN) {
    let lv = (st >> 8u) & 3u; let r = rand3(id + 7u, vi + 40u); l *= 1. - r * r * select(select(0.30, 0.66, lv > 0u), 0.08, mt == M_METAL);
  }
  return l;
}
@vertex fn vs(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> VO {
  let id = vis[ii] & 0x1ffffu; let torn = vis[ii] >> 17u; let m4 = info[2u * id + 1u]; var l = corner(id, vi, m4.xyz, bitcast<u32>(m4.w), state[U_STATE + id], torn); if ((state[U_STATE + id] & 7u) != STATIC) { l *= opened(pose[2u * id].xyz, length(m4.xyz), id, length(vel[2u * id].xyz)); } var o: VO;
  let w = pose[2u * id].xyz + qrot(pose[2u * id + 1u], l); var b = was[2u * id].xyz + qrot(was[2u * id + 1u], l); if (was[2u * id + 1u].w == 0. && was[2u * id + 1u].y == 0.) { b = w; }
  o.pos = F.vp * vec4f(w, 1.); o.w = w; o.l = l; o.id = id; let n = F.uvp * vec4f(w, 1.); let k = F.pvp * vec4f(b, 1.); o.now = n.xyw; o.old = k.xyw; o.torn = torn; return o;
}
override CASCADE: u32 = 0u;
@vertex fn shadowVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> @builtin(position) vec4f {
  let id = vis[ii]; let m4 = info[2u * id + 1u]; let l = corner(id, vi, m4.xyz, bitcast<u32>(m4.w), state[U_STATE + id], 0u);
  let p = vec4f(pose[2u * id].xyz + qrot(pose[2u * id + 1u], l), 1.); if (CASCADE == 0u) { return F.sh0 * p; } return F.sh1 * p;
}

const PAL = array<vec3f, 16>(vec3f(.74, .70, .62), vec3f(.74, .58, .38), vec3f(.55, .24, .15), vec3f(.40, .13, .09), vec3f(.20, .28, .40), vec3f(.10, .32, .33), vec3f(.055, .06, .08), vec3f(.36, .38, .41),
  vec3f(.66, .42, .13), vec3f(.66, .36, .35), vec3f(.26, .30, .14), vec3f(.06, .09, .20), vec3f(.82, .84, .86), vec3f(.40, .62, .52), vec3f(.74, .24, .15), vec3f(.13, .15, .18));
// Which photo lies on a surface: 0 board-marked concrete, 1 smooth concrete, 2 broken concrete with gravel in it, 3 asphalt, 4 bricks, 5 paving, 6 earth and stones, 7 plaster
const WIDE = array<f32, 8>(2.0, 2.71, 2.0, 3.0, 1.0, 1.8, 1.3, 2.0);
const MEAN = array<vec3f, 8>(vec3f(.204, .193, .173), vec3f(.262, .234, .157), vec3f(.254, .232, .196), vec3f(.081, .080, .071), vec3f(.122, .074, .061), vec3f(.226, .187, .149), vec3f(.094, .071, .043), vec3f(.395, .355, .341));
struct Skin { c: vec3f, n: vec2f, r: f32 };                           // colour compared with the average, slope, roughness
fn skinAt(k: u32, uv: vec2f, gx: vec2f, gy: vec2f) -> Skin { let s = 1. / WIDE[k]; let b = textureSampleGrad(surfB, ani, uv * s, k, gx * s, gy * s).rgb; var o: Skin; o.c = textureSampleGrad(surfC, ani, uv * s, k, gx * s, gy * s).rgb / MEAN[k]; o.n = b.rg * 2. - 1.; o.r = b.b; return o; }
struct Mat { c: vec3f, r: f32, g: vec3f, gloss: f32 };              // colour, roughness, glow, how much it mirrors
// 1 on thin lines that repeat every `every` metres. Fades out before it would flicker.
fn lines(x: f32, every: f32, w: f32, fw: f32) -> f32 { let d = abs(fract(x / every + 0.5) - 0.5) * every; let f = max(fw, 1e-4); return (1. - smoothstep(w, w + f * 1.3, d)) * clamp(2. - 3. * f / every, 0., 1.); }

fn paint(look: u32, u: f32, v: f32, seed: f32, fu: f32, fv: f32) -> Mat {
  var m: Mat; m.g = vec3f(0.); m.r = 0.85; m.gloss = 0.; var c = PAL[look & 15u]; let pat = (look >> 4u) & 15u; let blot = n3(vec3f(u * 0.7, v * 0.7, seed)); let far = max(fu, fv);
  if (pat == 1u) { c *= 1.12;                                  // bricks: the photo draws them
  } else if (pat == 2u) {                                      // small tiles
    let id = hash1(floor(vec2f(u / 0.3, v / 0.15)) + seed); let near = clamp(2. - far * 14., 0., 1.); c *= 1. + (id - 0.5) * 0.22 * near;
    c *= 1. - 0.45 * max(lines(u, 0.3, 0.006, fu), lines(v, 0.15, 0.006, fv)); m.r = 0.38;
  } else if (pat == 3u) {                                      // cast concrete with joints and bolt holes
    let q = abs(fract(vec2f(u / 1., v / 1.6)) - vec2f(0.5)) * vec2f(1., 1.6); c *= 1. - 0.4 * max(lines(u, 2., 0.012, fu), lines(v, 3.2, 0.012, fv)); c *= 1. - 0.45 * (1. - smoothstep(0.02, 0.028 + far, length(q - vec2f(0.25, 0.4))));
    c *= 0.86 + 0.3 * blot.y;
  } else { c *= 1. - 0.25 * lines(v, 3.2, 0.015, fv); }
  let run = n3(vec3f(u * 2.7, v * 0.22, seed + 4.)); let sill = fract((v - 0.9) / 3.2);                        // rain marks under the windows
  c *= 1. - 0.30 * smoothstep(0.5, 0.85, run.x) * smoothstep(0.55, 1., sill); c *= 0.90 + 0.2 * blot.x; c *= mix(0.62, 1., smoothstep(0., 0.9, v + blot.z * 0.5));
  m.c = c; return m;
}
fn concrete(R: vec3f, seed: f32) -> vec3f { let a = n3(R * 1.9 + seed); let b = n3(R * 9.3); let s = n3(R * 31.).z; return vec3f(.33, .32, .32) * (0.72 + 0.4 * a.x + 0.22 * b.y) * mix(1., 0.62, smoothstep(0.70, 0.78, s)); }

// A room behind a window. p: where the ray enters (x along the wall, y up, z into the house), d: its direction, all in metres.
fn room(p0: vec3f, d0: vec3f, wide: f32, high: f32, deep: f32, cell: vec2f, seed: f32, lit: f32) -> vec3f {
  let h = hash2(cell + seed * 1.7); let h2 = hash2(cell * 3.1 + seed + 9.); let on = step(h.x, lit); let d = select(d0, vec3f(1e-4), abs(d0) < vec3f(1e-4));
  let t = (select(vec3f(0.), vec3f(wide, high, deep), d > vec3f(0.)) - p0) / d; let k = min(t.x, min(t.y, t.z)); let q = p0 + d * k;
  let tint = mix(vec3f(1., .62, .30), mix(vec3f(1., .84, .62), vec3f(.62, .82, 1.), step(0.8, h2.x)), step(0.35, h2.y)); var c = mix(vec3f(.62, .55, .48), PAL[u32(h.y * 15.9)], 0.45);
  if (k == t.y) { c = select(vec3f(.32, .22, .15), vec3f(.75), d.y > 0.); }
  else if (k == t.z) {                                         // back wall: shelves, a door, a picture
    let s = vec2f(q.x / wide, q.y / high); if (h2.x < 0.5 && s.y < 0.72 && fract(q.y / 0.45) > 0.12 && abs(s.x - 0.35) < 0.24) { c *= 0.35 + 0.9 * hash1(floor(vec2f(q.x * 9., q.y / 0.45)) + cell); }
    if (h2.y < 0.6 && abs(q.x - wide * 0.78) < 0.42 && q.y < 2.1) { c *= 0.45; } if (abs(s.x - 0.35) < 0.14 && abs(s.y - 0.55) < 0.13 && h2.x > 0.5) { c = PAL[u32(h2.x * 15.9)] * 1.3; }
  }
  let bulb = vec3f(wide * 0.5, high - 0.25, deep * 0.45); let far = distance(q, bulb); var g = c * tint * (on * (0.35 + 3.1 / (1. + far * far * 0.55)) + 0.035);
  if (k == t.y && d.y > 0.) { g += tint * on * 5. * smoothstep(0.42, 0.34, max(abs(q.x - bulb.x) * 0.55, abs(q.z - bulb.z))); }
  let side = p0.x / wide + (d.x / max(d.z, 0.1)) * 0.12 / wide; let cur = 0.08 + 0.34 * h2.x * step(0.25, h.y);                                       // curtains
  if (side < cur || side > 1. - cur * 0.8) { let fold = 0.6 + 0.4 * sin(side * wide * 42.); g = mix(vec3f(.72, .62, .52), PAL[u32(h2.y * 15.9)], 0.5) * fold * (0.05 + on * 0.62) * mix(vec3f(1.), tint, 0.6); }
  return g;
}

// Fallen petals on the ground near the trees.
fn petals(R: vec3f, fw: f32) -> f32 {
  let near = max(1. - abs(abs(R.x) - 10.6) / 3.2, max(1. - max(abs(R.x + 27.) - 13., 0.) / 4. - max(abs(R.z - 25.) - 13., 0.) / 4., (1. - abs(abs(R.z) - 8.6) / 2.6) * step(30., abs(R.x)))); if (near <= 0. || fw > 0.12) { return 0.; }
  var o = 0.; for (var k = 0; k < 2; k++) { let q = R.xz * (5. + f32(k) * 3.1) + f32(k) * 7.7; let c = floor(q); let h = hash2(c + f32(k) * 31.); let a = h.x * 6.28; let d = fract(q) - 0.5 - (h - 0.5) * 0.5; let e = vec2f(d.x * cos(a) + d.y * sin(a), (d.y * cos(a) - d.x * sin(a)) * 1.8); o = max(o, step(hash1(c + 5.), near * near * 0.5) * (1. - smoothstep(0.17, 0.2 + fw * 5., length(e)))); } return o * clamp(1.6 - fw * 16., 0., 1.);
}
// Fallen petals are gone where a blast has passed.
fn swept(w: vec3f) -> f32 { if (F.sunC.w < 0.5) { return 1.; } let M = textureSampleLevel(messT, lin, (w.xz + 80.) / 160., 0.); return 1. - smoothstep(0.02, 0.16, M.x + M.y); }
struct GO { @location(0) a: vec4f, @location(1) n: vec4f, @location(2) g: vec4f, @location(3) v: vec2f };
fn motion(now: vec3f, old: vec3f) -> vec2f { let d = now.xy / now.z - old.xy / old.z; return d * vec2f(0.5, -0.5); }

// Burn marks: black in the middle, torn at the rim, and the cracks stay hot for a while.
struct Burn { b: f32, n: f32, g: vec3f };
fn burnt(w: vec3f) -> Burn {
  var o: Burn; for (var k = 0u; k < 8u; k++) {
    let s = F.scar[k]; let r = s.w % 1000.; if (r <= 0.) { break; } let kind = u32(s.w / 1000.); let v = w - s.xyz; let d = length(v) / r; if (d > 1.6) { continue; } let nz = n3(w * 0.55 + 3.).x * 0.5 + n3(w * 1.9).y * 0.3 + n3(w * 6.3).z * 0.2; let rays = n3(normalize(v + vec3f(1e-3)) * 5.5 + s.xyz).x;
    let b = smoothstep(1.16, 0.60, d + (nz - 0.5) * 0.85 + (rays - 0.5) * 0.45); if (b <= 0.) { continue; } if (kind != 1u) { o.b = max(o.b, b); o.n = nz; }
    let age = max(F.eye.w - F.scat[k / 4u][k % 4u], 0.); let hot = exp(-age * select(0.30, 0.17, kind == 1u)); if (hot > 0.01) { let c1 = 1. - abs(n3(w * 1.5 + 9.).x * 2. - 1.); let c2 = 1. - abs(n3(w * 4.1 + 2.).y * 2. - 1.); let vein = select(pow(c1, 9.) + 0.55 * pow(c2, 12.), 0., kind == 1u); let x = hot * (vein * 1.7 * smoothstep(1., 0.35, d) + exp(-d * d * 9.) * 0.55 * hot) * (0.75 + 0.35 * sin(F.eye.w * 5. + nz * 40.)); if (kind == 1u) { let T = F.eye.w; let j = (n3(w * 5.2 + vec3f(T * 2.3, 0., 0.)).xyz - 0.5) * 0.34; let p1 = w * 0.62 + j + vec3f(0., T * 0.22, floor(T * 9.) * 0.013); let c3 = abs(n3(p1 + 4.).z * 2. - 1.); let c4 = abs(n3(p1 * 2.7 + 8.).w * 2. - 1.); let on = smoothstep(0.38, 0.60, n3(vec3f(w * 0.35 + vec3f(0., T * 0.8, 0.))).x) * (0.45 + 0.75 * step(0.4, n3(vec3f(w.xz * 0.25, floor(T * 16.) * 0.37)).y)); let arc = exp(-c3 * 52.) + 0.5 * exp(-c4 * 44.); let halo = exp(-c3 * 14.) + 0.35 * exp(-c4 * 17.); o.g += (vec3f(3.4, 7.4, 10.4) * arc + vec3f(.018, .28, 1.05) * halo) * b * hot * on; } else { o.g += select(vec3f(4.2, .034, .028), vec3f(2.2, .30, 4.6), kind == 2u) * x; } }
  } return o;
}
@fragment fn fs(i: VO) -> GO {
  let id = i.id; let r4 = info[2u * id]; let m4 = info[2u * id + 1u]; let bits = bitcast<u32>(m4.w); let mt = bits & 15u; let lk = (bits >> 4u) & 0x7ffffu; let pat = (lk >> 4u) & 15u; let extra = lk >> 8u;
  let st = state[U_STATE + id]; let q = pose[2u * id + 1u]; let e = m4.xyz; let seed = r4.w; let R = r4.xyz + i.l; let fw = max(fwidth(R), vec3f(1e-4));
  var dn = normalize(cross(dpdy(i.w), dpdx(i.w))); let toEye = normalize(F.eye.xyz - i.w); if (dot(dn, toEye) < 0.) { dn = -dn; }
  let a = abs(i.l) / e; var ln = vec3f(0., 0., sign(i.l.z)); var ax = 2u; if (a.x > a.y && a.x > a.z) { ln = vec3f(sign(i.l.x), 0., 0.); ax = 0u; } else if (a.y > a.z) { ln = vec3f(0., sign(i.l.y), 0.); ax = 1u; }
  let loose = (st & 7u) != STATIC; let shard = loose && ((st >> 8u) & 3u) > 0u; let bent = loose || mt == M_CAR || mt == M_CARGLASS;
  var n = qrot(q, ln); if (bent) { n = dn; let t = qrot(qconj(q), dn); let s = abs(t); if (s.x > s.y && s.x > s.z) { ax = 0u; } else if (s.y > s.z) { ax = 1u; } else { ax = 2u; } ln = t; }
  let lv = qrot(qconj(q), toEye); let side = ax == 0u; let u = select(R.x, R.z, side); let v = R.y; let fu = select(fw.x, fw.z, side); let fv = fw.y;
  let thin = select(select(2u, 1u, e.y <= e.z), 0u, e.x <= e.y && e.x <= e.z);
  var m: Mat; m.c = vec3f(.5); m.r = 0.85; m.g = vec3f(0.); m.gloss = 0.; var soft = 0.; var sk1 = 99u; var sa = 1.; var sb = 1.; let torn = loose || ((i.torn >> (ax * 2u + select(0u, 1u, ln[ax] > 0.))) & 1u) != 0u; let cutFace = (ax != thin && loose) || (!loose && torn); let gx = dpdx(R); let gy = dpdy(R);      // sk1: which photo, sa: how much of its colour, sb: how deep its bumps
  switch mt {
    case M_PANEL { m = paint(lk, u, v, seed, fu, fv); sk1 = select(select(select(7u, 0u, pat == 3u), 7u, pat == 2u), 4u, pat == 1u); if (pat == 2u) { sa = 0.5; sb = 0.35; } if (cutFace || (shard && a[ax] < 0.985)) { m.c = vec3f(.30, .29, .28); m.r = 0.9; sk1 = 2u; sa = 1.; sb = 1.4; } }
    case M_CONCRETE {
      if (pat == 0u) { m.c = vec3f(.34, .33, .32); sk1 = 0u; sb = 1.2; }
      else if (pat == 3u) { m.c = PAL[lk & 15u] * (0.82 + 0.3 * n3(R * 2.).x) * (1. - 0.2 * lines(v, 0.6, 0.01, fv)); m.r = 0.6; sk1 = 1u; }
      else if (ax == 1u && ln.y > 0.) {
        if (pat == 2u) { sk1 = 2u; sa = 0.8; m.c = vec3f(.17, .17, .18) * (0.75 + 0.5 * n3(R * 3.).x) * (1. - 0.3 * max(lines(R.x, 2., 0.02, fw.x), lines(R.z, 2., 0.02, fw.z))); }
        else { let w = hash1(vec2f(f32(extra), seed)); if (w < 0.5) { let b = floor(R.x / 0.14); m.c = vec3f(.36, .20, .11) * (0.75 + 0.5 * hash1(vec2f(b, floor(R.z / 1.4 + b * 0.37)))); m.r = 0.45; } else { m.c = mix(vec3f(.24, .25, .29), PAL[u32(w * 15.9)], 0.3) * (0.9 + 0.2 * n3(R * 30.).x); } }
      } else if (ax == 1u) { sk1 = 1u; sa = 0.7; m.c = vec3f(.58, .57, .54) * (1. - 0.3 * max(lines(R.x, 0.6, 0.01, fw.x), lines(R.z, 0.6, 0.01, fw.z))); }
      else { sk1 = 1u; m.c = PAL[lk & 15u] * (0.82 + 0.28 * n3(vec3f(u * 1.3, v * 4., seed)).x); }
      if ((shard && a[ax] < 0.985) || (cutFace && pat != 0u)) { m.c = vec3f(.31, .30, .29); m.r = 0.92; sk1 = 2u; sa = 1.; sb = 1.5; }
    }
    case M_GLASS, M_CARGLASS {
      if (mt == M_CARGLASS || loose || ax != thin) {
        let f = pow(1. - max(dot(n, toEye), 0.), 3.); m.c = vec3f(.05, .09, .11); m.r = 0.05; m.gloss = 0.6; m.g = envOf(reflect(-toEye, n)) * (0.18 + 0.8 * f); if (loose) { m.c = vec3f(.035, .055, .060); m.g = envOf(reflect(-toEye, n)) * (0.30 + 0.9 * f) + vec3f(.006, .013, .014); m.gloss = 1.; m.r = 0.06; }
      } else {
        let edge = min(select(e.x, e.z, side) - abs(select(i.l.x, i.l.z, side)), e.y - abs(i.l.y)); let half2 = abs(select(i.l.x, i.l.z, side)); let bar = edge < 0.05 || (pat == 0u && half2 < 0.025);
        if (bar) { m.c = select(vec3f(.62, .62, .60), vec3f(.05, .055, .07), pat != 0u); m.r = 0.5; }
        else {
          let inw = -ln; let right = cross(ln, vec3f(0., 1., 0.)); let wide = select(4., 6., pat == 2u); let U2 = dot(R, abs(right)); let cu = floor(U2 / wide); let fl = floor(R.y / 3.2); let flip = right.x + right.z < 0.;
          var px = U2 - cu * wide; var dx = -dot(lv, abs(right)); if (flip) { px = wide - px; dx = -dx; }
          let lit = select(select(0.42, 0.55, pat == 1u), 0.93, pat == 2u) + F.heat.w * 0.15; let g = room(vec3f(px, R.y - fl * 3.2, 0.), vec3f(dx, -lv.y, max(dot(lv, ln), 0.02)), wide, 3.0, select(4.5, 7., pat == 2u), vec2f(cu + f32(ax) * 31., fl), seed, lit);
          let f = 0.06 + 0.94 * pow(1. - max(dot(n, toEye), 0.), 4.); let wob = (n3(vec3f(R.xy * 0.35 + R.z * 0.35, seed)).xyz - 0.5) * 0.035; let sk = envOf(reflect(-toEye, normalize(n + wob)));
          let glare = smoothstep(0.44, 0.5, fract((U2 * 0.6 + R.y) * 0.21 + hash1(vec2f(cu, fl)))) * smoothstep(0.62, 0.56, fract((U2 * 0.6 + R.y) * 0.21 + hash1(vec2f(cu, fl))));
          m.c = vec3f(.02); m.r = 0.06; m.g = g * (1. - f) * 0.62 + sk * (f + 0.05 + 0.10 * glare); m.gloss = 0.;
        }
      }
    }
    case M_METAL {
      m.c = PAL[lk & 15u] * (0.85 + 0.25 * n3(R * 4.).x); m.r = 0.42; m.gloss = 0.15;
      if (pat == 1u) { if (abs(fract(u / 0.12) - 0.5) > 0.24 && a.y < 0.88) { m.c *= 0.35; } }
      if (pat == 2u) { m.c *= 1. - 0.5 * lines(v, 0.07, 0.012, fv); m.r = 0.6; }
    }
    case M_ASPHALT {
      let g = 0.5; let big = n3(vec3f(R.x * 0.32, 0., R.z * 0.32)); m.c = vec3f(.050, .052, .060) * (0.80 + 0.45 * big.y); m.r = 0.86; sk1 = 3u; if (shard || ax != 1u) { m.c = vec3f(.085, .083, .082); sk1 = 2u; sb = 1.4; }
      if (ax == 1u && ln.y > 0. && !shard) {
        let ax2 = abs(R.x); let az = abs(R.z); var w = 0.; let wear = smoothstep(0.16, 0.42, n3(vec3f(R.x * 2.2, 1., R.z * 2.2)).y * 0.55 + n3(R * 13.).x * 0.45) * (0.72 + 0.28 * g);
        if (az > 6.6 && az < 9.6 && ax2 < 7.4) { w = step(0.5, fract(R.x / 1.1 + 0.25)); } if (ax2 > 8.6 && ax2 < 11.6 && az < 5.5) { w = step(0.5, fract(R.z / 1.1 + 0.25)); }
        if (az > 11.) { w = max(w, step(abs(ax2 - 0.16), 0.07)); w = max(w, step(abs(ax2 - 3.9), 0.06) * step(0.45, fract(R.z / 5.))); if (az < 11.6 && R.x * R.z > 0.) { w = 1.; } }
        if (ax2 > 13.) { w = max(w, step(az, 0.07) * step(0.4, fract(R.x / 4.))); }
        m.c = mix(m.c, vec3f(.56, .56, .53), w * wear); let wet = smoothstep(0.47, 0.62, big.x * 0.8 + n3(vec3f(R.x, 0., R.z)).z * 0.22); m.gloss = 1.; m.r = mix(0.46, 0.045, wet); m.c *= mix(1., 0.50, wet); sa = mix(1., 0.6, wet); sb = mix(1., 0.10, wet);
        let pt = petals(R, max(fw.x, fw.z)) * swept(i.w); if (pt > 0.) { m.c = mix(m.c, vec3f(.95, .55, .62), pt); m.r = mix(m.r, 0.8, pt); sb *= 1. - pt; sa *= 1. - pt; if (pt > 0.5) { m.gloss = 0.; } }
      }
    }
    case M_PAVING {
      m.c = vec3f(.27, .26, .26) * (0.85 + 0.3 * n3(R * 0.8).x); sk1 = select(5u, 2u, shard || ax != 1u); sb = 1.2;
      if (abs(abs(R.x) - 9.5) < 0.2 && abs(R.z) > 11. && R.y > 0.) { m.c = vec3f(.62, .45, .08) * (0.8 + 0.3 * n3(R * 6.).x); } let wet = smoothstep(0.55, 0.75, n3(vec3f(R.x * 0.45, 2., R.z * 0.45)).x); if (sk1 == 5u) { m.gloss = 1.; } m.r = mix(0.60, 0.16, wet); sb *= mix(1., 0.45, wet); m.c *= mix(1., 0.72, wet);
      if (ln.y > 0.5 && !shard) { let pt = petals(R, max(fw.x, fw.z)) * swept(i.w); if (pt > 0.) { m.c = mix(m.c, vec3f(.95, .55, .62), pt); m.r = mix(m.r, 0.8, pt); sa *= 1. - pt; sb *= 1. - pt; } }
    }
    case M_SIGN {
      let s0 = signs[3u * extra]; let s1 = signs[3u * extra + 1u]; let s2 = signs[3u * extra + 2u]; m.c = vec3f(.04, .045, .06); m.r = 0.5;
      if (ax == thin) {
        let right = cross(ln, vec3f(0., 1., 0.)); let dir = -(right.x + right.z); let al = dot(R, abs(right)); let uv = vec2f((al - s0.x) * sign(dir) / s0.z + 0.5, 1. - (R.y - s0.y) / s0.w);
        let t = textureSampleLevel(atlasT, lin, s1.xy + clamp(uv, vec2f(0.002), vec2f(0.998)) * s1.zw, clamp(log2(max(fu, fv) / s0.w * s1.w * 2048.) - 0.3, 0., 5.)).rgb;
        let on = select(1., step(0.5, n3(vec3f(F.eye.w * 9., f32(id), 0.)).x) * 0.45 * smoothstep(1., 16., distance(i.w, F.eye.xyz)), loose); m.c = mix(m.c, s2.rgb * 0.35, 0.5); m.g = (s2.rgb * (t.g * 1.5 + t.b * 2.4 + 0.06) + mix(s2.rgb, vec3f(1.), 0.72) * t.r * 4.2) * on;
      }
    }
    case M_WOOD {
      if (pat == 2u) { m.c = vec3f(.13, .085, .06) * (0.6 + 0.8 * n3(vec3f(R.x * 14., R.y * 2.4, R.z * 14.)).x); } else if (pat == 3u) { m.c = vec3f(.05, .05, .06); }
      else { let g = n3(vec3f(R.x * 3., R.y * 22., R.z * 3.)); m.c = mix(vec3f(.40, .24, .13), PAL[lk & 15u], 0.35) * (0.7 + 0.55 * g.x); if (pat == 1u) { m.c *= 1. - 0.5 * lines(u, 0.16, 0.008, fu); } m.r = 0.6; if (loose) { m.c = mix(vec3f(luma(m.c)), m.c, 0.55) * 0.62; } }
    }
    case M_SOIL {
      let g = n3(R * 6.); m.c = vec3f(.13, .085, .055) * (0.55 + 0.7 * g.x + 0.3 * n3(R * 23.).y); if (pat == 1u && ln.y > 0.5 && !shard) { m.c = mix(vec3f(.07, .15, .05), vec3f(.20, .30, .09), n3(R * 9.).x) * (0.7 + 0.5 * n3(R * 1.2).y); soft = 1.; }
      else { m.c = vec3f(.125, .088, .058) * (0.70 + 0.6 * n3(R * 0.9).x); m.r = 0.85; sk1 = 6u; sb = 1.5; }
    }
    case M_CAR { m.c = PAL[lk & 15u]; m.r = 0.18; m.gloss = 0.45; m.g = envOf(reflect(-toEye, n)) * (0.06 + 0.5 * pow(1. - max(dot(n, toEye), 0.), 4.)); }
    case M_LAMP {
      let ok = select(1., step(0.55, n3(vec3f(F.eye.w * 11., f32(id), 0.)).x) * 0.30 * smoothstep(1., 16., distance(i.w, F.eye.xyz)), loose); m.c = vec3f(.6); m.r = 0.3;
      if (pat == 0u) { m.g = select(vec3f(.1), vec3f(1., .80, .52) * 9., ln.y < -0.3) * ok; } else if (pat == 1u) { m.g = select(vec3f(3.6, .12, .08), vec3f(4.2, 4., 3.4), extra == 1u) * ok; }
      else if (pat == 2u) { let k = n3(R * 3. + vec3f(0., -F.eye.w * 0.4, 0.)).x; m.g = mix(vec3f(.15, 1.5, .9), vec3f(1.6, 2.6, 1.9), smoothstep(0.45, 0.7, k)) * 1.6 * ok; }
      else { m.c = vec3f(.7, .72, .75); if (ln.z > 0.5) { let c = floor(vec2f(i.l.x / 0.16, i.l.y / 0.26)); let f = fract(vec2f(i.l.x / 0.16, i.l.y / 0.26)) - 0.5; m.g = vec3f(1.4, 1.5, 1.6) * ok; if (abs(f.x) < 0.3 && f.y < 0.34 && f.y > -0.42) { m.g = PAL[u32(hash1(c + 3.) * 15.9)] * 1.7 * ok; } } }
    }
    case M_ROOM { m.c = PAL[lk & 15u] * 0.9; sk1 = 7u; sa = 0.6; if (ax != thin) { m.c = vec3f(.45, .44, .42); sk1 = 2u; } }
    default { m.c = vec3f(.25, .24, .23); sk1 = 2u; }
  }
  // the edges of what was torn loose are chipped down to the raw concrete
  if ((loose || i.torn != 0u) && !shard && (mt <= M_PANEL || mt == M_ASPHALT || mt == M_PAVING || mt == M_ROOM)) {
    let b = e - abs(i.l); let d1 = select(b.x, b.y, ax == 0u); let d2 = select(b.z, b.y, ax == 2u); let ed = min(d1, d2); if (ed < 0.16) {
      let nz = n3(R * 6.1).x * 0.55 + n3(R * 17.).y * 0.45; let deep = 0.012 + 0.17 * max(nz - 0.36, 0.); let k = 1. - smoothstep(deep * 0.7, deep, ed); if (k > 0.) { var s = vec3f(0.); let sg = sign(i.l); if (d1 < d2) { if (ax == 0u) { s.y = sg.y; } else { s.x = sg.x; } } else { if (ax == 2u) { s.y = sg.y; } else { s.z = sg.z; } } n = normalize(n + qrot(q, s) * k * (0.45 + 0.8 * nz)); m.c = mix(m.c, vec3f(.33, .32, .30), k); m.r = mix(m.r, 0.93, k); m.gloss *= 1. - k; if (k > 0.5) { sk1 = 2u; sa = 1.; sb = 1.6; } }
    }
  }
  if (loose && (mt <= M_PANEL || mt == M_PAVING || mt == M_ROOM || mt == M_WOOD || mt == M_METAL)) { let g1 = n3(R * 1.7 + seed); let g2 = n3(R * 8.3 + seed); let dirt = smoothstep(0.36, 0.78, g1.x * 0.62 + g2.y * 0.38); m.c = mix(m.c * (0.80 + 0.3 * g1.y), vec3f(.20, .19, .178), dirt * 0.62); m.r = mix(m.r, 0.93, dirt); m.gloss *= 1. - dirt; }
  if (mt == M_CAR && (loose || i.torn != 0u)) {                  // dents, scratches down to the metal, dirt
    let d = n3(R * 2.6 + seed); let f = n3(R * 7.3 + seed).xyz - 0.5; n = normalize(n + (d.xyz - 0.5) * 0.62 + f * 0.30); let s = smoothstep(0.66, 0.70, n3(vec3f(R.x * 1.7 + R.z * 1.3, R.y * 38., (R.z - R.x) * 1.1) + seed).x) * smoothstep(0.42, 0.62, d.w); m.c = mix(m.c, vec3f(.34, .34, .35), s * 0.85); m.r = mix(m.r, 0.42, s);
    let dirt = smoothstep(0.40, 0.80, n3(R * 1.4 + 3.).y * 0.6 + n3(R * 9.).x * 0.4); m.c = mix(m.c * 0.86, vec3f(.10, .095, .09), dirt * 0.72); m.r = mix(m.r, 0.85, dirt); m.gloss *= 1. - dirt * 0.8; m.g = envOf(reflect(-toEye, n)) * (0.05 + 0.5 * pow(1. - max(dot(n, toEye), 0.), 4.)) * (1. - dirt);
  }
  if (sk1 < 99u) {                                               // the photo: its colour, its bumps, its roughness
    var uv = vec2f(u, v); var g1 = vec2f(select(gx.x, gx.z, side), gx.y); var g2 = vec2f(select(gy.x, gy.z, side), gy.y); var t1 = select(vec3f(1., 0., 0.), vec3f(0., 0., 1.), side); var t2 = vec3f(0., 1., 0.); if (ax == 1u) { uv = R.xz; g1 = gx.xz; g2 = gy.xz; t1 = vec3f(1., 0., 0.); t2 = vec3f(0., 0., 1.); }
    if (sk1 != 4u && sk1 != 3u && sk1 != 5u) { uv += hash2(vec2f(seed, f32(ax) + 3.)) * 7.; } var S = skinAt(sk1, uv, g1, g2);
    if (sk1 == 3u) { let o = skinAt(3u, vec2f(uv.y, -uv.x) * 0.71 + 4.3, vec2f(g1.y, -g1.x) * 0.71, vec2f(g2.y, -g2.x) * 0.71); let k = smoothstep(0.42, 0.58, n3(vec3f(uv * 0.23, 7.)).y); S.c = mix(S.c, o.c, k); S.n = mix(S.n, vec2f(-o.n.y, o.n.x), k); S.r = mix(S.r, o.r, k); }      // two different patches, so that the street never repeats
    m.c *= mix(vec3f(1.), S.c, sa); m.r = clamp(m.r + (S.r - 0.74) * 0.55 * sa, 0.04, 1.); let bump = qrot(q, t1) * S.n.x + qrot(q, t2) * S.n.y; n = normalize(n + bump * sb * 0.95);
  }
  // dust, grit and soot from the map of the streets, on everything that faces up near the ground
  if (F.sunC.w > 0.5 && n.y > 0.15 && i.w.y < 1.5 && mt != M_GLASS) {
    let M = textureSampleLevel(messT, lin, (i.w.xz + 80.) / 160., 0.); if (M.x + M.y + M.z > 0.012) {
      let nz = n3(vec3f(i.w.xz * 1.3, 5.)).x * 0.45 + n3(vec3f(i.w.xz * 5.7, 9.)).y * 0.33 + n3(vec3f(i.w.xz * 21., 2.)).z * 0.22; let up = smoothstep(0.15, 0.7, n.y); let low = smoothstep(1.5, 0.7, i.w.y); let wet = F.hero.w;
      let film = smoothstep(0.18, 0.85, M.x * 1.15 + (nz - 0.5) * 1.1) * up * low; let dc = mix(vec3f(.255, .240, .222), vec3f(.105, .100, .095), wet) * (0.55 + 0.9 * nz); m.c = mix(m.c, dc, film * 0.80); m.r = mix(m.r, mix(0.94, 0.50, wet), film);
      let grit = smoothstep(0.22, 0.62, M.y * 1.25 + (nz - 0.5) * 1.5) * up * low * select(1., 0.35, loose); if (grit > 0.01) { let S = skinAt(2u, i.w.xz * 1.9, gx.xz * 1.9, gy.xz * 1.9); m.c = mix(m.c, mix(vec3f(.265, .252, .238), vec3f(.14, .132, .124), wet) * S.c, grit * 0.92); m.r = mix(m.r, mix(0.9, 0.42, wet), grit); n = normalize(n + vec3f(S.n.x, 0., S.n.y) * 1.9 * grit); }
      let soot = smoothstep(0.12, 0.85, M.z * 1.2 + (nz - 0.5) * 0.7) * up; m.c *= 1. - 0.86 * soot; m.r = mix(m.r, 0.92, soot * 0.8); if (max(max(film, grit), soot) > 0.55) { m.gloss = 0.; }
    }
  }
  let B = burnt(i.w); if (B.b > 0.) { m.c = mix(m.c, vec3f(.012, .010, .010) * (0.6 + B.n), B.b * 0.94) * (1. - 0.9 * clamp(luma(B.g) * 3., 0., 1.)); m.r = mix(m.r, 0.93, B.b); m.g = m.g * (1. - 0.8 * B.b) + B.g; if (B.b > 0.4) { m.gloss = 0.; } }
  let heat = max(vel[2u * id].w, 0.); if (heat > 0.004) { var heat2 = heat; let k = n3(R * 4. + vec3f(0., F.eye.w, 0.)).x; let cut = F.px[29]; if (cut.w > 0. && F.heat.w < 9.) { let rel = i.w - F.px[28].xyz; let al = clamp(dot(rel, cut.xyz), 0., cut.w); let gap = length(rel - cut.xyz * al) - select(0.3 + (5.2 - 0.3) * (1. - pow(1. - clamp(al / 34., 0., 1.), 3.)), F.px[28].w, cut.w < 0.1); if (gap < 2.6 && gap > -1.5) { let g0 = max(gap, 0.); let rim = exp(-g0 * 9.) * (0.30 + 1.3 * k) + exp(-g0 * 2.2) * 0.30 * smoothstep(0.45, 0.8, k); m.g += mix(vec3f(.34, .05, 1.), vec3f(1., .50, 1.), clamp(heat * rim, 0., 1.)) * pow(heat, 1.5) * rim * 3.6; heat2 = 0.; } }
    let hc = F.heat.rgb; let v1 = abs(n3(R * 2.7 + seed).x * 2. - 1.); let v2 = abs(n3(R * 7.1 + seed).y * 2. - 1.); let v = (exp(-v1 * (20. - 14. * heat2)) + 0.45 * exp(-v2 * (22. - 13. * heat2))) * (0.55 + 0.75 * k); m.c *= 1. - 0.6 * clamp(heat2 * 1.5, 0., 1.) * step(hc.b, hc.r); m.g += hc * mix(hc / max(hc.r, max(hc.g, hc.b)), vec3f(1.), heat2 * v * 0.8) * heat2 * v * 3.6; }      // heat shows in the cracks first; only white-hot pieces glow all over
  var o: GO; o.a = vec4f(m.c, m.r); o.n = vec4f(n * 0.5 + 0.5, select(0., 0.34, soft > 0.5)); o.v = motion(i.now, i.old);
  o.g = vec4f(m.g, select(fract(seed * 0.618) * 0.5, 0.5 + 0.5 * hash1(vec2f(f32(id), 5.)), loose) + select(0., 2., m.gloss > 0.05)); return o;
}

// ---------- blossom: every leaf block is a bunch of small cards that always face you ----------
struct LO { @builtin(position) pos: vec4f, @location(0) uv: vec2f, @location(1) @interpolate(flat) k: vec4f, @location(2) n: vec3f, @location(3) now: vec3f, @location(4) old: vec3f, @location(5) @interpolate(flat) id: u32 };
fn cardAt(id: u32, c: u32) -> vec4f { let e = info[2u * id + 1u].xyz; let r = rand3(id, c * 3u + 11u) * 2. - 1.; let d = r / max(length(r), 0.2) * (0.45 + 0.65 * rand(id, c + 77u)); return vec4f(d * e, (0.17 + 0.15 * rand(id, c + 191u)) * (0.4 + 1.1 * max(e.x, max(e.y, e.z)))); }
fn cardPos(id: u32, vi: u32, rt: vec3f, up: vec3f, past: bool) -> vec3f {
  let k = cardAt(id, vi / 6u); let q = array<vec2f, 6>(vec2f(-1., -1.), vec2f(1., -1.), vec2f(1., 1.), vec2f(-1., -1.), vec2f(1., 1.), vec2f(-1., 1.))[vi % 6u]; let a = rand(id, vi / 6u + 300u) * 6.28 + sin(F.eye.w * 1.7 + f32(id) + f32(vi / 6u)) * 0.13; let t = vec2f(q.x * cos(a) - q.y * sin(a), q.x * sin(a) + q.y * cos(a)) * k.w;
  var c = pose[2u * id].xyz + qrot(pose[2u * id + 1u], k.xyz); if (past) { c = was[2u * id].xyz + qrot(was[2u * id + 1u], k.xyz); } return c + rt * t.x + up * t.y;
}
@vertex fn leafVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> LO {
  let id = vis[ii]; let k = cardAt(id, vi / 6u); let q = array<vec2f, 6>(vec2f(-1., -1.), vec2f(1., -1.), vec2f(1., 1.), vec2f(-1., -1.), vec2f(1., 1.), vec2f(-1., 1.))[vi % 6u]; let r4 = info[2u * id].xyz;
  let w = cardPos(id, vi, F.right.xyz, F.up.xyz, false); let b = cardPos(id, vi, F.right.xyz, F.up.xyz, true); var o: LO; o.pos = F.vp * vec4f(w, 1.); o.uv = q; o.id = id; o.k = vec4f(rand(id, vi / 6u + 500u), rand(id, vi / 6u + 600u), clamp(length((r4 + k.xyz - vec3f(0., 5., 0.)) * vec3f(1., 1.1, 1.)) / 1.9, 0., 1.), f32(vi / 6u));
  o.n = qrot(pose[2u * id + 1u], normalize(r4 + k.xyz - vec3f(0., 4.4, 0.)) + normalize(k.xyz) * 0.5); let n = F.uvp * vec4f(w, 1.); let p = F.pvp * vec4f(b, 1.); o.now = n.xyw; o.old = p.xyw; return o;
}
fn leafShape(uv: vec2f, k: vec4f) -> f32 { let r = length(uv); let a = atan2(uv.y, uv.x); let lobes = abs(fract(a / 6.2832 * (4. + floor(k.x * 3.)) + k.y) - 0.5) * 2.; return (0.62 + 0.36 * sqrt(lobes) + 0.10 * sin(a * 13. + k.x * 40.)) - r; }
@fragment fn leafFS(i: LO) -> GO {
  let s = leafShape(i.uv, i.k); if (s < 0.) { discard; } var o: GO; let deep = smoothstep(0.35, 1., i.k.z); let vein = smoothstep(0.05, 0.0, abs(s - 0.1)) * 0.12;
  let c = mix(vec3f(.62, .16, .28), mix(vec3f(.96, .42, .52), vec3f(1., .74, .76), i.k.x), deep * (0.55 + 0.45 * i.k.y)) - vein; let n = normalize(normalize(i.n) + F.right.xyz * i.uv.x * 0.25 + F.up.xyz * i.uv.y * 0.25);
  let heat = max(vel[2u * i.id].w, 0.); o.a = vec4f(c, 0.9); o.n = vec4f(n * 0.5 + 0.5, 0.34); o.g = vec4f(F.heat.rgb * heat * heat * 3. * i.k.x, fract(f32(i.id) * 0.137) * 0.5); o.v = motion(i.now, i.old); return o;
}
struct LS { @builtin(position) pos: vec4f, @location(0) uv: vec2f, @location(1) @interpolate(flat) k: vec4f };
@vertex fn leafShadowVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> LS {
  let id = vis[ii]; let rt = normalize(cross(F.sun.xyz, vec3f(0., 1., 0.))); var o: LS; o.uv = array<vec2f, 6>(vec2f(-1., -1.), vec2f(1., -1.), vec2f(1., 1.), vec2f(-1., -1.), vec2f(1., 1.), vec2f(-1., 1.))[vi % 6u]; o.k = vec4f(rand(id, vi / 6u + 500u), rand(id, vi / 6u + 600u), 0., 0.); o.pos = F.sh0 * vec4f(cardPos(id, vi, rt, cross(rt, F.sun.xyz), false), 1.); return o;
}
@fragment fn leafShadowFS(i: LS) { if (leafShape(i.uv, i.k) < 0.) { discard; } }

// ---------- round wheels ----------
struct WO { @builtin(position) pos: vec4f, @location(0) w: vec3f, @location(1) l: vec3f, @location(2) n: vec3f, @location(3) now: vec3f, @location(4) old: vec3f, @location(5) @interpolate(flat) id: u32 };
@vertex fn wheelVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> WO {
  let id = vis[ii]; let e = info[2u * id + 1u].xyz; let s = vi / 12u; let c = vi % 12u; let a0 = f32(s) / 20. * 6.2832; let a1 = f32(s + 1u) / 20. * 6.2832; let p0 = vec2f(cos(a0), sin(a0)); let p1 = vec2f(cos(a1), sin(a1)); var l = vec3f(0.); var n = vec3f(0.);
  if (c < 6u) { let t = array<vec2f, 6>(vec2f(0., -1.), vec2f(1., -1.), vec2f(1., 1.), vec2f(0., -1.), vec2f(1., 1.), vec2f(0., 1.))[c]; let p = select(p0, p1, t.x > 0.5); l = vec3f(p, t.y); n = vec3f(p, 0.); }
  else if (c < 9u) { l = array<vec3f, 3>(vec3f(0., 0., 1.), vec3f(p0, 1.), vec3f(p1, 1.))[c - 6u]; n = vec3f(0., 0., 1.); } else { l = array<vec3f, 3>(vec3f(0., 0., -1.), vec3f(p1, -1.), vec3f(p0, -1.))[c - 9u]; n = vec3f(0., 0., -1.); }
  l *= e; if ((state[U_STATE + id] & 7u) != STATIC) { l *= opened(pose[2u * id].xyz, length(e), id, length(vel[2u * id].xyz)); } var o: WO; let w = pose[2u * id].xyz + qrot(pose[2u * id + 1u], l); let b = was[2u * id].xyz + qrot(was[2u * id + 1u], l); o.pos = F.vp * vec4f(w, 1.); o.w = w; o.l = l / e.x; o.n = qrot(pose[2u * id + 1u], n); o.id = id; o.now = (F.uvp * vec4f(w, 1.)).xyw; o.old = (F.pvp * vec4f(b, 1.)).xyw; return o;
}
@fragment fn wheelFS(i: WO) -> GO {
  let r = length(i.l.xy); var c = vec3f(.022, .022, .026); var rough = 0.9; var gl = 0.; if (abs(i.n.x * 0. + i.l.z) > 0.32 && r < 0.68) { let k = atan2(i.l.y, i.l.x) / 6.2831 * 5.; c = vec3f(.42, .43, .46) * select(0.2, 1., abs(fract(k) - 0.5) < 0.33 || r < 0.18 || r > 0.60); rough = 0.35; gl = 0.25; }
  var o: GO; o.a = vec4f(c, rough); o.n = vec4f(normalize(i.n) * 0.5 + 0.5, 0.); o.g = vec4f(0., 0., 0., fract(f32(i.id) * 0.377) * 0.5 + select(0., 0.5, (state[U_STATE + i.id] & 7u) != STATIC) + select(0., 2., gl > 0.)); o.v = motion(i.now, i.old); return o;
}

// ---------- broken ends: steel bars, crumbs of concrete, loose stones ----------
struct KO { @builtin(position) pos: vec4f, @location(0) w: vec3f, @location(1) r: vec3f, @location(2) n: vec3f, @location(3) now: vec3f, @location(4) old: vec3f, @location(5) @interpolate(flat) k: vec4f };      // k: 0 stone, 1 steel; a random number; how black it is
// A broken lump: a box whose 8 corners are knocked in unevenly. v: which of its 36 corners
const BOX = array<u32, 36>(0u, 1u, 3u, 0u, 3u, 2u, 4u, 6u, 7u, 4u, 7u, 5u, 0u, 4u, 5u, 0u, 5u, 1u, 2u, 3u, 7u, 2u, 7u, 6u, 0u, 2u, 6u, 0u, 6u, 4u, 1u, 5u, 7u, 1u, 7u, 3u);
fn lump(v: u32, key: u32) -> vec3f { let j = BOX[v]; let c = vec3f(f32(j & 1u), f32((j >> 1u) & 1u), f32(j >> 2u)) * 2. - 1.; let r = rand3(key, j + 5u); return c * (0.30 + 0.62 * r) * (vec3f(0.75) + 0.6 * rand3(key, 3u)) + (rand3(key, j + 31u) - 0.5) * 0.22; }
struct Rim { D: vec3f, A: vec3f, B: vec3f, e0: f32, ea: f32, eb: f32, shrink: f32, P: vec3f, Q: vec4f, key: u32, id: u32, far: f32 };
fn rimOf(raw: u32) -> Rim {                                        // the torn side of a block: which way it looks, how long and how thick it is
  var o: Rim; o.id = raw & 0x1ffffu; let f = raw >> 17u; let ax = f / 2u; let e = info[2u * o.id + 1u].xyz; o.P = pose[2u * o.id].xyz; o.Q = pose[2u * o.id + 1u]; o.far = distance(o.P, F.eye.xyz); o.key = o.id * 8u + f; var a1 = (ax + 1u) % 3u; var b1 = (ax + 2u) % 3u; if (e[a1] < e[b1]) { let t = a1; a1 = b1; b1 = t; }
  o.D[ax] = select(-1., 1., (f & 1u) == 1u); o.A[a1] = 1.; o.B[b1] = 1.; o.e0 = e[ax]; o.ea = e[a1]; o.eb = e[b1]; o.shrink = select(1., 0.86, ((state[U_STATE + o.id] >> 8u) & 3u) > 0u); return o;
}
fn placed(R: Rim, l0: vec3f, n: vec3f, kind: f32) -> KO {
  var o: KO; var l = l0; let id = R.id; if ((state[U_STATE + id] & 7u) != STATIC) { l *= opened(R.P, length(info[2u * id + 1u].xyz), id, length(vel[2u * id].xyz)); } let w = R.P + qrot(R.Q, l); var b = was[2u * id].xyz + qrot(was[2u * id + 1u], l); if (was[2u * id + 1u].w == 0. && was[2u * id + 1u].y == 0.) { b = w; }
  o.pos = F.vp * vec4f(w, 1.); o.w = w; o.r = info[2u * id].xyz + l; o.n = qrot(R.Q, n); o.k = vec4f(kind, rand(R.key, 9u), 0., select(0., 1., (state[U_STATE + id] & 7u) != STATIC)); o.now = (F.uvp * vec4f(w, 1.)).xyw; o.old = (F.pvp * vec4f(b, 1.)).xyw; return o;
}
// Five bars, bent by the break.
@vertex fn barVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> KO {
  var none: KO; none.pos = vec4f(2., 2., 2., 1.); let R = rimOf(vis[ii]); let mt = bitcast<u32>(info[2u * R.id + 1u].w) & 15u; let k = vi / 72u; let r = rand3(R.key, k * 3u + 1u); let r2 = rand3(R.key, k * 3u + 2u); if (r2.x < select(0.62, 0.18, mt == M_CONCRETE)) { return none; }
  let at = R.D * (R.e0 * R.shrink - 0.03) + R.A * ((f32(k) + 0.5 + (r.z - 0.5) * 0.6) / 5. * 2. - 1.) * max(R.ea * R.shrink - 0.05, 0.) + R.B * select(-1., 1., (k & 1u) == 1u) * max(R.eb - 0.05, 0.) * (0.45 + 0.5 * r2.y) * R.shrink; let len = min(0.10 + 0.95 * r.x * r.x, 1.6 * R.ea + 0.15) * smoothstep(23., 16., R.far);
  let bend = (R.A * cos(r.y * 6.2832) + R.B * sin(r.y * 6.2832)) * (0.15 + 1.3 * r2.z * r2.z) * len; let s = (vi % 72u) / 18u; let c = vi % 18u; let q = array<vec2u, 6>(vec2u(0u, 0u), vec2u(1u, 0u), vec2u(1u, 1u), vec2u(0u, 0u), vec2u(1u, 1u), vec2u(0u, 1u))[c % 6u]; let t = f32(s + q.x) / 4.; let an = f32((c / 6u + q.y) % 3u) * 2.0944;
  let T = normalize(R.D * len + bend * 2. * t + R.D * 1e-4); let n1 = normalize(cross(T, R.A * 0.31 + R.B * 0.95 + R.D * 0.05)); let n = n1 * cos(an) + cross(T, n1) * sin(an); return placed(R, at + R.D * len * t + bend * t * t + n * max(0.0080, R.far * 0.00050), n, 1.);
}
// Lumps along the torn rim, some inside. From far away: fewer and bigger ones.
fn crumb(raw: u32, k: u32, v: u32, big: f32) -> KO {
  let R = rimOf(raw); let r = rand3(R.key, k * 5u + 100u); let r2 = rand3(R.key, k * 5u + 102u); let u = r.x * 2. - 1.; let ea = R.ea; let eb = R.eb; var pa = u * ea; var pb = select(-1., 1., r2.x > 0.5) * eb; if (k < 9u) { if (r.y * (ea + eb) > ea) { pa = select(-1., 1., r2.x > 0.5) * ea; pb = u * eb; } } else { pb = (r.y * 2. - 1.) * eb; }
  let sz = clamp(min(ea, eb) * 1.1, 0.045, 0.17) * (0.35 + 0.85 * r.z) * big; return placed(R, R.D * (R.e0 * R.shrink - sz * (0.15 + 0.35 * r2.y)) + R.A * pa * (R.shrink - 0.03) + R.B * pb * (R.shrink - 0.05) + lump(v, R.key * 16u + k) * sz, vec3f(0.), 0.);
}
@vertex fn crumbVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> KO { return crumb(vis[ii], vi / 36u, vi % 36u, 1.); }
@vertex fn crumbFarVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> KO { return crumb(vis[ii], vi / 36u, vi % 36u, 1.55); }
@vertex fn stoneVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> KO {
  var o: KO; o.pos = vec4f(2., 2., 2., 1.); let S = stoneOf(vis[ii]); if (S.sz <= 0.) { return o; } let s = lump(vi, S.key) * S.sz; let w = vec3f(S.at.x + s.x * cos(S.an) - s.z * sin(S.an), S.at.y + S.sz * 0.30 + s.y * 0.8, S.at.z + s.x * sin(S.an) + s.z * cos(S.an));
  o.pos = F.vp * vec4f(w, 1.); o.w = w; o.r = w; o.n = vec3f(0., 1., 0.); o.k = vec4f(0., S.tint, S.soot, 0.); o.now = (F.uvp * vec4f(w, 1.)).xyw; o.old = (F.pvp * vec4f(w, 1.)).xyw; return o;
}
@fragment fn wreckFS(i: KO) -> GO {
  var n = normalize(cross(dpdy(i.w), dpdx(i.w))); if (dot(n, F.eye.xyz - i.w) < 0.) { n = -n; } var c = vec3f(0.); var rough = 0.9; let gx = dpdx(i.r); let gy = dpdy(i.r);
  let a = abs(n); var uv = i.r.xz; var g1 = gx.xz; var g2 = gy.xz; if (a.x > a.y && a.x > a.z) { uv = i.r.zy; g1 = gx.zy; g2 = gy.zy; } else if (a.z > a.y) { uv = i.r.xy; g1 = gx.xy; g2 = gy.xy; } let S = skinAt(2u, uv * 1.7 + i.k.y * 5., g1 * 1.7, g2 * 1.7);
  if (i.k.x > 0.5) { n = normalize(i.n); let k = n3(i.r * 23.).x; c = mix(vec3f(.155, .070, .036), vec3f(.095, .080, .074), smoothstep(0.35, 0.65, k)); rough = 0.62; }
  else { c = mix(vec3f(.33, .315, .30), vec3f(.36, .17, .11), step(0.88, i.k.y)) * (0.72 + 0.5 * fract(i.k.y * 7.3)) * S.c * mix(1., 0.55, F.hero.w * 0.8) * (1. - 0.8 * i.k.z); rough = mix(0.92, 0.55, F.hero.w); n = normalize(n + vec3f(S.n.x, S.n.y, -S.n.x) * 0.5); }
  let B = burnt(i.w); c = mix(c, vec3f(.014, .012, .012), B.b * 0.92) * (1. - 0.8 * clamp(luma(B.g) * 3., 0., 1.)); var o: GO; o.a = vec4f(c, rough); o.n = vec4f(n * 0.5 + 0.5, 0.); o.g = vec4f(B.g * 0.8, i.k.y * 0.49 + i.k.w * 0.5); o.v = motion(i.now, i.old); return o;
}

// ---------- the city beyond the arena: far away, cannot break ----------
struct FO { @builtin(position) pos: vec4f, @location(0) w: vec3f, @location(1) l: vec3f, @location(2) @interpolate(flat) h: vec4f, @location(3) now: vec3f, @location(4) old: vec3f };
@vertex fn farVS(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> FO {
  let k = 8u * ii; let c = vec3f(bitcast<f32>(vis[k]), bitcast<f32>(vis[k + 1u]), bitcast<f32>(vis[k + 2u])); let h = vec4f(bitcast<f32>(vis[k + 4u]), bitcast<f32>(vis[k + 5u]), bitcast<f32>(vis[k + 6u]), bitcast<f32>(vis[k + 3u]));
  let l = (vec3f(f32(vi & 1u), f32((vi >> 1u) & 1u), f32(vi >> 2u)) * 2. - 1.) * h.xyz; let w = c + l; var o: FO; o.pos = F.vp * vec4f(w, 1.); o.w = w; o.l = l; o.h = h; o.now = (F.uvp * vec4f(w, 1.)).xyw; o.old = (F.pvp * vec4f(w, 1.)).xyw; return o;
}
@fragment fn farFS(i: FO) -> GO {
  let dx = dpdx(i.w.xz); let dy = dpdy(i.w.xz); let a = abs(i.l) / i.h.xyz; var n = vec3f(0., 0., sign(i.l.z)); if (a.x > a.y && a.x > a.z) { n = vec3f(sign(i.l.x), 0., 0.); } else if (a.y > a.z) { n = vec3f(0., sign(i.l.y), 0.); }
  let s = i.h.w; var o: GO; var c = PAL[u32(abs(s) * 15.9)] * 0.6; var g = vec3f(0.); var rf = 0.8; let fw = max(max(fwidth(i.w.x), fwidth(i.w.z)), fwidth(i.w.y)); var gl = 0.;
  if (s < 0. && (s < -1.5 || n.y < 0.5)) {                     // the rock under the city: stones, cracks, and water standing in the hollows
    let p = i.w; let g1 = n3(p * 0.9); let g2 = n3(p * 4.7); let fade = clamp(1.4 - fw * 5., 0., 1.); c = vec3f(.155, .118, .085) * (0.42 + 0.62 * g1.x + 0.42 * (g2.y - 0.3) * fade);
    let sn = mix(0.5, n3(p * 5.3 + 3.7).z, fade); let stone = smoothstep(0.68, 0.73, sn); c *= 1. - 0.35 * smoothstep(0.60, 0.67, sn) * (1. - stone); c = mix(c, vec3f(.20, .175, .15) * (0.5 + 0.9 * g2.x), stone); c *= 1. - 0.62 * smoothstep(0.022, 0.004, abs(n3(p * 0.55 + 1.3).y - 0.5)) * fade * (1. - stone);
    let wet = smoothstep(0.60, 0.66, n3(p * 0.23 + 8.1).x) * step(0.5, n.y); c *= 1. - 0.5 * wet; let S = skinAt(6u, select(p.xz, vec2f(p.x + p.z, p.y), n.y < 0.5), dx, dy); c *= mix(vec3f(1.), S.c, 0.9); rf = mix(S.r + 0.2, 0.05, wet); gl = wet; n = normalize(n + vec3f(S.n.x, 0., S.n.y) * 1.2 * (1. - 0.95 * wet));
  } else if (s < 0.) {                                         // plain ground and streets
    let ax = abs(i.w.x); let az = abs(i.w.z); c = vec3f(.055, .058, .07); if (n.y > 0.5 && ax < 8. && abs(ax - 0.16) < 0.07) { c = vec3f(.5); } if (min(ax, az) > 11.) { c = vec3f(.16, .16, .17); } gl = 1.; rf = 0.42;
  } else if (n.y < 0.5) {
    let u = select(i.w.x, i.w.z, abs(n.x) > 0.5); let y = i.w.y; let cell = floor(vec2f(u / 2.4, y / 3.2)); let f = fract(vec2f(u / 2.4, y / 3.2)) - 0.5; let r = hash2(cell + s * 91.);
    let win = step(abs(f.x), 0.36) * step(abs(f.y), 0.30); let on = step(r.x, 0.30 + 0.3 * F.heat.w); let k = clamp(1.6 - fw * 0.9, 0., 1.); let q = mix(0.43, win, k); let tone = mix(vec3f(1., .60, .28), vec3f(.75, .88, 1.), step(0.75, r.y));
    c = mix(c, vec3f(.03, .04, .06), q); g = tone * on * q * (0.5 + 0.8 * r.y) * 0.75 + envOf(reflect(normalize(i.w - F.eye.xyz), n)) * q * 0.16;
  }
  o.a = vec4f(c, rf); o.n = vec4f(n * 0.5 + 0.5, 0.); o.g = vec4f(g, fract(abs(s) * 7.77) * 0.5 + select(0., 2., gl > 0.)); o.v = motion(i.now, i.old); return o;
}
