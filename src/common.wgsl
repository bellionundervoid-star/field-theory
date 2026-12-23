// ---------- shared by every compute shader ----------
const MAXB = 131072u;          // most blocks that can exist
const MAXA = 65536u;           // most blocks that can collide at once
const K = 24u;                 // collision candidates per block
const NONE = 0xffffffffu;
const SORTED = MAXA * 6u;      // where the sorted blocks start in the candidate buffer

// Layout of the big integer buffer U.
const C_ACTIVE = 0u; const C_FREE = 1u; const C_SLEEP = 2u; const C_STATIC = 3u;
const C_ERASED = 4u; const C_BREAKS = 5u; const C_IMPACT = 6u; const C_MAXV = 7u;
const C_EATEN = 8u; const C_HELD = 9u; const C_NEAR = 10u; const C_SPLITS = 11u;
const C_EVENTS = 12u; const C_BALLKG = 13u; const C_FALLEN = 14u;
const C_LIST = 15u; const C_AIM = 16u; const C_LOUD = 17u;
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

// density kg/m3 (hollow things use their average density)
const DENS = array<f32, 16>(2400., 1800., 2500., 700., 2300., 2400., 300., 650., 45., 1800., 190., 300., 260., 500., 260., 2600.);
// acceleration that tears a fixed block loose, m/s2
const RIP = array<f32, 16>(135., 62., 22., 60., 170., 150., 26., 48., 18., 210., 6., 6., 6., 30., 34., 1e9);
// blast impulse per area that tears a fixed block loose, Pa s
const BLAST = array<f32, 16>(9000., 3000., 50., 2500., 11000., 9500., 700., 2600., 300., 14000., 100., 100., 60., 900., 900., 1e9);
// momentum that knocks a fixed block loose, N s
const KNOCK = array<f32, 16>(11000., 3200., 60., 1800., 60000., 50000., 500., 2600., 60., 1e6, 50., 50., 20., 500., 700., 1e9);
// speed change that shatters a moving block, m/s
const SHATTER = array<f32, 16>(6.5, 5.0, 1.6, 1e9, 7.0, 6.0, 5.0, 14., 1e9, 3.5, 1e9, 1e9, 2.0, 5.0, 5.0, 9.0);
// how far a bond stretches (m) and bends (rad) before it snaps
const STRETCH = array<f32, 16>(0.035, 0.03, 0.008, 0.16, 0.03, 0.03, 0.08, 0.12, 0.25, 0.03, 0.28, 0.20, 0.03, 0.06, 0.05, 0.05);
const BEND = array<f32, 16>(0.07, 0.06, 0.02, 0.5, 0.06, 0.06, 0.2, 0.3, 0.8, 0.06, 0.6, 0.6, 0.06, 0.2, 0.12, 0.1);
const FRICTION = array<f32, 16>(0.65, 0.6, 0.35, 0.45, 0.8, 0.7, 0.45, 0.6, 0.5, 0.7, 0.4, 0.8, 0.35, 0.45, 0.5, 0.65);

struct Params {
  dt: f32, h: f32, time: f32, frame: u32,
  grav: vec4f,        // xyz, bedrock height
  blueP: vec4f,       // centre, GM
  blueQ: vec4f,       // softening, swirl, horizon radius, on
  blueA: vec4f,       // spin axis, how easily it tears things loose
  hold: vec4f,         // Infinity: centre, on
  holdR: vec4f,        // space that always stays free, where it begins, air: 1/2 density x drag, how many pieces move
  cutA: vec4f,       // Purple this frame: from, radius
  cutB: vec4f,       // to, on
  blastC: array<vec4f, 4>,   // blasts: centre, on
  blastR: array<vec4f, 4>,   // front radius last frame, now, impulse per area, _
  gmin: vec4f,        // grid corner, 1 / cell size
  gdim: vec4u,        // grid size, number of block slots in use
  cap: vec4f,         // player: feet, radius
  capV: vec4f,        // player velocity, height
  misc: vec4f,        // support limit, compressive strength (Pa), edge of the paved area, reach of the list for the player
  ray: vec4f,         // where the player aims: from, longest distance
  rayD: vec4f,        // direction, shortest distance
  snd: vec4f,         // how hard a hit has to be to be heard on its own
};
@group(0) @binding(0) var<uniform> P: Params;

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
