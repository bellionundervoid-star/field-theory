const MAXB = 131072u;
// Layout of the big integer buffer U.
const C_ACTIVE = 0u; const C_FREE = 1u; const C_SLEEP = 2u; const C_STATIC = 3u;
const C_ERASED = 4u; const C_BREAKS = 5u; const C_IMPACT = 6u; const C_MAXV = 7u;
const C_EATEN = 8u; const C_HELD = 9u; const C_NEAR = 10u; const C_SPLITS = 11u;
const C_EVENTS = 12u; const C_BALLKG = 13u; const C_FALLEN = 14u;
const C_LIST = 15u; const C_AIM = 16u;
const U_STATE = 64u;
const U_HITS = 64u + MAXB;
const U_CELL = 64u + 2u * MAXB;
const U_FREE = 64u + 3u * MAXB;
const U_ACT = 64u + 4u * MAXB;
const U_EVT = 64u + 5u * MAXB;      // blocks that just broke, for dust
const U_HEAD = 64u + 6u * MAXB;

// State bits.
const FREE = 0u; const STATIC = 1u; const DYN = 2u; const SLEEP = 3u;
const F_ANCHOR = 8u; const F_BROKEN = 16u; const F_SPLIT = 32u;
const LEVEL_SHIFT = 8u;             // 2 bits: how often it has been split

// Materials.
const M_CONCRETE = 0u; const M_PANEL = 1u; const M_GLASS = 2u; const M_METAL = 3u; const M_ASPHALT = 4u;
const M_PAVING = 5u; const M_SIGN = 6u; const M_WOOD = 7u; const M_LEAF = 8u; const M_SOIL = 9u;
const M_CAR = 10u; const M_TIRE = 11u; const M_CARGLASS = 12u; const M_LAMP = 13u; const M_ROOM = 14u; const M_ROCK = 15u;

fn qrot(q: vec4f, v: vec3f) -> vec3f { let t = 2. * cross(q.xyz, v); return v + q.w * t + cross(q.xyz, t); }
fn qmul(a: vec4f, b: vec4f) -> vec4f { return vec4f(a.w * b.xyz + b.w * a.xyz + cross(a.xyz, b.xyz), a.w * b.w - dot(a.xyz, b.xyz)); }
fn qconj(q: vec4f) -> vec4f { return vec4f(-q.xyz, q.w); }
fn qmat(q: vec4f) -> mat3x3f {
  let x = q.x; let y = q.y; let z = q.z; let w = q.w;
  return mat3x3f(
    vec3f(1. - 2. * (y * y + z * z), 2. * (x * y + w * z), 2. * (x * z - w * y)),
    vec3f(2. * (x * y - w * z), 1. - 2. * (x * x + z * z), 2. * (y * z + w * x)),
    vec3f(2. * (x * z + w * y), 2. * (y * z - w * x), 1. - 2. * (x * x + y * y)));
}
fn pcg(v: u32) -> u32 { let s = v * 747796405u + 2891336453u; let w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (w >> 22u) ^ w; }
fn rand(a: u32, b: u32) -> f32 { return f32(pcg(a ^ pcg(b * 0x9e3779b9u + 17u)) >> 8u) / 16777216.; }
fn rand3(a: u32, b: u32) -> vec3f { return vec3f(rand(a, b), rand(a, b + 101u), rand(a, b + 211u)); }
// How much of a flying piece is drawn. While Blue is out, nothing hangs in front of the lens or blocks the view of the ball: such pieces shrink away.
fn opened(p: vec3f, r: f32, id: u32, speed: f32) -> f32 {
  let gap = distance(p, F.eye.xyz); let lens = min(select(1., smoothstep(0.15 + 0.6 * r, 0.45 + r, gap), r < 1.2), mix(1., smoothstep(0.5 + r, 1.6 + 3.6 * r, gap), smoothstep(2.5, 8., speed))); let W = F.px[0]; let Z = F.px[17]; let hero = Z.xyz - F.eye.xyz; let H = length(hero); if (Z.w > 0. && H > 1.6) { let q = p - F.eye.xyz; let t = dot(q, hero) / H; if (t > -r && t < H - 0.3) { let x = length(q - hero / H * t) - r * 0.7 - 0.25 - 0.5 * max(t, 0.) / H; let s = mix(1., smoothstep(0., 0.6, x), Z.w); if (s < 1.) { return min(s, lens); } } }      // and nothing frozen in the air hides you
  if (W.w <= 0.) { return lens; } let d = p - F.eye.xyz; let far = length(d); let near = smoothstep(1.2, 1.7 + 4.5 * r, far - r); let S = W.xyz - F.eye.xyz; let D = max(length(S), 0.1); let t = dot(d, S) / D; let R = F.px[2].w; if (t > D - R * 1.25 - 0.5 && t < D + 0.15 * R) { let y = length(d - S / D * t) / max(R, 0.1); return near * select(1., smoothstep(0.45, 0.95, y), y < 0.95 && rand(id, 98u) < 0.72); } if (t < 0. || t > D - R * 1.25 - 0.5) { return near; }      // the shell of rubble opens toward you
  let x = length(d - S / D * t) - r * 0.8 - (R * 1.10 + 0.8) * t / D; let few = step(rand(id, 97u), 0.10) * step(r, 0.8) * smoothstep(0.35, 0.55, t / D); return near * max(smoothstep(0., 0.4 + 0.07 * t, x), few);
}
