// ---------- looking through the air: dust, smoke, glowing gas and mist, step by step along every line of sight ----------
//#include bind
//#include frame
@group(1) @binding(0) var denT: texture_3d<f32>;
@group(1) @binding(1) var litT: texture_3d<f32>;
@group(1) @binding(2) var velT: texture_3d<f32>;
@group(1) @binding(3) var voxT: texture_3d<f32>;
@group(1) @binding(4) var gZ: texture_depth_2d;
@group(1) @binding(5) var airT: texture_2d<f32>;
struct AirView { win: vec4f, k: vec4f };
@group(1) @binding(6) var<uniform> A: AirView;
//#include airgrid
@vertex fn full(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f { return vec4f(f32(i32(i & 1u) * 4 - 1), f32(i32(i >> 1u) * 4 - 1), 0., 1.); }
@group(1) @binding(7) var wispT: texture_3d<f32>;
// Fine wisps that ride on the flow: two copies of the same pattern, each carried along for a while, faded into each other.
fn wisps(p: vec3f, u: vec3f) -> f32 {
  let T = 1.5; let a = fract(F.eye.w / T); let b = fract(F.eye.w / T + 0.5); let k = abs(a * 2. - 1.); let v = u * min(1., 5.5 / max(length(u), 1e-3)) * T;
  return mix(textureSampleLevel(wispT, rep, (p - v * (a - 0.5)) * 0.064, 0.).r, textureSampleLevel(wispT, rep, (p - v * (b - 0.5)) * 0.064 + 0.37, 0.).r, k);
}
@fragment fn march(@builtin(position) fc: vec4f) -> @location(0) vec4f {
  let px = vec2i(fc.xy) * 2; let uv = (vec2f(px) + 0.5) * F.res.zw; let z = textureLoad(gZ, px, 0); let ray = rayOf(uv); let L = length(ray); let dir = ray / L; let D = select(metres(z) * L, 500., z <= 0.); let eye = F.eye.xyz; let size = vec3f(AN) * AC;
  let inv = 1. / select(dir, vec3f(1e-5), abs(dir) < vec3f(1e-5)); let a = (A.win.xyz - eye) * inv; let b = (A.win.xyz + size - eye) * inv; let lo = min(a, b); let hi = max(a, b); var t = max(max(lo.x, max(lo.y, lo.z)), 0.02); let end = min(min(hi.x, min(hi.y, hi.z)), D); if (t >= end) { return vec4f(0., 0., 0., 1.); }
  var S = vec3f(0.); var T = 1.; var ds = max(0.5, t * 0.034); t += ds * ign(fc.xy, F.jit.z) * 1.6; let fwd = max(dot(dir, F.sun.xyz), 0.); let silver = 0.75 + 1.6 * pow(fwd, 7.);
  for (var k = 0; k < i32(A.k.x); k++) {
    if (t >= end || T < 0.025) { break; } let p = eye + dir * t; var q = (p - A.win.xyz) / size; var d = textureSampleLevel(denT, lin, q, 0.); let li = textureSampleLevel(litT, lin, q, 0.).rgb; let much = d.r + d.g + d.b;
    let side = min(min(q.x, 1. - q.x), min(q.z, 1. - q.z)); let mist = A.k.y * exp(-max(p.y, 0.) * 0.045) * smoothstep(0., 0.08, side); var ext = mist; var glow = vec3f(0.); var src = li * mist * 0.9;
    if (much > 0.004) {
      let u = textureSampleLevel(velT, lin, q, 0.).xyz; if (A.k.z > 0.) { d = textureSampleLevel(denT, lin, q - u * A.k.z / size, 0.); }      // between two steps of the gas: carried on by its own speed
      let w = wisps(p, u) - 0.5; let near = smoothstep(0.3, 2.2, t);
      let dust = max(d.r * (1. + w * 1.9) - max(0.5 + w * 1.7, 0.) * 0.16 * smoothstep(0.9, 0., d.r), 0.) * near; let soot = max(d.g * (1. + w * 2.4) - max(0.5 - w * 1.7, 0.) * 0.14 * smoothstep(0.9, 0., d.g), 0.) * near;
      let ed = dust * 0.85; let es = soot * 1.9; ext += ed + es; src += li * (ed * vec3f(.60, .555, .515) * silver + es * vec3f(.040, .038, .043));
      let hot = d.b * (1. + w * 3.0) - max(0.40 - w * 1.3, 0.) * 0.34; if (hot > 0.01) { let eh = min(hot, 1.2) * 1.55 * smoothstep(1.2, 4.5, t); glow = gas(hot, clamp(d.a / max(d.b, 1e-3), 0., 1.)) * eh; ext += eh; }      // thick gas: you see its glowing skin and folds, not through it
    }
    let st = min(ds, end - t + ds * 0.5); let x = exp(-ext * st); if (ext > 1e-5) { S += T * (src + glow) / ext * (1. - x); } T *= x; ds = max(0.5, t * 0.034) * select(1.9, 1., much > 0.004); t += ds;
  }
  return vec4f(min(S, vec3f(90.)), T);
}
// Half as many pixels each way: take the neighbours that lie equally deep, so that edges stay sharp.
@fragment fn over(@builtin(position) fc: vec4f) -> @location(0) vec4f {
  let z = metres(textureLoad(gZ, vec2i(fc.xy), 0)); let h = fc.xy * 0.5 - 0.5; let c = vec2i(floor(h)); let f = h - floor(h); let most = vec2i(F.res.xy * 0.5) - 1; var s = vec4f(0.); var w = 0.;
  for (var k = 0; k < 4; k++) { let o = vec2i(k & 1, k >> 1); let q = clamp(c + o, vec2i(0), most); let zz = metres(textureLoad(gZ, q * 2, 0)); let b = mix(1. - f.x, f.x, f32(o.x)) * mix(1. - f.y, f.y, f32(o.y)) + 0.02; let e = b / (0.004 + abs(min(zz, 900.) - min(z, 900.)) / min(z, 900.)); s += textureLoad(airT, q, 0) * e; w += e; } return s / w;
}
