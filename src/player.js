// ---------- moving, the camera and time ----------
const noise1 = (x, s = 0) => { const i = Math.floor(x), f = x - i, h = n => { const v = Math.sin((n + s * 57.3) * 127.1) * 43758.5453; return (v - Math.floor(v)) * 2 - 1; }, u = f * f * (3 - 2 * f); return h(i) * (1 - u) + h(i + 1) * u; };
const ease = { out: x => 1 - (1 - clamp(x)) ** 3, in: x => clamp(x) ** 3, io: x => smooth(x), back: x => { x = clamp(x) - 1; return 1 + 2.7 * x ** 3 + 1.7 * x * x; }, snap: x => 1 - (1 - clamp(x)) ** 5 };

class Player {
  constructor(G) { Object.assign(this, { G, pos: [0, .2, -16], vel: [0, 0, 0], yaw: 0, pitch: .02, r: .35, h: 1.8, ground: true, air: 0, dist: 3.3, camDist: 3.3, fov: 1.12, kick: 0, trauma: 0, fp: false, eye: [0, 1.7, -19], steps: 0, recoil: [0, 0], lean: 0, off: .55 }); }
  // Turned boxes near the player, as the graphics chip saw them a moment ago.
  boxes() {
    const { near } = this.G.phys; if (this.seen === near) return this.list; this.seen = near; const L = this.list = [], f = near.f, u = near.u; for (let i = 0; i < near.n; i++) {
      const a = i * 12, st = u[a + 7] & 7, id = u[a + 3]; if (!st) continue; const q = [f[a + 8], f[a + 9], f[a + 10], f[a + 11]], x = Q4.rot(q, [1, 0, 0]), y = Q4.rot(q, [0, 1, 0]), z = Q4.rot(q, [0, 0, 1]), h = [f[a + 4], f[a + 5], f[a + 6]];
      L.push({ p: [f[a], f[a + 1], f[a + 2]], h, x, y, z, st, id, top: f[a + 1] + Math.abs(x[1]) * h[0] + Math.abs(y[1]) * h[1] + Math.abs(z[1]) * h[2] });
    } return L;
  }
  floor(p) { return Math.max(Math.abs(p[0]), Math.abs(p[2])) > HALF ? 0 : BED; }
  push(dt) {                                                   // out of everything solid
    this.touch = false; const P = this.pos, r = this.r, L = this.boxes(); let up = 0, wall = null, high = 0;
    for (const b of L) {
      if (Math.abs(b.p[0] - P[0]) > 3 || Math.abs(b.p[2] - P[2]) > 3 || b.st === DYN && this.G.powers?.inf.on) continue;      // with Infinity on, nothing that moves can touch you
      for (let c = 0; c < 3; c++) {
        const s = [P[0], P[1] + r + c * .5 * (this.h - 2 * r), P[2]], d = V.sub(s, b.p), l = [V.dot(d, b.x), V.dot(d, b.y), V.dot(d, b.z)], q = [clamp(l[0], -b.h[0], b.h[0]), clamp(l[1], -b.h[1], b.h[1]), clamp(l[2], -b.h[2], b.h[2])]; let g = [l[0] - q[0], l[1] - q[1], l[2] - q[2]], k = Math.hypot(...g), deep = r - k;
        if (deep <= 0) continue; if (k < 1e-4) { const o = [b.h[0] - Math.abs(l[0]), b.h[1] - Math.abs(l[1]), b.h[2] - Math.abs(l[2])], m = Math.min(...o); g = [0, 0, 0]; const i = o.indexOf(m); g[i] = Math.sign(l[i]) || 1; deep = r + m; k = 1; if (deep > .8) continue; }
        const n = V.mul(V.add(V.add(V.mul(b.x, g[0]), b.y, g[1]), b.z, g[2]), 1 / k), soft = b.st === DYN ? .35 : 1; if (soft === 1 && Math.abs(n[1]) < .62) { wall = n; high = Math.max(high, b.top - P[1]); }
        if (c === 0 && n[1] < .62 && b.top - P[1] < .52 && b.top > P[1] && this.vel[1] < 2) { up = Math.max(up, b.top - P[1]); continue; }           // a step, not a wall
        P[0] += n[0] * deep * soft; P[1] += n[1] * deep * soft; P[2] += n[2] * deep * soft; const v = V.dot(this.vel, n); if (v < 0) this.vel = V.add(this.vel, n, -v * soft); if (n[1] > .55 && c === 0) this.touch = true;
      }
    }
    this.ledge = wall && high < 1.9 ? wall : null; if (up > 0) { P[1] += Math.min(up, 5.5 * dt + .01); this.touch = true; if (this.vel[1] < 0) this.vel[1] = 0; }
    const f = this.floor(P); if (P[1] <= f + .001) { P[1] = f; this.touch = true; if (this.vel[1] < 0) this.vel[1] = 0; }
  }
  move(dt, I) {
    const cy = Math.cos(this.yaw), sy = Math.sin(this.yaw), f = (I.w ? 1 : 0) - (I.s ? 1 : 0), s = (I.d ? 1 : 0) - (I.a ? 1 : 0), slow = this.G.powers?.rooted || 0; let d = [sy * f - cy * s, 0, cy * f + sy * s]; const l = Math.hypot(d[0], d[2]); if (l) d = V.mul(d, 1 / l);
    if (I.jump && !this.wasJump && this.ground) { this.vel[1] = 7.6; this.ground = false; this.G.sound?.jump(); } this.wasJump = I.jump;
    const top = (I.shift ? 11 : 5.6) * (1 - slow * .72), k = 1 - Math.exp(-(this.ground ? 12 : 2.6) * dt); this.vel[0] += (d[0] * top - this.vel[0]) * k; this.vel[2] += (d[2] * top - this.vel[2]) * k; this.vel[1] = Math.max(-60, this.vel[1] - 19 * dt);
    if (this.ledge && l && !this.ground && V.dot(d, this.ledge) < -.3) this.vel[1] = Math.max(this.vel[1], 5);           // pulls up over an edge that is within reach
    const fell = this.vel[1], n = Math.max(1, Math.ceil(V.len(this.vel) * dt / .22)); let on = false; for (let i = 0; i < n; i++) { this.pos = V.add(this.pos, this.vel, dt / n); this.push(dt / n); on ||= this.touch; }
    if (on && !this.ground && fell < -3) { this.G.hero.landT = 0; this.G.sound?.land(-fell); if (fell < -13) { this.shake(clamp(-fell / 45, .15, .6)); this.G.fx?.emit({ at: V.add(this.pos, [0, .2, 0]), r: .7, n: 40, kind: DUST, mode: RING, speed: 8, spread: .3, life: 1.8, size: .6 }); } } if (on) this.air = 0; else this.air += dt; this.ground = on; this.onAir = this.air > .12;
    this.pos[0] = clamp(this.pos[0], -145, 145); this.pos[2] = clamp(this.pos[2], -145, 145); const sp = Math.hypot(this.vel[0], this.vel[2]); if (this.ground && sp > 1) { this.steps += sp * dt; if (this.steps > (sp > 7 ? 2.5 : 1.25)) { this.steps = 0; this.G.sound?.step(sp); } }
  }
  shake(x) { this.trauma = clamp(Math.max(this.trauma, x) + x * .25, 0, 1); }
  // How far a line can go before it meets a block near the player.
  free(o, d, most, fat = .16) {
    let t = most; for (const b of this.boxes()) { if (b.st === DYN) continue; const e = V.sub(o, b.p); let a = -1e9, z = 1e9, ok = true; for (const [ax, h] of [[b.x, b.h[0] + fat], [b.y, b.h[1] + fat], [b.z, b.h[2] + fat]]) { const p = V.dot(e, ax), v = V.dot(d, ax); if (Math.abs(v) < 1e-6) { if (Math.abs(p) > h) ok = false; continue; } let t0 = (-h - p) / v, t1 = (h - p) / v; if (t0 > t1) [t0, t1] = [t1, t0]; a = Math.max(a, t0); z = Math.min(z, t1); } if (ok && a <= z && z > 0 && a < t && Math.max(b.h[0], b.h[1], b.h[2]) > .18) t = Math.max(a, 0); }
    const g = this.floor(o) + .2; if (d[1] < 0) t = Math.min(t, Math.max(0, (g - o[1]) / d[1])); return t;
  }
  camera(dt, wdt) {
    const c = this.G.cam, S = this.G.set, P = this.G.powers, w = P?.view || {}; this.trauma = Math.max(0, this.trauma - dt * 1.5); this.kick *= Math.exp(-dt * 5); this.recoil[0] *= Math.exp(-dt * 7); this.recoil[1] *= Math.exp(-dt * 7); const sh = this.trauma ** 2 * S.shake + (w.tremble || 0) * S.shake, n = k => noise1(this.G.now * 26, k);
    const sp = V.len(this.vel), fast = clamp((sp - 9) / 26), base = this.fp ? 1.25 : 1.12; this.fov = approach(this.fov, base + fast * .30 + (w.fov || 0), 6, dt); c.fov = clamp(this.fov + this.kick, .5, 2.2);
    c.yaw = this.yaw + n(1) * sh * .055; c.pitch = clamp(this.pitch + n(2) * sh * .055 + this.recoil[1], -1.5, 1.5); c.roll = n(3) * sh * .05;
    this.G.aimCam(c);
    if (this.fp) { const h = this.G.hero.head || V.add(this.pos, [0, 1.62, 0]); c.eye = V.add(V.add(h, c.fwd, .10), [0, .04 + n(4) * sh * .05, 0]); this.camDist = .3; return; }
    this.dist = approach(this.dist, w.dist || 3.25 + fast * .8, 4.5, dt); this.off = approach(this.off, w.side ?? .56, 5, dt); this.smoothY = this.smoothY === undefined || Math.abs(this.smoothY - this.pos[1]) > 3 ? this.pos[1] : approach(this.smoothY, this.pos[1], 16, dt);
    const head = [this.pos[0], this.smoothY + 1.52 + (w.up || 0), this.pos[2]], sg = this.off < 0 ? -1 : 1, a = this.free(head, V.mul(c.right, sg), Math.abs(this.off) + .1, .14) - .1, piv = V.add(head, c.right, sg * Math.max(0, Math.min(Math.abs(this.off), a))), back = V.mul(c.fwd, -1), room = Math.max(.35, this.free(piv, back, this.dist + .2) - .2); this.camDist = room < this.camDist ? approach(this.camDist, room, 30, dt) : approach(this.camDist, room, 5, dt);
    c.eye = V.add(V.add(V.add(V.add(piv, back, this.camDist), c.right, n(4) * sh * .22), c.up, n(5) * sh * .22), c.fwd, this.recoil[0]); const low = this.floor(c.eye) + .12; if (c.eye[1] < low) c.eye[1] = low;
  }
  aim() {                                                      // asks the physics what is in the crosshair
    const c = this.G.cam, p = this.G.phys, s = Math.max(.2, this.camDist + .5); p.P.set([...c.eye, 170, ...c.fwd, s], 88); const d = p.stats.aim; this.aimDist = d > 0 && d < 169 ? d : 0; this.aimAt = V.add(c.eye, c.fwd, this.aimDist || 90); return this.aimAt;
  }
}
// Time is a list of wishes; the slowest one wins, and each lets go smoothly.
class Clock {
  constructor() { this.list = []; this.rate = 1; this.dial = 1; }
  slow(rate, hold, back = .4, id) { if (id) this.list = this.list.filter(x => x.id !== id); this.list.push({ rate, t: hold, back, b: back, id }); }
  end(id) { for (const x of this.list) if (x.id === id) x.t = 0; }
  update(dt) { let r = this.dial; for (const x of this.list) { if (x.t > 0) { x.t -= dt; r = Math.min(r, x.rate); } else { x.b -= dt; r = Math.min(r, x.rate + (1 - x.rate) * smooth(1 - clamp(x.b / Math.max(x.back, 1e-3)))); } } this.list = this.list.filter(x => x.t > 0 || x.b > 0); this.rate = r; return r; }
}
