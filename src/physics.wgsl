//#include common
@group(0) @binding(1) var<storage, read_write> pose: array<vec4f>;   // position + 1/mass, rotation
@group(0) @binding(2) var<storage, read_write> prev: array<vec4f>;   // the same at the start of the substep
@group(0) @binding(3) var<storage, read_write> vel: array<vec4f>;    // velocity + heat, spin + rest timer
@group(0) @binding(4) var<storage, read_write> info: array<vec4f>;   // place in the intact building + seed, half size + material bits
@group(0) @binding(5) var<storage, read_write> bonds: array<u32>;    // 8 neighbours per block, index + 1
@group(0) @binding(6) var<storage, read_write> delta: array<vec4f>;  // corrections found in this iteration: move, turn, speed, spin
@group(0) @binding(7) var<storage, read_write> cand: array<vec4u>;   // collision candidates, then all blocks sorted by grid cell
@group(0) @binding(8) var<storage, read_write> stru: array<vec4f>;   // distance to the ground through the structure, load, share, stress
@group(0) @binding(9) var<storage, read_write> U: array<atomic<u32>>;
@group(1) @binding(0) var<storage, read_write> outb: array<u32>;    // sizes for indirect dispatch, or the list for the player

fn matOf(i: u32) -> u32 { return bitcast<u32>(info[2u * i + 1u].w) & 15u; }
fn massOf(e: vec3f, m: u32) -> f32 { return 8. * e.x * e.y * e.z * DENS[m]; }
// 1/inertia of a box. Very thin boxes are treated as a little thicker, which keeps them calm.
fn invInertia(e: vec3f, im: f32) -> vec3f { let s = max(e * e, vec3f(0.012)); return 3. * im / vec3f(s.y + s.z, s.x + s.z, s.x + s.y); }
fn cellOf(p: vec3f) -> vec3i { return clamp(vec3i(floor((p - P.gmin.xyz) * P.gmin.w)), vec3i(0), vec3i(P.gdim.xyz) - 1); }
fn cellIdx(c: vec3i) -> u32 { return u32(c.x) + P.gdim.x * (u32(c.z) + P.gdim.z * u32(c.y)); }
fn floorAt(p: vec3f) -> f32 { return select(P.grav.w, 0., max(abs(p.x), abs(p.z)) > P.misc.z); }

// Gravity of Blue: GM/r2, softened at the core so that the numbers stay finite.
fn bluePull(p: vec3f) -> vec3f {
  let d = P.blueP.xyz - p; let r2 = dot(d, d) + P.blueQ.x * P.blueQ.x;
  let g = d * (P.blueP.w / (r2 * sqrt(r2)));
  return g + cross(P.blueA.xyz, g) * P.blueQ.y;
}
// Infinity. What counts is the space left between your body (an upright line) and the nearest point on the SURFACE of a piece, however long or crooked it is.
struct Gap { n: vec3f, d: f32 };                               // n: from the body to that point, d: how far it is from the line
fn gapTo(p: vec3f, q: vec4f, e: vec3f) -> Gap {
  let qi = qconj(q); var s = clamp(p.y - P.hold.y, -0.62, 0.62); var x = p;
  for (var k = 0; k < 4; k++) { x = p + qrot(q, clamp(qrot(qi, P.hold.xyz + vec3f(0., s, 0.) - p), -e, e)); s = clamp(x.y - P.hold.y, -0.62, 0.62); }
  let v = x - P.hold.xyz - vec3f(0., s, 0.); let d = length(v); var o: Gap; o.d = d;
  if (d > 1e-3) { o.n = v / d; } else { o.n = normalize((p - P.hold.xyz) * vec3f(1., 0.4, 1.) + vec3f(1e-3, 2e-3, 0.)); } return o;
}
// How fast time runs that close to you. With the square, the space left shrinks like 1 / (1 + vt/L): always closer, never there, and it slows to a halt well before it is near.
fn holdRate(d: f32) -> f32 { let s = clamp((d - P.holdR.x) / (P.holdR.y - P.holdR.x), 0., 1.); return s * s; }
// Close to Blue everything becomes part of one ball of rubble. Inside it, pieces are held by the pull and not by each other.
fn inBall(p: vec3f) -> bool { return P.blueQ.w > 0.1 && distance(p, P.blueP.xyz) < P.blueQ.z * 1.35 + 0.5; }
fn seatOf(i: u32) -> f32 { return 0.52 + 0.52 * sqrt(rand(i, 91u)); }                             // which layer of the ball a piece settles in
fn cutBonds(i: u32, chance: f32) {
  for (var k = 0u; k < 8u; k++) {
    let b = bonds[8u * i + k];
    if (b != 0u && rand(min(i + 1u, b), max(i + 1u, b)) < chance) { bonds[8u * i + k] = 0u; }   // both ends draw the same number
  }
}

// ---------- 0. start of a step ----------
@compute @workgroup_size(1) fn reset() {
  atomicStore(&U[C_ACTIVE], 0u); atomicStore(&U[C_SLEEP], 0u); atomicStore(&U[C_STATIC], 0u);
  atomicStore(&U[C_IMPACT], 0u); atomicStore(&U[C_MAXV], 0u); atomicStore(&U[C_HELD], 0u); atomicStore(&U[C_NEAR], NONE);
  atomicStore(&U[C_EVENTS], 0u); atomicStore(&U[C_BALLKG], 0u); atomicStore(&U[C_LIST], 0u); atomicStore(&U[C_AIM], NONE); atomicStore(&U[C_LOUD], 0u);
}

// ---------- 1. what tears blocks loose, wakes them up or erases them ----------
@compute @workgroup_size(256) fn activate(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x; if (i >= P.gdim.w) { return; }
  var s = atomicLoad(&U[U_STATE + i]); let m = s & 7u; if (m == FREE) { return; }
  let hit = f32(atomicExchange(&U[U_HITS + i], 0u));
  let p = pose[2u * i].xyz; let meta4 = info[2u * i + 1u]; let e = meta4.xyz; let mt = bitcast<u32>(meta4.w) & 15u;
  let mass = massOf(e, mt); let r = length(e); let face = 4. * max(e.x * e.y, max(e.y * e.z, e.x * e.z));
  let rnd = rand(i, P.frame); let me = rand(i, 7u);
  var push = vec3f(0.); var loose = false; var cut = 0.; var split = false; var heat = 0.;

  if (P.cutB.w > 0.5) {                                   // Purple erases what it touches
    let ab = P.cutB.xyz - P.cutA.xyz; let t = clamp(dot(p - P.cutA.xyz, ab) / max(dot(ab, ab), 1e-6), 0., 1.);
    let q = P.cutA.xyz + ab * t; let d = distance(p, q); let R = P.cutA.w;
    if (d < R + 0.25 * r) {
      atomicStore(&U[U_STATE + i], FREE); pose[2u * i].w = 0.;
      for (var k = 0u; k < 8u; k++) { bonds[8u * i + k] = 0u; }
      atomicAdd(&U[C_ERASED], u32(mass)); atomicStore(&U[U_EVT + (atomicAdd(&U[C_EVENTS], 1u) & 4095u)], i | 0x40000000u);           // it goes up in violet embers
      atomicStore(&U[U_FREE + atomicAdd(&U[C_FREE], 1u)], i); return;
    }
    if (d < R + 1.2 + r && mt != M_SOIL) {                   // the edge of the cut glows and crumbles
      heat = 1.; if (me < 0.6) { loose = true; cut = 0.8; split = me < 0.35; push = normalize(q - p) * (2. + 3. * rnd) + vec3f(0., 2., 0.); }
    } else if (d < R + 7. && m != STATIC) { push = normalize(q - p) * 3.; loose = true; }
  }
  for (var k = 0u; k < 4u; k++) {                          // a blast front passes
    if (P.blastC[k].w < 0.5) { continue; }
    let d = p - P.blastC[k].xyz; let dist = length(d);
    if (dist < P.blastR[k].x || dist >= P.blastR[k].y) { continue; }
    let J = P.blastR[k].z * (P.blastR[k].y + 1.2) / (dist + 1.2); let lim = BLAST[mt] * (0.75 + 0.5 * me);
    if (m == STATIC && J < lim) { continue; }
    if (mt == M_SOIL && d.y < 0. && dist > 4.) { continue; }
    let dir = (d + vec3f(0., 0.18 * dist, 0.)) / max(dist, 0.5);
    if (m == STATIC && mt == M_GLASS && me < select(0.62, 0.93, distance(p, P.cap.xyz) > 22.)) {       // most panes burst straight into glitter
      vel[2u * i] = vec4f(dir * min(J * face / mass, 40.), 0.); atomicStore(&U[U_EVT + (atomicAdd(&U[C_EVENTS], 1u) & 4095u)], i); atomicStore(&U[U_STATE + i], FREE); for (var b = 0u; b < 8u; b++) { bonds[8u * i + b] = 0u; } atomicStore(&U[U_FREE + atomicAdd(&U[C_FREE], 1u)], i); return;
    }
    push += dir * min(J * face / mass, 75.) * (0.75 + 0.5 * rnd);
    loose = true; cut = max(cut, clamp(0.35 * J / lim, 0.15, 0.97)); split = split || (J > 1.6 * lim * (0.6 + me) && (mt != M_GLASS || rand(i, 57u) < 0.25 + 9. / (4. + 0.012 * dot(p - P.cap.xyz, p - P.cap.xyz))));
    if (dist < 5.) { heat = max(heat, 0.8); }
  }
  if (P.blueQ.w > 0.5) {                                   // Blue
    let a = length(bluePull(p)); let lim = RIP[mt] * (0.7 + 0.6 * me) / P.blueA.w; let dw = distance(p, P.blueP.xyz); let R = P.blueQ.z;
    if (m == STATIC) { if (dw < R + 0.8 + r && rnd < 0.4) { loose = true; cut = 1.; } else if (a > lim && rnd < 0.035 * P.blastR[0].w * min(a / lim, 3.)) { loose = true; cut = max(cut, clamp(0.5 * a / lim, 0.3, 0.98)); } }
    else if (m == SLEEP && a > 7.) { loose = true; }
    if (m == DYN && dw < R + 7. && rnd < 0.05) { cut = 1.; if (max(e.x, max(e.y, e.z)) > 0.24 + 0.17 * R) { split = true; } }
  }
  if (m == STATIC && hit > KNOCK[mt] * (0.6 + 0.8 * me)) { loose = true; cut = max(cut, clamp(hit / KNOCK[mt] * 0.35, 0.3, 1.)); split = split || hit > 2.5 * KNOCK[mt]; }
  if (m == SLEEP && hit > mass * 0.3) { loose = true; }
  if (m == DYN && hit > mass * SHATTER[mt] * (0.7 + 0.6 * me)) { split = true; cut = 1.; }
  if (m == STATIC && P.misc.x > 0.) {                      // the structure can't hold it any more
    let q = stru[i];
    if (q.x > delta[4u * i + 3u].w + P.misc.x) { loose = true; cut = max(cut, 0.22); atomicAdd(&U[C_FALLEN], 1u); }
    else if (q.w > 1.) { loose = true; cut = 1.; split = true; atomicAdd(&U[C_FALLEN], 1u); }
  }

  if (loose && m != DYN) {
    s = (s & ~7u) | DYN; s |= F_BROKEN; delta[4u * i].w = 0.;
    pose[2u * i].w = 1. / mass; vel[2u * i] = vec4f(push, heat);
    vel[2u * i + 1u] = vec4f((rand3(i, P.frame) - 0.5) * min(length(push), 12.) * 0.5, 0.);
    if (m == STATIC) { atomicStore(&U[U_EVT + (atomicAdd(&U[C_EVENTS], 1u) & 4095u)], i); }
  } else if (m == DYN) {
    vel[2u * i] = vec4f(vel[2u * i].xyz + push, max(vel[2u * i].w * exp(-P.dt * 0.55), heat));
    if (dot(push, push) > 1.) { vel[2u * i + 1u] = vec4f(vel[2u * i + 1u].xyz + (rand3(i, P.frame) - 0.5) * min(length(push), 16.) * 0.5, 0.); }
  } else if (heat > 0.) { vel[2u * i].w = heat; } else if (vel[2u * i].w > 0.002) { vel[2u * i].w *= exp(-P.dt * 0.4); }
  if (mt == M_LEAF && (s & 7u) == DYN && rnd < 0.045) {                                 // torn leaves scatter into petals
    atomicStore(&U[U_EVT + (atomicAdd(&U[C_EVENTS], 1u) & 4095u)], i); atomicStore(&U[U_STATE + i], FREE); pose[2u * i].w = 0.; for (var b = 0u; b < 8u; b++) { bonds[8u * i + b] = 0u; } atomicStore(&U[U_FREE + atomicAdd(&U[C_FREE], 1u)], i); return;
  }
  if (cut > 0.) { cutBonds(i, cut); }
  if (split && (s & 7u) == DYN) { s |= F_SPLIT; }

  // When the pool runs low, small rubble that nobody is moving quietly disappears.
  if (m == SLEEP && ((s >> LEVEL_SHIFT) & 3u) >= 1u && atomicLoad(&U[C_FREE]) < 24000u && rnd < 0.004 && distance(p, P.cap.xyz) > 14.) {
    s = FREE; pose[2u * i].w = 0.; atomicStore(&U[U_FREE + atomicAdd(&U[C_FREE], 1u)], i);
  }
  if (p.y < -30. || max(abs(p.x), abs(p.z)) > 150.) { s = FREE; pose[2u * i].w = 0.; atomicStore(&U[U_FREE + atomicAdd(&U[C_FREE], 1u)], i); }
  atomicStore(&U[U_STATE + i], s);
}

// ---------- 2. shattering: one block becomes up to eight ----------
@compute @workgroup_size(64) fn shatter(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x; if (i >= P.gdim.w) { return; }
  let s0 = atomicLoad(&U[U_STATE + i]); if ((s0 & F_SPLIT) == 0u) { return; }
  { let left = atomicLoad(&U[C_FREE]); let away = distance(pose[2u * i].xyz, P.cap.xyz); if (left < 22000u && left < MAXB && away > 12. + f32(left) * 0.0022) { atomicStore(&U[U_STATE + i], s0 & ~F_SPLIT); return; } }         // keep some pieces in reserve for what happens close by
  let level = (s0 >> LEVEL_SHIFT) & 3u; let base = (s0 & ~(F_SPLIT | (3u << LEVEL_SHIFT))) | F_BROKEN;
  let e = info[2u * i + 1u].xyz; let bits = info[2u * i + 1u].w; let mt = bitcast<u32>(bits) & 15u;
  let least = select(0.24, 0.15, mt == M_GLASS || mt == M_CARGLASS);
  let ax = vec3<bool>(e.x > least, e.y > least, e.z > least);
  let n = 1u << (u32(ax.x) + u32(ax.y) + u32(ax.z));
  let busy = P.holdR.w; if (level >= 2u || n == 1u || (busy > 22000. && level >= 1u && (busy > 32000. || distance(pose[2u * i].xyz, P.cap.xyz) > 15.)) || busy > 46000.) { atomicStore(&U[U_STATE + i], s0 & ~F_SPLIT); return; }
  let have = atomicSub(&U[C_FREE], n - 1u);
  if (have < n - 1u || have > MAXB) { atomicAdd(&U[C_FREE], n - 1u); atomicStore(&U[U_STATE + i], s0 & ~F_SPLIT); return; }
  let cutAt = select(vec3f(1.), 0.34 + 0.32 * rand3(i, 31u + level), ax);          // where each axis is cut
  let p = pose[2u * i].xyz; let q = pose[2u * i + 1u]; let v = vel[2u * i]; let w = vel[2u * i + 1u].xyz; let rest = info[2u * i];
  for (var c = 0u; c < n; c++) {
    var bit = c; var side = vec3f(0.);
    if (ax.x) { side.x = f32(bit & 1u); bit >>= 1u; }
    if (ax.y) { side.y = f32(bit & 1u); bit >>= 1u; }
    if (ax.z) { side.z = f32(bit & 1u); }
    let lo = mix(vec3f(0.), cutAt, side); let hi = mix(cutAt, vec3f(1.), side);
    let hi2 = select(vec3f(1.), hi, ax); let lo2 = select(vec3f(0.), lo, ax);
    let ne = e * (hi2 - lo2); let off = e * (hi2 + lo2 - 1.);
    var j = i; if (c > 0u) { j = atomicLoad(&U[U_FREE + have - c]); }
    let arm = qrot(q, off); let im = 1. / massOf(ne, mt);
    pose[2u * j] = vec4f(p + arm, im); pose[2u * j + 1u] = q; prev[2u * j] = vec4f(p + arm, 1.); prev[2u * j + 1u] = q;
    let jolt = (rand3(j, P.frame + c) - 0.5) * 1.6 + normalize(arm + vec3f(1e-4)) * 0.7;
    vel[2u * j] = vec4f(v.xyz + cross(w, arm) + jolt, v.w); vel[2u * j + 1u] = vec4f(w + (rand3(j, P.frame + 5u) - 0.5) * 5., 0.);
    info[2u * j] = vec4f(rest.xyz + off, rest.w); info[2u * j + 1u] = vec4f(ne, bits);
    stru[j] = vec4f(0.); delta[4u * j].w = 0.;
    for (var k = 0u; k < 8u; k++) { bonds[8u * j + k] = 0u; }
    atomicStore(&U[U_HITS + j], 0u);
    atomicStore(&U[U_STATE + j], base | ((level + 1u) << LEVEL_SHIFT));
  }
  atomicAdd(&U[C_SPLITS], 1u);
  atomicStore(&U[U_EVT + (atomicAdd(&U[C_EVENTS], 1u) & 4095u)], i);
}

// ---------- 3. sorted grid and list of moving blocks ----------
fn cells() -> u32 { return P.gdim.x * P.gdim.y * P.gdim.z; }
@compute @workgroup_size(256) fn count(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x; if (i >= P.gdim.w) { return; }
  let m = atomicLoad(&U[U_STATE + i]) & 7u; if (m == FREE) { return; }
  let c = cellIdx(cellOf(pose[2u * i].xyz)); atomicStore(&U[U_CELL + i], c); atomicAdd(&U[U_HEAD + c], 1u);
  if (m == DYN) { atomicStore(&U[U_ACT + atomicAdd(&U[C_ACTIVE], 1u)], i); }
  else if (m == SLEEP) { atomicAdd(&U[C_SLEEP], 1u); } else { atomicAdd(&U[C_STATIC], 1u); }
}
@compute @workgroup_size(64) fn sum1(@builtin(global_invocation_id) g: vec3u) {          // running totals inside each group of 256 cells
  let n = cells(); if (g.x * 256u >= n) { return; }
  var run = 0u; for (var c = g.x * 256u; c < min(n, g.x * 256u + 256u); c++) { let k = atomicLoad(&U[U_HEAD + c]); atomicStore(&U[U_HEAD + c], run); run += k; }
  atomicStore(&U[U_HEAD + n + g.x], run);
}
@compute @workgroup_size(1) fn sum2() {                                                 // and over the groups
  let n = cells(); var run = 0u; for (var b = 0u; b * 256u < n; b++) { let k = atomicLoad(&U[U_HEAD + n + b]); atomicStore(&U[U_HEAD + n + b], run); run += k; }
}
@compute @workgroup_size(256) fn scatter(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x; if (i >= P.gdim.w) { return; }
  let m = atomicLoad(&U[U_STATE + i]) & 7u; if (m == FREE) { return; }
  let c = atomicLoad(&U[U_CELL + i]); let slot = atomicLoad(&U[U_HEAD + cells() + (c >> 8u)]) + atomicAdd(&U[U_HEAD + c], 1u);
  var r = length(info[2u * i + 1u].xyz); if (m == DYN) { r += length(vel[2u * i].xyz) * P.dt; }
  cand[SORTED + slot] = vec4u(bitcast<vec3u>(pose[2u * i].xyz), i | (min(u32(ceil(r * 8192.)), 32767u) << 17u));
}
fn cellStart(c: u32) -> u32 { var s = atomicLoad(&U[U_HEAD + cells() + (c >> 8u)]); if ((c & 255u) != 0u) { s += atomicLoad(&U[U_HEAD + c - 1u]); } return s; }
fn cellEnd(c: u32) -> u32 { return atomicLoad(&U[U_HEAD + cells() + (c >> 8u)]) + atomicLoad(&U[U_HEAD + c]); }
@compute @workgroup_size(1) fn sizes() {
  let n = atomicLoad(&U[C_ACTIVE]);
  outb[0] = (n + 63u) / 64u; outb[1] = 1u; outb[2] = 1u;
}

// ---------- 4. who could touch whom this frame ----------
@compute @workgroup_size(64) fn broad(@builtin(global_invocation_id) g: vec3u) {
  let a = g.x; if (a >= min(atomicLoad(&U[C_ACTIVE]), MAXA)) { return; }
  let i = atomicLoad(&U[U_ACT + a]); let p = pose[2u * i].xyz; if (inBall(p)) { cand[a * 6u] = vec4u(NONE); return; }
  let qi = pose[2u * i + 1u]; let Ri = qmat(qi); let ei = info[2u * i + 1u].xyz; let home = info[2u * i];
  let slack = 0.02 + length(vel[2u * i].xyz) * P.dt;
  let hi = abs(Ri[0]) * ei.x + abs(Ri[1]) * ei.y + abs(Ri[2]) * ei.z + slack; let ri = length(ei) + slack;
  let c0 = cellOf(p - hi - vec3f(1.82)); let c1 = cellOf(p + hi + vec3f(1.82));
  var n = 0u;
  for (var y = c0.y; y <= c1.y; y++) { for (var z = c0.z; z <= c1.z; z++) {
    let end = cellEnd(cellIdx(vec3i(c1.x, y, z)));             // cells next to each other along x are one stretch of the sorted list
    for (var t = cellStart(cellIdx(vec3i(c0.x, y, z))); t < end; t++) {
      let o = cand[SORTED + t]; let d = bitcast<vec3f>(o.xyz) - p; let rs = ri + f32(o.w >> 17u) / 8192.; let d2 = dot(d, d);
      if (d2 > rs * rs) { continue; }
      let j = o.w & 0x1ffffu; if (j == i || (inBall(p + d) && pose[2u * j].w > 0.)) { continue; }
      let qj = pose[2u * j + 1u]; let Rj = qmat(qj); let ej = info[2u * j + 1u].xyz;
      let hj = abs(Rj[0]) * ej.x + abs(Rj[1]) * ej.y + abs(Rj[2]) * ej.z + max(f32(o.w >> 17u) / 8192. - length(ej), 0.);
      if (any(abs(d) > hi + hj)) { continue; }
      let hj4 = info[2u * j];                                  // same structure and still in place next to each other: nothing to collide
      if (hj4.w == home.w) { let dr = hj4.xyz - home.xyz; if (distance(qrot(qi, dr), d) < 0.05 && distance(qrot(qj, dr), d) < 0.05) { continue; } }
      if (n < K) { cand[a * 6u + (n >> 2u)][n & 3u] = j; n++; }
      else { let w = pcg(i ^ (j * 31u)) % K; let od = pose[2u * cand[a * 6u + (w >> 2u)][w & 3u]].xyz - p; if (d2 < dot(od, od)) { cand[a * 6u + (w >> 2u)][w & 3u] = j; } }   // full: closer ones win
    }
  } }
  if (n < K) { cand[a * 6u + (n >> 2u)][n & 3u] = NONE; }
}

// ---------- 5. one substep: move, then correct ----------
@compute @workgroup_size(64) fn integrate(@builtin(global_invocation_id) g: vec3u) {
  let a = g.x; if (a >= atomicLoad(&U[C_ACTIVE])) { return; }
  let i = atomicLoad(&U[U_ACT + a]); let h = P.h;
  let p4 = pose[2u * i]; if (p4.w == 0.) { return; }
  var p = p4.xyz; var q = pose[2u * i + 1u]; var v = vel[2u * i].xyz; var w = vel[2u * i + 1u].xyz;
  let e = info[2u * i + 1u].xyz; var rate = 1.; var gap: Gap; let held = P.hold.w > 0.5 && distance(p, P.hold.xyz) < P.holdR.y + 1. + length(e); if (held) { gap = gapTo(p, q, e); rate = holdRate(gap.d); }
  var acc = P.grav.xyz;
  if (P.blueQ.w > 0.5) {
    let o = p - P.blueP.xyz; let r = length(o); let R = P.blueQ.z; let Vb = vec3f(P.blastR[1].w, P.blastR[2].w, P.blastR[3].w); let ball = 1. - smoothstep(R * 1.12, R * 1.7 + 1., r);
    acc = mix(acc + bluePull(p), vec3f(0.), ball); v = Vb + (v - Vb) * exp(-h * 1.3 * (1. - smoothstep(R + 1., R + 9., r)));         // things grind together near the core
    if (ball > 0.) {                                           // seated: it keeps its layer, turns with the ball and travels with it
      let spin = normalize(P.blueA.xyz + (rand3(i, 92u) - 0.5) * 0.8); let want = Vb + cross(spin, o) * (0.7 + 0.9 * rand(i, 93u)) + o / max(r, 0.05) * clamp((R * seatOf(i) - r) * 7., -28., 28.); v = mix(v, want, (1. - exp(-h * 10.)) * ball);
      // slabs turn their flat side outward, so they close up into a shell. A few stay crossways and stick out
      let flatAxis = select(select(vec3f(0., 0., 1.), vec3f(0., 1., 0.), e.y <= e.z), vec3f(1., 0., 0.), e.x <= min(e.y, e.z)); let out1 = o / max(r, 0.05); var fa = qrot(q, flatAxis); fa *= select(-1., 1., dot(fa, out1) >= 0.); let lay = step(rand(i, 94u), 0.84); w = mix(w, cross(fa, out1) * 7. * lay + cross(out1, spin) * 0.2, (1. - exp(-h * 7.)) * ball);
    }
  }
  let speed = length(v); let faceM = 4. * (e.x * e.y + e.y * e.z + e.x * e.z) / 3.;
  acc -= v * speed * P.holdR.z * faceM * p4.w;                  // air drag, 1/2 rho Cd A
  prev[2u * i] = vec4f(p, floor(delta[4u * i].w) + 0.999 * rate); prev[2u * i + 1u] = q;   // also remembers how many contacts it had
  v += acc * h * rate;
  let sp = length(v); if (sp > 85.) { v *= 85. / sp; }
  p += v * h * rate;
  let wl = length(w); if (wl > 26.) { w *= 26. / wl; }
  q = normalize(q + 0.5 * h * rate * qmul(vec4f(w, 0.), q));
  if (held) { p += gap.n * max(dot(P.capV.xyz, gap.n), 0.) * h * (1. - rate); }      // walk toward it, and the space between you moves it along
  pose[2u * i] = vec4f(p, p4.w); pose[2u * i + 1u] = q; vel[2u * i] = vec4f(v, vel[2u * i].w); vel[2u * i + 1u] = vec4f(w, vel[2u * i + 1u].w);
}

// One body as a contact sees it. s: into how many shares its mass is split, one per contact (keeps momentum and never overshoots).
struct Body { p: vec3f, R: mat3x3f, im: f32, iI: vec3f, s: f32, went: vec3f, turn: vec3f };                   // went, turn: since the start of this substep
fn turned(q: vec4f, q0: vec4f) -> vec3f { let d = qmul(q, qconj(q0)); return 2. * d.xyz * select(-1., 1., d.w >= 0.); }
struct Push { dp: vec3f, dth: vec3f, dv: vec3f, dw: vec3f, imp: f32, hit: f32 };                            // imp: all of the push, hit: only the part that stopped something
fn shares(n: f32) -> f32 { return max(1., 0.7 * n); }
// How easily a body gives way at arm r in direction n.
fn give(B: Body, r: vec3f, n: vec3f) -> f32 { let c = cross(r, n) * B.R; return B.s * (B.im + dot(c * c, B.iI)); }
// One contact point x with normal n (pushes A away from B). It mirrors itself when B looks at A.
fn touch(x: vec3f, n: vec3f, depth: f32, mu: f32, A: Body, B: Body) -> Push {
  let ra = x - A.p; let rb = x - B.p; let moved = A.went + cross(A.turn, ra) - B.went - cross(B.turn, rb);    // how the surfaces moved past each other
  let dn = dot(moved, n); let near = max(-dn, 0.); let d = max(depth - 0.002, 0.); let wn = give(A, ra, n) + give(B, rb, n) + 1e-9;
  let lam = min(d, near + 1.0 * P.h) / wn;                      // stops the approach and carries weight
  let ease = min(d, near + 2.5 * P.h) / wn - lam;               // extra unsticking that adds no speed
  var J = n * lam; let st = moved - dn * n; let sl = length(st);
  if (sl > 1e-7) { let t = st / sl; J -= t * min(mu * lam, sl / (give(A, ra, t) + give(B, rb, t) + 1e-9)); }
  var o: Push; let Jp = J + n * ease;
  o.dp = Jp * A.im; o.dth = A.R * (A.iI * (cross(ra, Jp) * A.R)); o.dv = J * (A.im / P.h); o.dw = A.R * (A.iI * (cross(ra, J) * A.R)) / P.h; o.imp = lam / P.h; o.hit = min(d, near) / wn / P.h; return o;
}

struct Hit { x: vec3f, depth: f32, n: vec3f, r1: f32, t1: vec3f, r2: f32, t2: vec3f };                       // depth 0: no contact. n pushes box 1 away from box 2
const PAD = 0.012;                                             // thin soft skin, so the pressure moves smoothly when a box tips
fn turnTo(v: vec3f, a: u32) -> vec3f { return select(select(v, v.zxy, a == 1u), v.yzx, a == 0u); }           // reorders so that axis a comes last
fn pick(a: vec3f, b: vec3f, c: vec3f, k: u32) -> vec3f { return select(select(c, b, k == 1u), a, k == 0u); }
fn boxes(p1: vec3f, R1: mat3x3f, e1: vec3f, p2: vec3f, R2: mat3x3f, e2: vec3f) -> Hit {
  var o: Hit; o.depth = 0.;
  let d = p2 - p1; let d1 = d * R1; let d2 = d * R2; let C = transpose(R1) * R2;                             // C: axes of 2 seen from 1
  let aC = mat3x3f(abs(C[0]), abs(C[1]), abs(C[2]));
  let o1 = e1 + aC * e2 - abs(d1); let o2 = e2 + e1 * aC - abs(d2);
  let m1 = min(o1.x, min(o1.y, o1.z)); let m2 = min(o2.x, min(o2.y, o2.z));
  if (m1 <= 0. || m2 <= 0.) { return o; }                                                                    // separating axis test
  // R owns the face that is hit, I is the other box. Everything below is seen from R, with the hit axis last.
  let first = m1 <= m2 + 1e-4; let best = select(m2, m1, first); let oo = select(o2, o1, first);
  let ax = select(select(2u, 1u, oo.y <= best), 0u, oo.x <= best);
  let eR = turnTo(select(e2, e1, first), ax); let off = turnTo(select(-d2, d1, first), ax); let s = select(-1., 1., off.z >= 0.);
  let Ct = transpose(C); let c0 = turnTo(select(Ct[0], C[0], first), ax); let c1 = turnTo(select(Ct[1], C[1], first), ax); let c2 = turnTo(select(Ct[2], C[2], first), ax);
  let ar = abs(vec3f(c0.z, c1.z, c2.z)); let k = select(select(2u, 1u, ar.y >= ar.z), 0u, ar.x >= ar.y && ar.x >= ar.z);
  let eI = turnTo(select(e1, e2, first), k); let nI = pick(c0, c1, c2, k); let b1 = pick(c1, c2, c0, k); let b2 = pick(c2, c0, c1, k);   // the face of I that looks at R
  let mid = off - nI * (eI.z * select(-1., 1., nI.z * s >= 0.)); let sx = vec4f(-1., 1., -1., 1.); let sy = vec4f(-1., -1., 1., 1.);
  // its four corners, pulled back onto R's face
  let fx = clamp(mid.x + sx * (b1.x * eI.x) + sy * (b2.x * eI.y), vec4f(-eR.x), vec4f(eR.x)); let fy = clamp(mid.y + sx * (b1.y * eI.x) + sy * (b2.y * eI.y), vec4f(-eR.y), vec4f(eR.y));
  let fz = mid.z - (nI.x * (fx - mid.x) + nI.y * (fy - mid.y)) / nI.z; let de = eR.z - s * fz;
  let qx = fx - off.x; let qy = fy - off.y; let qz = fz - off.z;
  let over = max(abs(qx * b1.x + qy * b1.y + qz * b1.z) - eI.x, abs(qx * b2.x + qy * b2.y + qz * b2.z) - eI.y);
  let v = max(de + PAD, vec4f(0.)) * (1. - smoothstep(vec4f(0.005), vec4f(0.08), over)); let w = v.x + v.y + v.z + v.w;
  if (w <= 1e-6) { return o; }
  let cen = vec2f(dot(fx, v), dot(fy, v)) / w; let r = sqrt(max(vec2f(dot(fx * fx, v), dot(fy * fy, v)) / w - cen * cen, vec2f(0.)));
  o.depth = clamp(dot(de, v) / w, 1e-5, best + 0.06);
  let r0 = select(R2[0], R1[0], first); let r1 = select(R2[1], R1[1], first); let r2 = select(R2[2], R1[2], first); let N = pick(r0, r1, r2, ax);
  o.t1 = pick(r1, r2, r0, ax); o.t2 = pick(r2, r0, r1, ax); o.r1 = r.x; o.r2 = r.y; o.n = N * select(s, -s, first);
  o.x = select(p2, p1, first) + o.t1 * cen.x + o.t2 * cen.y + N * (s * (eR.z - 0.5 * o.depth)); return o;
}
// A flat patch also resists rocking and spinning: the pressure can shift, but only as far as the patch reaches.
fn twist(o: ptr<function, Push>, t: vec3f, most: f32, A: Body, B: Body) {
  let la = t * A.R; let lb = t * B.R;
  let T = clamp(-dot(A.turn - B.turn, t) / (A.s * dot(la * la, A.iI) + B.s * dot(lb * lb, B.iI) + 1e-9), -most, most);
  let d = A.R * (A.iI * la) * T; (*o).dth += d; (*o).dw += d / P.h;
}
fn press(h: Hit, mu: f32, A: Body, B: Body) -> Push {
  var o = touch(h.x, h.n, h.depth, mu, A, B); let lam = o.imp * P.h;
  if (lam > 0.) { twist(&o, h.t1, lam * h.r2, A, B); twist(&o, h.t2, lam * h.r1, A, B); twist(&o, h.n, mu * lam * 0.7 * (h.r1 + h.r2), A, B); }
  return o;
}
fn addPush(a: ptr<function, Push>, b: Push, k: f32) { (*a).dp += b.dp * k; (*a).dth += b.dth * k; (*a).dv += b.dv * k; (*a).dw += b.dw * k; (*a).imp += b.imp * k; (*a).hit += b.hit * k; }

@compute @workgroup_size(64) fn contacts(@builtin(global_invocation_id) g: vec3u) {
  let a = g.x; if (a >= atomicLoad(&U[C_ACTIVE])) { return; }
  let i = atomicLoad(&U[U_ACT + a]);
  let p4 = pose[2u * i]; if (p4.w == 0.) { return; }
  let meta4 = info[2u * i + 1u]; let ei = meta4.xyz; let mi = bitcast<u32>(meta4.w) & 15u; let li = length(ei);
  let old = prev[2u * i]; let ni = floor(old.w);
  var A: Body; A.p = p4.xyz; A.R = qmat(pose[2u * i + 1u]); A.im = p4.w; A.iI = invInertia(ei, p4.w); A.went = A.p - old.xyz; A.turn = turned(pose[2u * i + 1u], prev[2u * i + 1u]);
  var D: Push; var S: Push; var cd = 0.; var cs = 0.;          // pushes from things that move (D) and from things that don't (S)

  var four = vec4u(NONE);
  if (a < MAXA) { for (var k = 0u; k < K; k++) {
    if ((k & 3u) == 0u) { four = cand[a * 6u + (k >> 2u)]; }
    let j = four[k & 3u]; if (j == NONE) { break; }
    let pj4 = pose[2u * j]; let mj4 = info[2u * j + 1u]; let ej = mj4.xyz; let d = pj4.xyz - A.p;
    let rs = li + length(ej); if (dot(d, d) > rs * rs) { continue; }
    if (pj4.w > 0. && inBall(pj4.xyz)) { continue; }
    let Rj = qmat(pose[2u * j + 1u]);
    var p1 = A.p; var R1 = A.R; var e1 = ei; var p2 = pj4.xyz; var R2 = Rj; var e2 = ej;                      // always in the same order, so both sides get the same answer
    if (j < i) { p1 = pj4.xyz; R1 = Rj; e1 = ej; p2 = A.p; R2 = A.R; e2 = ei; }
    var h = boxes(p1, R1, e1, p2, R2, e2); if (h.depth <= 0.) { continue; }
    if (j < i) { h.n = -h.n; }
    let moves = pj4.w > 0.;
    var B: Body; B.p = pj4.xyz; B.R = Rj; B.im = pj4.w; B.iI = invInertia(ej, pj4.w); B.s = 1.; A.s = 1.;
    if (moves) { let oj = prev[2u * j]; B.went = B.p - oj.xyz; B.turn = turned(pose[2u * j + 1u], prev[2u * j + 1u]); B.s = shares(floor(oj.w)); A.s = shares(ni); }
    let o = press(h, sqrt(FRICTION[mi] * FRICTION[bitcast<u32>(mj4.w) & 15u]), A, B);
    if (moves) { addPush(&D, o, 1.); cd += 1.; }
    else { addPush(&S, o, 1.); cs += 1.; let hit = o.hit / shares(ni); if (hit > 1.) { atomicMax(&U[U_HITS + j], u32(hit)); } }
  } }

  var W: Body; W.R = mat3x3f(1., 0., 0., 0., 1., 0., 0., 0., 1.); W.s = 1.; A.s = 1.;       // something that never moves
  let fl = floorAt(A.p);
  if (A.p.y - li < fl + PAD) {                                       // the bedrock
    var w = 0.; var cen = vec2f(0.); var sq = vec2f(0.); var dep = 0.;
    for (var c = 0u; c < 8u; c++) {
      let x = A.R * (ei * vec3f(f32(c & 1u) * 2. - 1., f32((c >> 1u) & 1u) * 2. - 1., f32((c >> 2u) & 1u) * 2. - 1.));
      let de = fl - A.p.y - x.y; let v = max(de + PAD, 0.); w += v; cen += x.xz * v; sq += x.xz * x.xz * v; dep += de * v;
    }
    if (dep > 0.) {
      cen /= w; let r = sqrt(max(sq / w - cen * cen, vec2f(0.))); var h: Hit; h.depth = dep / w; h.n = vec3f(0., 1., 0.); h.x = vec3f(A.p.x + cen.x, fl, A.p.z + cen.y);
      h.t1 = vec3f(1., 0., 0.); h.t2 = vec3f(0., 0., 1.); h.r1 = r.x; h.r2 = r.y; W.p = h.x; addPush(&S, press(h, FRICTION[mi], A, W), 1.); cs += 1.;
    }
  }
  if (P.hold.w < 0.5 && P.capV.w > 0.) {                       // the player's body, when Infinity is off
    for (var c = 0u; c < 3u; c++) {
      let q = P.cap.xyz + vec3f(0., P.cap.w + f32(c) * 0.5 * (P.capV.w - 2. * P.cap.w), 0.);
      let l = transpose(A.R) * (q - A.p); let cl = clamp(l, -ei, ei); let gap = l - cl; let dist = length(gap);
      if (dist < P.cap.w && dist > 1e-4) {
        let x = A.p + A.R * cl; W.p = x; W.went = P.capV.xyz * P.h;
        addPush(&S, touch(x, -(A.R * (gap / dist)), P.cap.w - dist, 0.2, A, W), 1.); cs += 1.;
      }
    }
  }
  addPush(&D, S, 1. / shares(max(ni, cs + cd)));
  if (D.hit > 1.) { atomicMax(&U[U_HITS + i], u32(D.hit)); }
  delta[4u * i] = vec4f(D.dp, cs + cd); delta[4u * i + 1u] = vec4f(D.dth, cs); delta[4u * i + 2u] = vec4f(D.dv, 0.); delta[4u * i + 3u] = vec4f(D.dw, 0.);
}

@compute @workgroup_size(64) fn joints(@builtin(global_invocation_id) g: vec3u) {
  let a = g.x; if (a >= atomicLoad(&U[C_ACTIVE])) { return; }
  let i = atomicLoad(&U[U_ACT + a]);
  if (pose[2u * i].w == 0.) { return; }
  var dp = vec3f(0.); var dth = vec3f(0.); var si = 0.;
  for (var k = 0u; k < 8u; k++) { si += select(0., 1., bonds[8u * i + k] != 0u); }
  if (si > 0.) {
    let p4 = pose[2u * i]; let qi = pose[2u * i + 1u]; let ri = info[2u * i].xyz; let mi4 = info[2u * i + 1u]; let ei = mi4.xyz; let mi = bitcast<u32>(mi4.w) & 15u;
    let iIi = invInertia(ei, p4.w); let Ri = qmat(qi);
    for (var k = 0u; k < 8u; k++) {
      let b = bonds[8u * i + k]; if (b == 0u) { continue; }
      let j = b - 1u; var mutual = false; var sj = 0.;
      for (var q = 0u; q < 8u; q++) { let o = bonds[8u * j + q]; mutual = mutual || o == i + 1u; sj += select(0., 1., o != 0u); }
      if (!mutual) { bonds[8u * i + k] = 0u; continue; }
      let pj4 = pose[2u * j]; let qj = pose[2u * j + 1u]; let rj = info[2u * j].xyz; let mj4 = info[2u * j + 1u]; let ej = mj4.xyz; let mj = bitcast<u32>(mj4.w) & 15u;
      let c = 0.5 * (max(ri - ei, rj - ej) + min(ri + ei, rj + ej));             // middle of the shared face in the intact building
      let ai = qrot(qi, c - ri); let aj = qrot(qj, c - rj);
      let C = (p4.xyz - pj4.xyz) + (ai - aj); let cl = length(C);
      var dq = qmul(qi, qconj(qj)); let th = 2. * dq.xyz * select(-1., 1., dq.w >= 0.); let tl = length(th);
      if (cl > min(STRETCH[mi], STRETCH[mj]) || tl > min(BEND[mi], BEND[mj])) {
        bonds[8u * i + k] = 0u; atomicAdd(&U[C_BREAKS], 1u);
        if (rand(i, P.frame + k) < 0.35) { atomicStore(&U[U_EVT + (atomicAdd(&U[C_EVENTS], 1u) & 4095u)], i); }
        continue;
      }
      let Rj = qmat(qj); let iIj = invInertia(ej, pj4.w);
      if (cl > 1e-7) {
        let d = C / cl; let ca = transpose(Ri) * cross(ai, d); let cb = transpose(Rj) * cross(aj, d);
        let J = -d * cl / (si * (p4.w + dot(ca * ca, iIi)) + sj * (pj4.w + dot(cb * cb, iIj)) + 1e-9);
        dp += J * p4.w; dth += Ri * (iIi * (transpose(Ri) * cross(ai, J)));
      }
      if (tl > 1e-7) {
        let d = th / tl; let ca = transpose(Ri) * d; let cb = transpose(Rj) * d; let wa = dot(ca * ca, iIi); let wb = dot(cb * cb, iIj);
        dth -= th * wa / (si * wa + sj * wb + 1e-9);
      }
    }
  }
  delta[4u * i] = vec4f(dp, delta[4u * i].w); delta[4u * i + 1u] = vec4f(dth, delta[4u * i + 1u].w); delta[4u * i + 2u] = vec4f(dp / P.h, 0.); delta[4u * i + 3u] = vec4f(dth / P.h, 0.);
}

@compute @workgroup_size(64) fn correct(@builtin(global_invocation_id) g: vec3u) {
  let a = g.x; if (a >= atomicLoad(&U[C_ACTIVE])) { return; }
  let i = atomicLoad(&U[U_ACT + a]);
  if (pose[2u * i].w == 0.) { return; }
  let dp = delta[4u * i].xyz; let dth = delta[4u * i + 1u].xyz; let l = length(dp); let t = length(dth);
  if (l + t == 0.) { return; }
  let k = min(1., min(0.4 / max(l, 1e-6), 0.35 / max(t, 1e-6))); var go = dp * k; let still = fract(prev[2u * i].w);
  if (still < 0.98) { let g = gapTo(pose[2u * i].xyz, pose[2u * i + 1u], info[2u * i + 1u].xyz); let inward = -dot(go, g.n); if (inward > 0.) { go += g.n * inward * (1. - still); } }      // a crowd behind it can't shove it closer
  pose[2u * i] = vec4f(pose[2u * i].xyz + go, pose[2u * i].w);
  let q = pose[2u * i + 1u]; pose[2u * i + 1u] = normalize(q + 0.5 * qmul(vec4f(dth * k, 0.), q));
  if (still > 0.98) {                                          // inside Infinity things keep the speed they came with
    vel[2u * i] = vec4f(vel[2u * i].xyz + delta[4u * i + 2u].xyz * k, vel[2u * i].w);
    vel[2u * i + 1u] = vec4f(vel[2u * i + 1u].xyz + delta[4u * i + 3u].xyz * k, vel[2u * i + 1u].w);
  }
}

@compute @workgroup_size(64) fn finish(@builtin(global_invocation_id) g: vec3u) {
  let a = g.x; if (a >= atomicLoad(&U[C_ACTIVE])) { return; }
  let i = atomicLoad(&U[U_ACT + a]);
  if (pose[2u * i].w == 0.) { return; }
  var v = vel[2u * i].xyz; var w = vel[2u * i + 1u].xyz; var rest = vel[2u * i + 1u].w;
  if (fract(prev[2u * i].w) > 0.98) {
    let touching = delta[4u * i + 1u].w > 0.;
    if (touching) { v *= 1. - 0.35 * P.h; } w *= 1. - select(0.12, 3., touching) * P.h;
    let r = length(info[2u * i + 1u].xyz); let lively = dot(v, v) + dot(w, w) * r * r;
    let tiny = r < 0.45; if (lively < select(0.09, 0.22, tiny)) { rest += P.h; } else if (lively > select(0.3, 0.6, tiny)) { rest = 0.; }
    if (rest > select(0.4, 0.22, tiny) && (P.blueQ.w < 0.5 || length(bluePull(pose[2u * i].xyz)) < 6.)) {                      // settled: stop computing it
      v = vec3f(0.); w = vec3f(0.); rest = 0.;
      pose[2u * i].w = 0.; let s = atomicLoad(&U[U_STATE + i]); atomicStore(&U[U_STATE + i], (s & ~7u) | SLEEP);
    }
  } else { rest = 0.; }
  let q = pose[2u * i + 1u]; let e = info[2u * i + 1u].xyz; let R = qmat(q); let at = pose[2u * i].xyz; let fl = floorAt(at) - 0.02;      // nothing is ever squeezed into the bedrock
  let low = at.y - abs(R[0].y) * e.x - abs(R[1].y) * e.y - abs(R[2].y) * e.z; if (low < fl) { pose[2u * i].y = at.y + fl - low; v.y = max(v.y, 0.); }
  if (P.hold.w > 0.5 && distance(at, P.hold.xyz) < P.holdR.x + 1.2 + length(e)) { let g = gapTo(pose[2u * i].xyz, q, e); if (g.d < P.holdR.x) { pose[2u * i] = vec4f(pose[2u * i].xyz + g.n * (P.holdR.x - g.d), pose[2u * i].w); } }      // and this line nothing crosses, whatever happens
  vel[2u * i] = vec4f(v, vel[2u * i].w); vel[2u * i + 1u] = vec4f(w, rest);
}

// ---------- 6. once per frame ----------
@compute @workgroup_size(64) fn tally(@builtin(global_invocation_id) g: vec3u) {
  let a = g.x; if (a >= atomicLoad(&U[C_ACTIVE])) { return; }
  let i = atomicLoad(&U[U_ACT + a]); let p = pose[2u * i].xyz; let v = vel[2u * i].xyz; let e = info[2u * i + 1u].xyz; let mt = matOf(i);
  atomicMax(&U[C_MAXV], u32(length(v) * 100.));
  let h = atomicLoad(&U[U_HITS + i]); if (f32(h) > massOf(e, mt) * 1.5) { atomicAdd(&U[C_IMPACT], h >> 4u); }
  if (P.hold.w > 0.5 && distance(p, P.hold.xyz) < P.holdR.y + length(e)) { let g = gapTo(p, pose[2u * i + 1u], e); if (g.d < P.holdR.x + 0.8 * (P.holdR.y - P.holdR.x)) { atomicAdd(&U[C_HELD], 1u); atomicMin(&U[C_NEAR], u32(clamp(g.d, 0., 40.) * 1e7)); } }
  if (P.blueQ.w > 0.5) {
    let r = distance(p, P.blueP.xyz); let R = P.blueQ.z; if (r < R * 1.4 + 1.) { atomicAdd(&U[C_BALLKG], u32(massOf(e, mt))); }
    let crowd = smoothstep(14000., 34000., f32(atomicLoad(&U[C_ACTIVE]))); let rate = 0.02 + 1.8 * crowd + 0.6 * step(seatOf(i), 0.74);
    if (r < R * 1.25) {                                       // the inner layers are crushed smaller and smaller, then gone
      let ne = e * exp(-P.dt * rate); atomicAdd(&U[C_EATEN], u32(massOf(e, mt) - massOf(ne, mt) + rand(i, P.frame))); info[2u * i + 1u] = vec4f(ne, info[2u * i + 1u].w); pose[2u * i].w = 1. / massOf(ne, mt);
      if (max(ne.x, max(ne.y, ne.z)) < 0.10) {
        atomicStore(&U[U_STATE + i], FREE); pose[2u * i].w = 0.;         for (var k = 0u; k < 8u; k++) { bonds[8u * i + k] = 0u; }
        atomicStore(&U[U_FREE + atomicAdd(&U[C_FREE], 1u)], i);
      }
    }
  }
}

// A sleeping block with nothing under it wakes up. Each one is checked every 16 frames.
@compute @workgroup_size(64) fn hanging(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x * 16u + (P.frame & 15u); if (i >= P.gdim.w) { return; }
  if ((atomicLoad(&U[U_STATE + i]) & 7u) != SLEEP) { return; }
  let p = pose[2u * i].xyz; let R = qmat(pose[2u * i + 1u]); let e = info[2u * i + 1u].xyz;
  let hb = abs(R[0]) * e.x + abs(R[1]) * e.y + abs(R[2]) * e.z;
  if (p.y - hb.y < floorAt(p) + 0.08) { return; }
  let c0 = cellOf(p - hb - vec3f(1.82)); let c1 = cellOf(p + hb + vec3f(1.82, 0., 1.82));
  for (var y = c0.y; y <= c1.y; y++) { for (var z = c0.z; z <= c1.z; z++) {
    let end = cellEnd(cellIdx(vec3i(c1.x, y, z)));
    for (var t = cellStart(cellIdx(vec3i(c0.x, y, z))); t < end; t++) {
      let o = cand[SORTED + t]; let j = o.w & 0x1ffffu; let d = bitcast<vec3f>(o.xyz) - p; if (j == i || d.y > 0.35 * hb.y) { continue; }
      let Rj = qmat(pose[2u * j + 1u]); let ej = info[2u * j + 1u].xyz; let hj = abs(Rj[0]) * ej.x + abs(Rj[1]) * ej.y + abs(Rj[2]) * ej.z;
      if (all(abs(d) < hb + hj + 0.05)) { return; }
    }
  } }
  atomicAdd(&U[U_HITS + i], 1000000u);
}

// Load paths. x: how far the ground is through the structure. y: weight carried (kg). z: how many share it. w: stress / strength.
@compute @workgroup_size(256) fn support(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x; if (i >= P.gdim.w) { return; }
  let s = atomicLoad(&U[U_STATE + i]); if ((s & 7u) != STATIC) { return; }
  let r = info[2u * i].xyz; let e = info[2u * i + 1u].xyz; let mt = matOf(i); let me = stru[i];
  var S = 1e6; var L = massOf(e, mt); var share = 0.;
  for (var k = 0u; k < 8u; k++) {
    let b = bonds[8u * i + k]; if (b == 0u) { continue; } let j = b - 1u;
    if ((atomicLoad(&U[U_STATE + j]) & 7u) != STATIC) { continue; }
    let rj = info[2u * j].xyz; let ej = info[2u * j + 1u].xyz; let d = rj - r; let mj = matOf(j); let o = stru[j];
    let vertical = abs(d.y) > (e.y + ej.y) * 0.97; var c = 0.; var w = 0.; var back = 0.;
    if (vertical && d.y < 0.) { c = -0.1 * d.y; w = 4.; back = 0.05; } else if (vertical) { c = 3. + 4. * d.y; w = 0.05; back = 4.; } else { c = 2. * length(d.xz) + abs(d.y); w = 0.6; back = 0.6; }
    if (mt == M_GLASS || mj == M_GLASS || mt == M_LEAF || mj == M_LEAF) { c += 6.; w *= 0.01; back *= 0.01; }
    S = min(S, o.x + c);
    if (o.x < me.x) { share += w; } else if (o.x > me.x) { L += o.y * back / max(o.z, back); }
  }
  if ((s & F_ANCHOR) != 0u) { S = 0.; }
  let Lm = mix(me.y, L, 0.6);
  var stress = 0.; if (mt == M_CONCRETE && e.y > 0.6) { stress = Lm * 9.81 / (4. * e.x * e.z * P.misc.y); }
  stru[i] = vec4f(S, Lm, share, stress);
}

// Remembers the intact load paths. A block falls when its way to the ground gets much longer than this.
@compute @workgroup_size(256) fn baseline(@builtin(global_invocation_id) g: vec3u) { let i = g.x; if (i < P.gdim.w) { delta[4u * i + 3u] = vec4f(0., 0., 0., stru[i].x); } }

// What the player stands on, bumps into and aims at.
@compute @workgroup_size(256) fn nearby(@builtin(global_invocation_id) g: vec3u) {
  let i = g.x; if (i >= P.gdim.w) { return; }
  if (i < 48u) {                                               // for the ears: where something broke, up to 48 places
    let n = min(atomicLoad(&U[C_EVENTS]), 4096u); let k = i * max(n / 48u, 1u); let w = 12192u + i * 4u; outb[w + 3u] = 0u;
    if (k < n) { let raw = atomicLoad(&U[U_EVT + k]); if ((raw & 0x40000000u) == 0u) { let j = raw & 0x1ffffu; let q = bitcast<vec3u>(pose[2u * j].xyz); let m4 = info[2u * j + 1u]; outb[w] = q.x; outb[w + 1u] = q.y; outb[w + 2u] = q.z; outb[w + 3u] = (bitcast<u32>(m4.w) & 15u) | (min(u32(length(m4.xyz) * 250.), 1023u) << 4u) | 0x80000000u; } }
  }
  if ((atomicLoad(&U[U_STATE + i]) & 7u) == FREE) { return; }
  let p = pose[2u * i].xyz; let q = pose[2u * i + 1u]; let e = info[2u * i + 1u].xyz;
  let hit = atomicLoad(&U[U_HITS + i]); if (f32(hit) > P.snd.x && hit < 900000u && (atomicLoad(&U[U_STATE + i]) & 7u) != SLEEP) {            // and where something hit hard
    let k = atomicAdd(&U[C_LOUD], 1u); if (k < 48u) { let w = 12000u + k * 4u; let bp = bitcast<vec3u>(p); outb[w] = bp.x; outb[w + 1u] = bp.y; outb[w + 2u] = bp.z; outb[w + 3u] = matOf(i) | (min(u32(length(e) * 250.), 1023u) << 4u) | (min(hit / 4u, 131071u) << 14u); } }
  let iq = qconj(q); let o = qrot(iq, P.ray.xyz - p); let d = qrot(iq, P.rayD.xyz);
  let inv = 1. / select(d, vec3f(1e-6), abs(d) < vec3f(1e-6));
  let a = (-e - o) * inv; let b = (e - o) * inv; let lo = min(a, b); let hi = max(a, b);
  let t0 = max(lo.x, max(lo.y, lo.z)); let t1 = min(hi.x, min(hi.y, hi.z));
  if (t1 > max(t0, 0.) && t0 > P.rayD.w && t0 < P.ray.w) { atomicMin(&U[C_AIM], u32(t0 * 1000.)); }
  if (distance(p, P.cap.xyz + vec3f(0., 0.9, 0.)) > P.misc.w + length(e)) { return; }
  let k = atomicAdd(&U[C_LIST], 1u); if (k >= 1000u) { return; }
  let w = k * 12u; let bp = bitcast<vec3u>(p); let be = bitcast<vec3u>(e); let bq = bitcast<vec4u>(q);
  outb[w] = bp.x; outb[w + 1u] = bp.y; outb[w + 2u] = bp.z; outb[w + 3u] = i;
  outb[w + 4u] = be.x; outb[w + 5u] = be.y; outb[w + 6u] = be.z; outb[w + 7u] = atomicLoad(&U[U_STATE + i]);
  outb[w + 8u] = bq.x; outb[w + 9u] = bq.y; outb[w + 10u] = bq.z; outb[w + 11u] = bq.w;
}
