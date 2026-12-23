@group(1) @binding(0) var gA: texture_2d<f32>;
@group(1) @binding(1) var gN: texture_2d<f32>;
@group(1) @binding(2) var gG: texture_2d<f32>;
@group(1) @binding(3) var gZ: texture_depth_2d;
@group(2) @binding(0) var openT: texture_3d<f32>;                    // how much sky each place sees
@group(2) @binding(1) var voxT: texture_3d<f32>;                     // walls
@group(2) @binding(2) var litT: texture_3d<f32>;                     // light in the air
struct AirView { win: vec4f, k: vec4f };
@group(2) @binding(3) var<uniform> A: AirView;
//#include airgrid
@vertex fn full(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f { return vec4f(f32(i32(i & 1u) * 4 - 1), f32(i32(i >> 1u) * 4 - 1), 0., 1.); }
fn placeAt(uv: vec2f, z: f32) -> vec3f { return F.eye.xyz + rayOf(uv) * metres(z); }
// Rings where drops hit standing water.
fn ripples(p: vec2f, t: f32) -> vec2f { var o = vec2f(0.); for (var k = 0; k < 2; k++) { let q = p * (2.3 + 1.3 * f32(k)) + f32(k) * 5.3; let c = floor(q); let h = hash2(c + f32(k) * 13.); let a = fract(t * (0.9 + 0.5 * h.x) + h.y); let d = fract(q) - 0.5 - (h - 0.5) * 0.45; let r = length(d); o += d / max(r, 1e-3) * sin((r - a * 0.42) * 62.) * smoothstep(0.07, 0., abs(r - a * 0.42)) * (1. - a) * (1. - a); } return o; }

struct Spot { P: vec3f, n: vec3f, alb: vec3f, rough: f32, mirror: bool, kind: u32, me: f32, sky1: f32, far: f32, dist: f32 };
fn spotAt(px: vec2i, ray: vec3f, z: f32) -> Spot {
  var o: Spot; o.far = metres(z); o.P = F.eye.xyz + ray * o.far; o.dist = distance(o.P, F.eye.xyz); let a = textureLoad(gA, px, 0); let n4 = textureLoad(gN, px, 0); let ga = textureLoad(gG, px, 0).a;
  o.n = normalize(n4.xyz * 2. - 1.); o.kind = u32(round(n4.w * 3.)); o.alb = a.rgb; o.rough = a.w; o.mirror = ga >= 1.5; o.me = ga - floor(ga / 2.) * 2.; let hero = o.kind == 3u;
  let op = textureSampleLevel(openT, lin, (o.P + o.n * 1.7 - VO) / (vec3f(VN) * VC), 0.).r; o.sky1 = mix(1., smoothstep(0.02, 0.62, op), inGrid(o.P));                         // how much sky it sees
  if (F.hero.w > 0. && o.kind != 1u) { let up = smoothstep(0.1, 0.75, o.n.y); let w = F.hero.w * smoothstep(0.10, 0.5, o.sky1) * select(mix(0.30, 1., up), 0.35, hero); o.alb *= mix(1., 0.60, w); o.rough = mix(o.rough, min(o.rough, 0.20), w * 0.85);      // rain lies where the sky is open
    if (!hero && up > 0.5) { o.mirror = true; let still = smoothstep(0.22, 0.08, o.rough); if (o.dist < 26. && still > 0.) { let Z = F.px[17]; let calm = select(1., smoothstep(1.5, 6., distance(o.P.xz, Z.xz)), Z.w > 0.5); o.n = normalize(o.n + vec3f(ripples(o.P.xz, F.eye.w), 0.).xzy * 0.16 * still * w * calm * smoothstep(26., 12., o.dist)); } } }
  return o;
}
fn glossOf(s: Spot) -> f32 { return select(0., smoothstep(0.66, 0.05, s.rough), s.mirror); }
