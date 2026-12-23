// ---------- the hero: skin, cloth and hair ----------
//#include bind
@group(1) @binding(0) var<storage, read> bones: array<vec4f>;          // 3 rows per joint: now, then one frame ago
//#include frame
const NJ = 71u;
struct VI { @location(0) p: vec4f, @location(1) n: vec4f, @location(2) j: vec4<u32>, @location(3) w: vec4f, @location(4) m: vec4<u32>, @location(5) c: vec4f };
struct VO { @builtin(position) pos: vec4f, @location(0) w: vec3f, @location(1) b: vec3f, @location(2) n: vec3f, @location(3) c: vec3f, @location(4) @interpolate(flat) m: u32, @location(5) t: vec2f, @location(6) now: vec3f, @location(7) old: vec3f };
fn skin(p: vec3f, j: vec4<u32>, w: vec4f, k: u32) -> vec3f { var o = vec3f(0.); for (var i = 0u; i < 4u; i++) { let b = 3u * (j[i] + k * NJ); o += w[i] * vec3f(dot(bones[b], vec4f(p, 1.)), dot(bones[b + 1u], vec4f(p, 1.)), dot(bones[b + 2u], vec4f(p, 1.))); } return o; }
fn turn(n: vec3f, j: vec4<u32>, w: vec4f) -> vec3f { var o = vec3f(0.); for (var i = 0u; i < 4u; i++) { let b = 3u * j[i]; o += w[i] * vec3f(dot(bones[b].xyz, n), dot(bones[b + 1u].xyz, n), dot(bones[b + 2u].xyz, n)); } return normalize(o + vec3f(1e-6)); }
// Loose locks lift and tremble with the wind and with every charge.
fn sway(p: vec3f, t: f32, seed: f32, time: f32) -> vec3f { let k = t * t; let lift = F.fx[1]; let a = sin(time * (5. + seed * 7.) + seed * 40.); return p + k * (lift.xyz * (0.6 + 0.8 * seed) + vec3f(a, 0.6 * sin(time * 9. + seed * 17.), cos(time * 6. + seed * 29.)) * (0.004 + lift.w * 0.018)); }
@vertex fn vs(v: VI) -> VO {
  var o: VO; let p = v.p.xyz * (32767. / 16000.); let t = f32(v.m.y) / 255.; let x = f32(v.m.z) / 255.; var q = p; if (v.m.x == 7u) { q -= v.n.xyz * 0.021 * smoothstep(0.40, 0.55, p.y) * smoothstep(1.02, 0.95, p.y); } var w = skin(q, v.j, v.w, 0u); var b = skin(q, v.j, v.w, 1u); if (v.m.x == 3u) { w = sway(w, t, x, F.eye.w); b = sway(b, t, x, F.eye.w - 0.0167); }
  o.pos = F.vp * vec4f(w, 1.); o.w = w; o.b = p; o.n = turn(v.n.xyz, v.j, v.w); o.c = v.c.rgb; o.m = v.m.x; o.t = vec2f(t, x); o.now = (F.uvp * vec4f(w, 1.)).xyw; o.old = (F.pvp * vec4f(b, 1.)).xyw; return o;
}
@vertex fn shadowVS(v: VI) -> @builtin(position) vec4f { return F.sh0 * vec4f(skin(v.p.xyz * (32767. / 16000.), v.j, v.w, 0u), 1.); }
struct CI { @location(0) p: vec4f, @location(1) n: vec4f, @location(2) o: vec4f };                 // the free half of the coat: place + u, direction + v, place before
@vertex fn coatVS(v: CI) -> VO { var o: VO; o.pos = F.vp * vec4f(v.p.xyz, 1.); o.w = v.p.xyz; o.b = vec3f(v.p.w, v.n.w, 0.); o.n = v.n.xyz; o.c = vec3f(0.); o.m = 13u; o.t = vec2f(v.p.w, v.n.w); o.now = (F.uvp * vec4f(v.p.xyz, 1.)).xyw; o.old = (F.pvp * vec4f(v.o.xyz, 1.)).xyw; return o; }
@vertex fn coatShadowVS(v: CI) -> @builtin(position) vec4f { return F.sh0 * vec4f(v.p.xyz, 1.); }

struct GO { @location(0) a: vec4f, @location(1) n: vec4f, @location(2) g: vec4f, @location(3) v: vec2f };
fn seg(x: f32, at: f32, w: f32) -> f32 { return 1. - smoothstep(w, w + 0.0016, abs(x - at)); }
// The emblem: phi, the sign physics uses for a field, between two waves.
fn emblem(p: vec2f) -> f32 {
  let r = length(vec2f(p.x, p.y * 0.92)); let w = 0.0052; var k = 1. - smoothstep(w, w + 0.0014, abs(r - 0.043)); k = max(k, (1. - smoothstep(0.0044, 0.0058, abs(p.x))) * step(abs(p.y), 0.094));
  let a = abs(atan2(p.y, abs(p.x))); k = max(k, (1. - smoothstep(0.0024, 0.0036, abs(length(p) - 0.066))) * step(a, 0.80)); return max(k, (1. - smoothstep(0.0017, 0.0028, abs(length(p) - 0.082))) * step(a, 0.62));
}
@fragment fn fs(i: VO, @builtin(front_facing) front: bool) -> GO {
  var n = normalize(i.n); let V = normalize(F.eye.xyz - i.w); if (!front) { n = -n; } let glow = F.fx[0].rgb * F.fx[0].w; var c = vec3f(.8); var g = vec3f(0.); var rough = 0.8; var gl = 0.; let b = i.b; var id = f32(i.m) * 0.071;
  if (F.fx[2].x > 0.5 && ((b.y > 1.40 && abs(b.x) < 0.20 && i.m != 13u) || i.m == 3u)) { discard; }          // your own eyes don't see your own head
  let fold = n3(vec3f(b.x * 9., b.y * 5., b.z * 9.)).xyz - 0.5;
  switch i.m {
    case 0u { c = i.c * i.c * vec3f(1.02, 0.98, 0.96); let q = vec3f(abs(b.x), b.y, b.z); c = mix(c, vec3f(.78, .30, .24), 0.30 * exp(-dot((q - vec3f(.043, 1.683, .092)) * vec3f(1., 1.4, 1.), (q - vec3f(.043, 1.683, .092))) * 2600.)); c = mix(c, vec3f(.70, .27, .23), 0.5 * smoothstep(0.022, 0.012, length((b - vec3f(0., 1.6365, .112)) * vec3f(0.62, 2.1, 0.7))));
      n = normalize(mix(n, normalize(vec3f(n.x, n.y * 0.5, n.z)), 0.4)); }
    case 1u { let d = (i.c.rg - 0.5) * vec2f(1., 1.); let r = length(d); let iris = vec3f(.10, .42, .46) + glow * 0.35; c = vec3f(.88, .90, .94); let R = 0.155; if (r < R) { let f = r / R; c = mix(iris * 1.7, iris * 0.35, smoothstep(0.45, 0.98, f)) * (0.85 + 0.3 * sin(atan2(d.y, d.x) * 26.) * f); if (f < 0.36) { c = vec3f(.01); } g = glow * (1.2 - f) * 1.3 + iris * 0.10; } if (length(d - vec2f(-0.05, -0.06)) < 0.032) { c = vec3f(1.); g += vec3f(.9); } c *= 0.55 + 0.45 * smoothstep(-0.2, 0.35, n.y + 0.55); rough = 0.2; }
    case 2u { c = vec3f(.018, .016, .028); }
    case 3u { let t = i.t.x; let band = pow(max(dot(normalize(n + vec3f(0., 0.35, 0.) + fold * 0.3), normalize(V + F.sun.xyz * 0.6 + vec3f(0., .4, 0.))), 0.), 26.); c = mix(vec3f(.020, .022, .045), vec3f(.055, .065, .14), i.t.y * 0.7 + 0.3 * t); if (t == 0.) { c = vec3f(.035, .038, .070) * (0.8 + 0.4 * n3(b * vec3f(90., 14., 90.)).x); } c += vec3f(.16, .20, .34) * smoothstep(0.25, 0.6, band); g = glow * smoothstep(0.45, 1., t) * 0.55 * (0.5 + i.t.y); rough = 0.35; id += i.t.y * 0.045; }
    case 4u, 13u {
      c = vec3f(.80, .775, .74); let inside = i.m == 13u && !front; var trim = 0.; var line = 0.;
      if (i.m == 13u) {
        let u = b.x; let v = b.y; let e = min(u, 1. - u); trim = max(1. - smoothstep(0.018, 0.022, 1. - v), 1. - smoothstep(0.012, 0.015, e)); line = max(1. - smoothstep(0.002, 0.005, abs(1. - v - 0.040)), max(1. - smoothstep(0.0012, 0.003, abs(e - 0.026)), (1. - smoothstep(0.0012, 0.003, abs(u - 0.5))) * step(0.06, v)));
        let pocket = vec2f(abs(abs(u - 0.5) - 0.27), v - 0.22); line = max(line, (1. - smoothstep(0.003, 0.006, abs(pocket.y))) * step(pocket.x, 0.062)); if (inside) { c = vec3f(.42, .155, .07) * (0.85 + 0.3 * n3(vec3f(u * 40., v * 6., 1.)).x); trim = 0.; line *= 0.4; }
      } else {
        let x = abs(b.x); if (b.z < -0.02 && x < 0.16) { line = max(line, seg(b.x, 0., 0.0008) * step(b.y, 1.30)); let em = emblem(vec2f(b.x, b.y - 1.335)); trim = max(trim, em); g += glow * em * 2.6; }
        line = max(line, seg(b.y, 1.030, 0.0008)); trim = max(trim, step(abs(b.y - 1.018), 0.0125) * step(b.z, 0.0)); trim = max(trim, smoothstep(0.590, 0.592, x)); line = max(line, seg(x, 0.578, 0.0008)); line = max(line, seg(x, 0.36 , 0.0006) * 0.5);
        if (i.t.y > 0.3) { line = 0.; }
      }
      c = mix(c, vec3f(.60, .235, .085), trim); c *= 1. - 0.45 * line; n = normalize(n + fold * vec3f(0.34, 0.16, 0.34)); rough = 0.75; id = 0.28 + trim * 0.04;
    }
    case 5u { c = vec3f(.42, .155, .07) * (1. - 0.3 * seg(fract(b.y * 40.), 0.5, 0.02)); n = normalize(n + fold * 0.15); }
    case 6u { c = vec3f(.022, .025, .038); let rib = 0.8 + 0.2 * step(0.5, fract(b.x * 95.)); c *= rib; if (i.t.y > 0.5) { c = vec3f(.03, .032, .042) * (0.7 + 0.5 * step(0.35, fract(abs(b.x) * 42. + b.y * 9.))); } }
    case 7u { c = vec3f(.042, .046, .072) * (0.9 + 0.3 * fold.x); let side = seg(abs(b.x), 0.196, 0.006) * step(b.y, 0.95); c *= 1. - 0.35 * seg(b.z, -0.03, 0.0012); if (b.y > 0.47 && b.y < 0.60 && b.z > -0.005) { c *= 0.62; } n = normalize(n + fold * 0.38); rough = 0.8; }
    case 8u { c = vec3f(.085, .045, .028) * (0.85 + 0.35 * fold.y + 0.1); if (b.y < 0.013) { c = vec3f(.28, .25, .22); } else if (b.y > 0.309) { c = vec3f(.16, .085, .045); } if (b.y > 0.10 && b.y < 0.30 && b.z > -0.04 && abs(abs(b.x) - .114) < 0.022) { let k = fract(b.y * 24.); c = mix(c, vec3f(.30, .27, .24), step(abs(k - 0.5), 0.17)); } if (abs(b.y - 0.135) < 0.012) { c = vec3f(.50, .24, .09); } rough = 0.45; gl = 0.15; n = normalize(n + fold * 0.12); }
    case 9u { c = vec3f(.030, .028, .036); let x = abs(b.x); let palmline = seg(b.z, -0.045, 0.0035) * step(0.70, x) * step(x, 0.80) * step(1.455, b.y); g = glow * palmline * 2.5; if (x > 0.845) { c = vec3f(.045, .042, .052); } rough = 0.5; gl = 0.12; }
    case 10u { c = vec3f(.62, .31, .13); rough = 0.25; gl = 0.6; g = envOf(reflect(-V, n)) * vec3f(.62, .33, .15) * 0.22; }
    case 11u { c = vec3f(.5, .55, .55); g = mix(vec3f(.46, .52, .60), F.fx[0].rgb, clamp(F.fx[0].w, 0., 1.)) * (0.8 + 3.4 * F.fx[0].w); }
    default { c = vec3f(.10, .055, .03); if (abs(b.x) < 0.019) { c = vec3f(.62, .31, .13); g = envOf(reflect(-V, n)) * vec3f(.62, .33, .15) * 0.4; } rough = 0.4; }
  }
  var o: GO; o.a = vec4f(c, rough); o.n = vec4f(n * 0.5 + 0.5, 1.); o.g = vec4f(g, 0.02 + id + select(0., 2., gl > 0.)); let d = i.now.xy / i.now.z - i.old.xy / i.old.z; o.v = d * vec2f(0.5, -0.5); return o;
}
