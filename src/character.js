// ---------- the hero: motion, arms that reach, cloth and hair ----------
const Q4 = {
  mul: (a, b) => [a[3] * b[0] + a[0] * b[3] + a[1] * b[2] - a[2] * b[1], a[3] * b[1] - a[0] * b[2] + a[1] * b[3] + a[2] * b[0], a[3] * b[2] + a[0] * b[1] - a[1] * b[0] + a[2] * b[3], a[3] * b[3] - a[0] * b[0] - a[1] * b[1] - a[2] * b[2]],
  inv: q => [-q[0], -q[1], -q[2], q[3]], norm: q => { const l = Math.hypot(...q) || 1; return q.map(x => x / l); }, axis: (a, t) => { const s = Math.sin(t / 2); return [a[0] * s, a[1] * s, a[2] * s, Math.cos(t / 2)]; },
  rot(q, v) { const [x, y, z, w] = q, tx = 2 * (y * v[2] - z * v[1]), ty = 2 * (z * v[0] - x * v[2]), tz = 2 * (x * v[1] - y * v[0]); return [v[0] + w * tx + y * tz - z * ty, v[1] + w * ty + z * tx - x * tz, v[2] + w * tz + x * ty - y * tx]; },
  mix(a, b, t) { const s = a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3] < 0 ? -1 : 1; return Q4.norm([0, 1, 2, 3].map(i => a[i] * (1 - t) + b[i] * s * t)); },
  between(a, b) { const c = V.cross(a, b), d = V.dot(a, b); if (d < -.9999) { const p = Math.abs(a[0]) < .8 ? [1, 0, 0] : [0, 1, 0]; return [...V.norm(V.cross(a, p)), 0]; } return Q4.norm([c[0], c[1], c[2], 1 + d]); },
  basis(X, Y, Z) { const m = [X[0], Y[1], Z[2]], t = m[0] + m[1] + m[2]; let q; if (t > 0) { const s = Math.sqrt(t + 1) * 2; q = [(Y[2] - Z[1]) / s, (Z[0] - X[2]) / s, (X[1] - Y[0]) / s, s / 4]; } else if (m[0] > m[1] && m[0] > m[2]) { const s = Math.sqrt(1 + m[0] - m[1] - m[2]) * 2; q = [s / 4, (Y[0] + X[1]) / s, (Z[0] + X[2]) / s, (Y[2] - Z[1]) / s]; } else if (m[1] > m[2]) { const s = Math.sqrt(1 + m[1] - m[0] - m[2]) * 2; q = [(Y[0] + X[1]) / s, s / 4, (Z[1] + Y[2]) / s, (Z[0] - X[2]) / s]; } else { const s = Math.sqrt(1 + m[2] - m[0] - m[1]) * 2; q = [(Z[0] + X[2]) / s, (Z[1] + Y[2]) / s, s / 4, (X[1] - Y[0]) / s]; } return Q4.norm(q); },
};
const b64 = s => Uint8Array.from(atob(s), c => c.charCodeAt(0)), clamp = (x, a = 0, b = 1) => Math.min(b, Math.max(a, x)), smooth = x => { x = clamp(x); return x * x * (3 - 2 * x); }, approach = (x, y, k, dt) => y + (x - y) * Math.exp(-k * dt);
const ROWS = 13, COLS = 31;

class Hero {
  constructor(ren) {
    const D = ASSETS.hero; this.D = D; this.ren = ren; this.J = {}; D.names.forEach((n, i) => this.J[n] = i); this.n = D.names.length; this.anim = new Int16Array(b64(D.anim).buffer);
    this.restT = D.rest.map(r => r.slice(0, 3)); this.restQ = D.rest.map(r => r.slice(3)); this.pos = [0, .13, -6]; this.vel = [0, 0, 0]; this.yaw = 0; this.ground = true; this.phase = 0; this.time = 0; this.clip = null; this.w = { move: 0, air: 0, land: 0 };
    this.hands = { l: { at: [-.3, 1, .3], f: [0, 0, 1], p: [0, -1, 0], w: 0, curl: 0 }, r: { at: [.3, 1, .3], f: [0, 0, 1], p: [0, -1, 0], w: 0, curl: 0 } }; this.twist = 0; this.lean = [0, 0]; this.look = [0, 0]; this.crouch = 0;
    // place of every joint at rest, for the skinning matrices
    this.fk(this.restQ, Q4.rot(this.restQ[0], this.restT[this.J.pelvis])); this.bind = this.WT.map((t, i) => [t, this.WQ[i]]); this.tail = D.chain.map(p => ({ p: [...p], o: [...p] })); this.tailRest = D.chain; this.bones = new Float32Array(71 * 12 * 2);
    this.fingers = {}; const fing = D.names.map((n, i) => /^(index|middle|ring|pinky|thumb)_0/.test(n) ? i : -1).filter(i => i >= 0); this.fing = fing; for (const [k, c, t] of [['open', 'shoot', .22], ['fist', 'punch', .4], ['soft', 'idle', 0]]) { const s = this.sample(c, t); this.fingers[k] = fing.map(i => s.q[i]); }
    this.cloth = null; this.makeBuffers();
  }
  sample(name, t, loop = true) {
    const c = this.D.clips[name], n = c.n, A = this.anim, o = c.at / 2; let f = loop ? ((t / c.t) % 1 + 1) % 1 * (n - 1) : clamp(t / c.t) * (n - 1); const a = Math.min(n - 2, Math.floor(f)), u = f - a, q = this.restQ.slice(), hip = [0, 1, 2].map(k => (A[o + a * 3 + k] * (1 - u) + A[o + a * 3 + 3 + k] * u) / 8192);
    let s = o + n * 3; c.still.forEach((j, k) => { q[j] = [0, 1, 2, 3].map(e => A[s + k * 4 + e] / 32767); }); s += c.still.length * 4; const m = c.mv.length; c.mv.forEach((j, k) => { const p = s + (a * m + k) * 4, r = p + m * 4; q[j] = Q4.norm([0, 1, 2, 3].map(e => A[p + e] * (1 - u) + A[r + e] * u)); }); return { q, hip };
  }
  blend(a, b, t, mask) { if (t <= 0) return a; const q = a.q.map((x, i) => { const w = mask ? t * mask[i] : t; return w > .001 ? Q4.mix(x, b.q[i], w) : x; }); return { q, hip: mask ? a.hip : V.mix(a.hip, b.hip, t) }; }
  fk(q, hip) { const P = this.D.parent, T = this.WT = [], R = this.WQ = []; for (let i = 0; i < this.n; i++) { const p = P[i], t = this.J.pelvis === i ? hip : this.restT[i]; if (p < 0) { T[i] = [0, 0, 0]; R[i] = q[i]; } else { T[i] = i === this.J.pelvis ? [...hip] : V.add(T[p], Q4.rot(R[p], t)); R[i] = i === this.J.pelvis && this.D.parent[p] < 0 ? Q4.mul(R[p], q[i]) : Q4.mul(R[p], q[i]); } } }
  // Turns one joint in world space, its children follow.
  spin(j, dq) { const P = this.D.parent, inside = this.kids(j), o = this.WT[j]; for (const k of inside) { this.WQ[k] = Q4.mul(dq, this.WQ[k]); this.WT[k] = V.add(o, Q4.rot(dq, V.sub(this.WT[k], o))); } }
  kids(j) { this.kid ??= {}; if (!this.kid[j]) { const s = new Set([j]); for (let i = 0; i < this.n; i++) if (s.has(this.D.parent[i])) s.add(i); this.kid[j] = [...s]; } return this.kid[j]; }
  reach(side, H) {                                             // H.at etc. in the hero's own space
    const J = this.J, u = J['upperarm_' + side], l = J['lowerarm_' + side], h = J['hand_' + side], w = smooth(H.w); if (w < .002) return; const sg = side === 'l' ? 1 : -1;
    const from = this.WT[h], T = V.mix(from, H.at, w), S = this.WT[u], a = V.len(V.sub(this.WT[l], S)), b = V.len(V.sub(this.WT[h], this.WT[l])); let d = V.sub(T, S), L = clamp(V.len(d), .12, (a + b) * .995); d = V.norm(d);
    const pole = V.norm(V.add(V.add([sg * .75, -1, -.45], H.pole || [0, 0, 0]), [0, 0, 0])), side2 = V.norm(V.sub(pole, V.mul(d, V.dot(pole, d)))), ca = clamp((a * a + L * L - b * b) / (2 * a * L), -1, 1), E = V.add(V.add(S, d, a * ca), side2, a * Math.sqrt(1 - ca * ca)), Hn = V.add(S, d, L);
    const old = V.mix(this.WT[l], E, w); this.spin(u, Q4.between(V.norm(V.sub(this.WT[l], S)), V.norm(V.sub(old, S)))); this.spin(l, Q4.between(V.norm(V.sub(this.WT[h], this.WT[l])), V.norm(V.sub(V.mix(this.WT[h], Hn, w), this.WT[l]))));
    const Y = V.norm(H.f), X0 = V.mul(H.p, side === 'l' ? 1 : -1), X = V.norm(V.sub(X0, V.mul(Y, V.dot(X0, Y)))), want = Q4.basis(X, Y, V.cross(X, Y)); this.spin(h, Q4.mul(Q4.mix(this.WQ[h], want, w), Q4.inv(this.WQ[h])));
  }
  // dt: seconds. o: { move: [x, z] in the world, speed, aim: yaw, pitch, casting, fly, wind }
  update(dt, o) {
    this.time += dt; const J = this.J, sp = Math.hypot(this.vel[0], this.vel[2]), w = this.w; w.air = approach(w.air, !this.ground ? 1 : 0, 12, dt); w.cast = approach(w.cast || 0, o.casting ? 1 : 0, 10, dt); this.landT = (this.landT ?? 9) + dt;
    // which way the body faces
    const mv = sp > .4 ? Math.atan2(this.vel[0], this.vel[2]) : this.yaw, wrap = a => Math.atan2(Math.sin(a), Math.cos(a)); let face = o.casting || o.fp ? o.aim : sp > .4 && o.moving !== false ? mv : this.yaw; this.yaw += wrap(face - this.yaw) * (1 - Math.exp(-dt * (o.casting ? 16 : 11)));
    let legs = 0, back = 1; if (sp > .4) { legs = wrap(mv - this.yaw); if (Math.abs(legs) > 1.75) { legs = wrap(legs + Math.PI); back = -1; } } this.legs = approach(this.legs || 0, legs, 12, dt);
    // legs: idle, walk, jog and sprint share one clock, so the feet never cross
    const g = clamp(sp / 1.7), j = clamp((sp - 2.2) / 2.2), s = clamp((sp - 6) / 3.5), stride = 1.55 * (1 - j) + 2.9 * j * (1 - s) + 5.4 * s * j; this.phase = ((this.phase + back * sp * dt / Math.max(stride, .1)) % 1 + 1) % 1; const C = this.D.clips, at = n => this.sample(n, this.phase * C[n].t);
    let P = this.sample('idle', this.time); if (w.cast > .01 && g < 1) P = this.blend(P, this.sample('guard', this.time), w.cast * .85 * (1 - g)); if (g > .01) { let R = at('walk'); if (j > .01) R = this.blend(R, at('jog'), j); if (s > .01) R = this.blend(R, at('sprint'), s); P = this.blend(P, R, smooth(g)); }
    if (w.air > .01) P = this.blend(P, this.sample('air', this.time), w.air); if (this.landT < .55) P = this.blend(P, this.sample('land', .18 + this.landT * .9, false), (1 - this.landT / .55) * .8 * (1 - g * .6));
    const hip = [P.hip[0], P.hip[1] - this.crouch * .16, P.hip[2]]; this.fk(P.q, hip);
    if (this.crouch > .01) for (const k of 'lr') { const T = J['thigh_' + k], c = J['calf_' + k], a = this.crouch * .55; this.spin(T, Q4.axis([1, 0, 0], -a)); this.spin(c, Q4.axis([1, 0, 0], a * 1.9)); this.spin(J['foot_' + k], Q4.axis([1, 0, 0], -a * .9)); }
    if (Math.abs(this.legs) > .01) { this.spin(J.pelvis, Q4.axis([0, 1, 0], this.legs * .85)); this.spin(J.spine_01, Q4.axis([0, 1, 0], -this.legs * .45)); this.spin(J.spine_03, Q4.axis([0, 1, 0], -this.legs * .40)); }
    // lean into speed, twist into a cast, look where you aim
    const rel = [this.vel[0] * Math.cos(this.yaw) - this.vel[2] * Math.sin(this.yaw), this.vel[0] * Math.sin(this.yaw) + this.vel[2] * Math.cos(this.yaw)]; this.lean[0] = approach(this.lean[0], clamp(rel[0] * .008, -.5, .5), 6, dt); this.lean[1] = approach(this.lean[1], clamp(rel[1] * .007, -.4, .5), 6, dt);
    this.spin(J.pelvis, Q4.mul(Q4.axis([1, 0, 0], this.lean[1]), Q4.axis([0, 0, 1], -this.lean[0]))); const tw = this.twist, pit = -o.pitch * w.cast; for (const [b, k] of [['spine_01', .3], ['spine_02', .3], ['spine_03', .4]]) this.spin(J[b], Q4.mul(Q4.axis([0, 1, 0], tw * k), Q4.axis([1, 0, 0], pit * k * .55 + (this.bend || 0) * k)));
    const hy = clamp(wrap(o.aim - this.yaw) - tw * .7, -1.1, 1.1), hp = clamp(-o.pitch - this.lean[1] * .8 - pit * .5, -.8, .7); this.look[0] = approach(this.look[0], hy, 9, dt); this.look[1] = approach(this.look[1], hp, 9, dt); this.spin(J.neck_01, Q4.mul(Q4.axis([0, 1, 0], this.look[0] * .45), Q4.axis([1, 0, 0], this.look[1] * .4))); this.spin(J.Head, Q4.mul(Q4.axis([0, 1, 0], this.look[0] * .5), Q4.axis([1, 0, 0], this.look[1] * .5)));
    for (const k of 'lr') this.reach(k, this.hands[k]);
    const F = this.fingers, Pn = this.D.parent; this.fing.forEach((b, k) => { const H = this.hands[this.D.names[b].slice(-1)], loc = Q4.mix(F.soft[k], H.curl >= 0 ? Q4.mix(F.open[k], F.fist[k], H.curl) : F.open[k], smooth(H.w)), p = Pn[b]; this.WQ[b] = Q4.mul(this.WQ[p], loc); this.WT[b] = V.add(this.WT[p], Q4.rot(this.WQ[p], this.restT[b])); });
    // into the world
    const yq = Q4.axis([0, 1, 0], this.yaw), B = this.bones; B.copyWithin(71 * 12, 0, 71 * 12); this.world = p => V.add(this.pos, Q4.rot(yq, p)); this.local = p => Q4.rot(Q4.inv(yq), V.sub(p, this.pos));
    const put = (i, q, t, bq, bt) => { const r = Q4.mul(q, Q4.inv(bq)), x = Q4.rot(r, [1, 0, 0]), y = Q4.rot(r, [0, 1, 0]), z = Q4.rot(r, [0, 0, 1]), o2 = V.sub(t, Q4.rot(r, bt)); for (let k = 0; k < 3; k++) B.set([x[k], y[k], z[k], o2[k]], i * 12 + k * 4); };
    for (let i = 0; i < this.n; i++) put(i, Q4.mul(yq, this.WQ[i]), this.world(this.WT[i]), this.bind[i][1], this.bind[i][0]);
    this.hair(dt, yq, o, put); this.coat(dt, yq, o); dev.queue.writeBuffer(this.boneBuf, 0, B); if (!this.warm) { this.warm = true; B.copyWithin(71 * 12, 0, 71 * 12); }
    this.palm = {}; for (const k of 'lr') { const h = J['hand_' + k], q = Q4.mul(yq, this.WQ[h]); this.palm[k] = V.add(V.add(this.world(this.WT[h]), Q4.rot(q, [0, 1, 0]), .085), Q4.rot(q, [k === 'l' ? 1 : -1, 0, 0]), .035); } this.head = this.world(V.add(this.WT[J.Head], [0, .11, 0]));
  }
  hair(dt, yq, o, put) {
    const h = this.J.Head, hq = Q4.mul(yq, Q4.mul(this.WQ[h], Q4.inv(this.bind[h][1]))), hp = this.world(this.WT[h]), at = p => V.add(hp, Q4.rot(hq, V.sub(p, this.bind[h][0]))), T = this.tail, R = this.tailRest, n = Math.max(1, Math.min(4, Math.round(dt * 120))), h2 = dt / n; if (!n || dt <= 0) return; if (V.len(V.sub(T[0].p, at(R[0]))) > 2) T.forEach((t, i) => { t.p = at(R[i]); t.o = [...t.p]; });
    for (let s = 0; s < n; s++) {
      T[0].p = at(R[0]); for (let i = 1; i < T.length; i++) { const t = T[i], v = V.mul(V.sub(t.p, t.o), Math.exp(-h2 * 3.2) * Math.min(3, h2 / (this.h2 || h2))); t.o = [...t.p]; const a = V.add(V.add([0, -9.8 * (1 - (o.lift || 0) * .82), 0], o.wind || [0, 0, 0], .9), V.sub(at(R[i]), t.p), 60 / (1 + i)); t.p = V.add(V.add(t.p, v), a, h2 * h2); }
      for (let k = 0; k < 3; k++) for (let i = 1; i < T.length; i++) { const L = V.len(V.sub(R[i], R[i - 1])), d = V.sub(T[i].p, T[i - 1].p), l = V.len(d) || 1e-6; T[i].p = V.add(T[i - 1].p, d, L / l); const c = V.add(hp, Q4.rot(hq, [0, .12, 0])), e = V.sub(T[i].p, c), r = V.len(e); if (r < .125) T[i].p = V.add(c, e, .125 / r); const bk = this.world(V.add(this.WT[this.J.spine_03], [0, .06, .02])), e2 = V.sub(T[i].p, bk), r2 = V.len(e2); if (r2 < .17) T[i].p = V.add(bk, e2, .17 / r2); }
    }
    this.h2 = h2; for (let i = 0; i < 6; i++) { const a = Math.max(0, i - 1), b = Math.min(5, i + 1), dr = Q4.rot(hq, V.norm(V.sub(R[b], R[a]))), dn = V.norm(V.sub(T[b].p, T[a].p)); put(65 + i, Q4.mul(Q4.between(dr, dn), hq), T[i].p, [0, 0, 0, 1], R[i]); }
  }
  // The free half of the coat: a net of points held together by threads.
  coat(dt, yq, o) {
    const D = this.D, N = COLS * ROWS, L = .60 / (ROWS - 1), top = D.waist.map((p, i) => { let q = [0, 0, 0]; for (let k = 0; k < 4; k++) { const w = D.ww[i][k]; if (w > 0) { const j = D.wj[i][k], r = Q4.mul(this.WQ[j], Q4.inv(this.bind[j][1])); q = V.add(q, V.add(this.WT[j], Q4.rot(r, V.sub(p, this.bind[j][0]))), w); } } return this.world(q); });
    let C = this.cloth; const mid = V.mul(top.reduce((a, b) => V.add(a, b), [0, 0, 0]), 1 / COLS); if (!C || V.len(V.sub(C.mid, mid)) > 2.5) { C = this.cloth = { p: new Float32Array(N * 3), o: new Float32Array(N * 3), last: new Float32Array(N * 3), v: new Float32Array(N * 12) }; for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) { const d = V.sub(top[c], mid), p = V.add(top[c], [d[0] * r * .035, -L * r, d[2] * r * .035]); C.p.set(p, (r * COLS + c) * 3); } C.o.set(C.p); C.last.set(C.p); this.rx = []; for (let c = 1; c < COLS; c++) this.rx.push(V.len(V.sub(top[c], top[c - 1]))); }
    C.mid = mid; C.last.set(C.p); const n = Math.max(1, Math.min(4, Math.round(dt * 150))), h = dt / n, X = C.p, O = C.o, W = o.wind || [0, 0, 0], lift = o.lift || 0, J = this.J, caps = []; for (const k of 'lr') { const a = this.world(this.WT[J['thigh_' + k]]), b = this.world(this.WT[J['calf_' + k]]), c = this.world(this.WT[J['foot_' + k]]), m = this.world(this.WT[J.pelvis]); caps.push([V.add(V.mul(a, .74), m, .26), b, .102, .094], [b, c, .098, .098]); } const hp = this.world(V.add(this.WT[J.pelvis], [0, .02, 0])); caps.push([V.add(hp, Q4.rot(yq, [.052, 0, 0])), V.add(hp, Q4.rot(yq, [-.052, 0, 0])), .110, .110]); const gy = this.floorY ?? this.pos[1], t = this.time, out = top.map(p => { const l = Math.hypot(p[0] - mid[0], p[2] - mid[2]) || 1; return [(p[0] - mid[0]) / l, (p[2] - mid[2]) / l]; });
    if (dt > 0) for (let s = 0; s < n; s++) {
      const u = (s + 1) / n, drag = Math.exp(-h * 2.4) * Math.min(3, h / (C.h || h)); C.h = h;
      for (let r = 1; r < ROWS; r++) for (let c = 0; c < COLS; c++) { const i = (r * COLS + c) * 3, k = r / ROWS, gust = Math.sin(t * 3.1 + c * .5 + r * .35) * .5 + Math.sin(t * 7.3 + c * 1.1) * .3; for (let a = 0; a < 3; a++) { const v = (X[i + a] - O[i + a]) * drag; O[i + a] = X[i + a]; X[i + a] += v + h * h * (a === 1 ? -9.8 * (1 - lift * 1.35 * k) + lift * gust * 6 : W[a] * (1 + gust * .8) * 1.5 + lift * (X[i + a] - mid[a]) * 16 * k); } }
      for (let c = 0; c < COLS; c++) for (let a = 0; a < 3; a++) { const i = c * 3 + a; X[i] = X[i] + (top[c][a] - X[i]) * u; O[i] = X[i]; }
      const pull = (i, j, rest, wi, wj, st) => { const dx = X[i] - X[j], dy = X[i + 1] - X[j + 1], dz = X[i + 2] - X[j + 2], l = Math.sqrt(dx * dx + dy * dy + dz * dz) || 1e-6, f = (l - rest) / l * st / (wi + wj); X[i] -= dx * f * wi; X[i + 1] -= dy * f * wi; X[i + 2] -= dz * f * wi; X[j] += dx * f * wj; X[j + 1] += dy * f * wj; X[j + 2] += dz * f * wj; };
      for (let it = 0; it < 5; it++) {
        for (let r = 1; r < ROWS; r++) for (let c = 0; c < COLS; c++) { const i = (r * COLS + c) * 3; pull(i, i - COLS * 3, L, 1, r > 1 ? 1 : 0, 1); if (c) pull(i, i - 3, this.rx[c - 1] * (1 + r * .042), 1, 1, .8); if (c > 1) pull(i, i - 6, (this.rx[c - 1] + this.rx[c - 2]) * (1 + r * .042), 1, 1, .12); if (r > 1) pull(i, i - COLS * 6, L * 2, 1, r > 2 ? 1 : 0, .15); }
        for (let i = COLS * 3; i < N * 3; i += 3) {
          for (const [a, b, ra, rb] of caps) { const bx = b[0] - a[0], by = b[1] - a[1], bz = b[2] - a[2], q = clamp(((X[i] - a[0]) * bx + (X[i + 1] - a[1]) * by + (X[i + 2] - a[2]) * bz) / (bx * bx + by * by + bz * bz)), dx = X[i] - a[0] - bx * q, dy = X[i + 1] - a[1] - by * q, dz = X[i + 2] - a[2] - bz * q, R = ra + (rb - ra) * q, d = out[i / 3 % COLS], al = dx * d[0] + dz * d[1], side = dx * dx + dy * dy + dz * dz - al * al; if (side < R * R) { const f = Math.min(.12, Math.sqrt(R * R - side) - al); if (f > 0) { X[i] += d[0] * f; X[i + 2] += d[1] * f; } } }          // every thread stays on its own side of the legs
          const roof = X[(i / 3 % COLS) * 3 + 1] - L * Math.floor(i / 3 / COLS) * .36; if (X[i + 1] > roof) { X[i + 1] = roof; if (O[i + 1] < roof) O[i + 1] = roof; }
          if (X[i + 1] < gy + .02) { X[i + 1] = gy + .02; O[i] += (X[i] - O[i]) * .5; O[i + 2] += (X[i + 2] - O[i + 2]) * .5; }
        }
      }
    }
    const v = C.v; for (let r = 0; r < ROWS; r++) for (let c = 0; c < COLS; c++) { const i = r * COLS + c, a = (r ? i - COLS : i) * 3, b = (r < ROWS - 1 ? i + COLS : i) * 3, l = (c ? i - 1 : i) * 3, m = (c < COLS - 1 ? i + 1 : i) * 3, n2 = V.norm(V.cross([X[m] - X[l], X[m + 1] - X[l + 1], X[m + 2] - X[l + 2]], [X[b] - X[a], X[b + 1] - X[a + 1], X[b + 2] - X[a + 2]])); v.set([X[i * 3], X[i * 3 + 1], X[i * 3 + 2], c / (COLS - 1), n2[0], n2[1], n2[2], r / (ROWS - 1), C.last[i * 3], C.last[i * 3 + 1], C.last[i * 3 + 2], 0], i * 12); } dev.queue.writeBuffer(this.coatBuf, 0, v);
  }
  makeBuffers() {
    const D = this.D, v = b64(D.v), i = b64(D.i); this.vb = buffer('hero v', v.length, BU.VERTEX | BU.COPY_DST); dev.queue.writeBuffer(this.vb, 0, v); this.ib = buffer('hero i', i.length + 2 & ~3, BU.INDEX | BU.COPY_DST); dev.queue.writeBuffer(this.ib, 0, i, 0, i.length & ~3); this.tris = D.tris * 3 & ~1;
    this.boneBuf = buffer('bones', 71 * 96, BU.STORAGE | BU.COPY_DST); this.coatBuf = buffer('coat', COLS * ROWS * 48, BU.VERTEX | BU.COPY_DST); const q = []; for (let r = 0; r < ROWS - 1; r++) for (let c = 0; c < COLS - 1; c++) { const a = r * COLS + c; q.push(a, a + 1, a + COLS, a + 1, a + COLS + 1, a + COLS); } this.coatN = q.length; this.coatIx = buffer('coat i', q.length * 2, BU.INDEX | BU.COPY_DST); dev.queue.writeBuffer(this.coatIx, 0, new Uint16Array(q));
  }
  async makePipes() {
    const r = this.ren, m = await shader('hero'), layout = dev.createPipelineLayout({ bindGroupLayouts: [r.l0, r.lVis] }), a = (n, format, offset) => ({ shaderLocation: n, format, offset }), B = [{ arrayStride: 28, attributes: [a(0, 'snorm16x4', 0), a(1, 'snorm8x4', 8), a(2, 'uint8x4', 12), a(3, 'unorm8x4', 16), a(4, 'uint8x4', 20), a(5, 'unorm8x4', 24)] }], CB = [{ arrayStride: 48, attributes: [a(0, 'float32x4', 0), a(1, 'float32x4', 16), a(2, 'float32x4', 32)] }];
    const deep = { format: 'depth32float', depthWriteEnabled: true, depthCompare: 'greater' }, sd = { format: 'depth32float', depthWriteEnabled: true, depthCompare: 'less', depthBias: 3, depthBiasSlopeScale: 2.5 }, mk = d => dev.createRenderPipelineAsync(d).catch(e => report(d.label + ': ' + e.message)), F = { module: m, entryPoint: 'fs', targets: r.gbuf }, primitive = { cullMode: 'none' };
    [this.pBody, this.pCoat, this.pBodyS, this.pCoatS] = await Promise.all([mk({ label: 'hero', layout, vertex: { module: m, entryPoint: 'vs', buffers: B }, fragment: F, primitive, depthStencil: deep }), mk({ label: 'coat', layout, vertex: { module: m, entryPoint: 'coatVS', buffers: CB }, fragment: F, primitive, depthStencil: deep }), mk({ label: 'heroS', layout, vertex: { module: m, entryPoint: 'shadowVS', buffers: B }, primitive, depthStencil: sd }), mk({ label: 'coatS', layout, vertex: { module: m, entryPoint: 'coatShadowVS', buffers: CB }, primitive, depthStencil: sd })]);
    this.g1 = r.bind(r.lVis, [this.boneBuf, r.messT.createView()]);
  }
  draw(p, shadow) { if (this.hidden) return; p.setBindGroup(0, this.ren.g0); p.setBindGroup(1, this.g1); p.setPipeline(shadow ? this.pBodyS : this.pBody); p.setVertexBuffer(0, this.vb); p.setIndexBuffer(this.ib, 'uint16'); p.drawIndexed(this.tris); p.setPipeline(shadow ? this.pCoatS : this.pCoat); p.setVertexBuffer(0, this.coatBuf); p.setIndexBuffer(this.coatIx, 'uint16'); p.drawIndexed(this.coatN); }
}
