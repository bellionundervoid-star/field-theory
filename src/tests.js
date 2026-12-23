// ---------- physics checks: open the page with ?test ----------
async function runTests(only) {
  document.body.innerHTML = '<pre id="log" style="color:#cde;background:#0b0e14;font:14px/1.5 ui-monospace,monospace;padding:20px;margin:0;min-height:100vh"></pre>';
  const out = [], show = s => { document.getElementById('log').textContent += s + '\n'; };
  const check = (name, pass, detail) => { out.push({ name, pass, detail }); show(`${pass ? 'PASS' : 'FAIL'}  ${name}\n      ${detail}`); };
  const ph = await Physics.create(), base = ph.P.slice();
  if (errors.length) { show('FAIL  the shaders do not compile\n' + errors.filter(e => /wgsl:\d+/.test(e)).slice(0, 6).join('\n')); return window.__tests = [{ name: 'shaders', pass: false, detail: errors[0] }]; }
  const fresh = (bed = 0) => { ph.P.set(base); ph.P[7] = bed; ph.sub = 6; return new World(); };
  const go = async s => { const n = Math.round(s * 60); for (let i = 0; i < n; i++) { ph.tick(); if (i % 20 === 19) await dev.queue.onSubmittedWorkDone(); } await ph.sync(); };
  const poses = async n => new Float32Array(await readBuffer(ph.pose, n * 32)), vels = async n => new Float32Array(await readBuffer(ph.vel, n * 32));
  const states = async n => new Uint32Array(await readBuffer(ph.U, n * 4, U_STATE * 4)).map(x => x & 7);
  const T = {
    async fall() {
      const w = fresh(); w.add(0, 80, 0, .5, .5, .5, MAT.concrete, { dyn: 1 }); ph.load(w); await go(3);
      let y = 80, v = 0; for (let i = 0; i < 3e5; i++) { v += (-9.81 + .63 * v * v / 2400) * 1e-5; y += v * 1e-5; }
      const p = await poses(1); check('Free fall, 3 seconds, with air drag', Math.abs(p[1] - y) < .15, `fell ${(80 - p[1]).toFixed(3)} m, exact answer ${(80 - y).toFixed(3)} m`);
    },
    async crash() {
      const w = fresh(-50); ph.P[26] = 0; ph.P[5] = 0; w.add(-2, 0, 0, .5, .5, .5, MAT.metal, { dyn: 1, v: [6, 0, 0, 0] }); w.add(2, .1, .05, .25, .25, .25, MAT.metal, { dyn: 1, v: [-6, 0, 0, 0] });
      const m = [700, 87.5]; ph.load(w); await go(1.2); const v = await vels(2), P0 = 6 * m[0] - 6 * m[1], P1 = v[0] * m[0] + v[8] * m[1];
      const E0 = .5 * 36 * (m[0] + m[1]), E1 = .5 * m[0] * (v[0] ** 2 + v[1] ** 2 + v[2] ** 2) + .5 * m[1] * (v[8] ** 2 + v[9] ** 2 + v[10] ** 2);
      check('Head-on crash keeps momentum', Math.abs(P1 / P0 - 1) < .03 && E1 <= E0, `${P0.toFixed(0)} -> ${P1.toFixed(0)} kg m/s, energy ${(E0 / 1e3).toFixed(1)} -> ${(E1 / 1e3).toFixed(1)} kJ, speeds ${v[0].toFixed(2)} and ${v[8].toFixed(2)}`);
    },
    async stack() {
      const w = fresh(); for (let i = 0; i < 12; i++) w.add(0, .125 + i * .25, 0, 1, .125, 1, MAT.concrete, { dyn: 1 }); ph.load(w); await go(5);
      const p = await poses(12), s = await states(12); let d = 0; for (let i = 0; i < 12; i++) d = Math.max(d, Math.hypot(p[i * 8], p[i * 8 + 2]));
      check('A stack of 12 slabs stays standing', d < .05 && Math.abs(p[11 * 8 + 1] - 2.875) < .05, `top at ${p[89].toFixed(3)} m (should be 2.875), sideways drift ${(d * 100).toFixed(2)} cm, asleep ${s.filter(x => x === SLEEP).length}/12`);
    },
    async chunk() {
      const w = fresh(-90); ph.P[26] = 0; ph.P[5] = 0; const W = [.8, 2.5, 1.2], V = [3, 1, -2]; let n = 0;
      for (let x = 0; x < 5; x++) for (let y = 0; y < 3; y++) for (let z = 0; z < 2; z++, n++) { const r = [x - 2, y - 1, z - .5]; w.add(r[0], r[1], r[2], .5, .5, .5, MAT.concrete, { dyn: 1, group: 1, v: [V[0] + W[1] * r[2] - W[2] * r[1], V[1] + W[2] * r[0] - W[0] * r[2], V[2] + W[0] * r[1] - W[1] * r[0], 0], w: [...W, 0] }); }
      const bonds = w.glue(); ph.load(w); await go(2.5); const p = await poses(n), v = await vels(n); let worst = 0; const m = [0, 0, 0];
      for (let i = 0; i < n; i++) { for (let k = 0; k < 3; k++) m[k] += v[i * 8 + k] / n; for (let j = 0; j < i; j++) { const d = Math.hypot(...[0, 1, 2].map(k => p[i * 8 + k] - p[j * 8 + k])), e = Math.hypot(...[0, 1, 2].map(k => w.info[i * 8 + k] - w.info[j * 8 + k])); worst = Math.max(worst, Math.abs(d - e)); } }
      const drift = Math.hypot(m[0] - 3, m[1] - 1, m[2] + 2); check('A spinning 30-block chunk holds its shape', worst < .02 && drift < .12 && ph.stats.breaks === 0, `largest distortion ${(worst * 1000).toFixed(1)} mm, ${bonds} bonds, ${ph.stats.breaks} broken, average speed off by ${drift.toFixed(3)} m/s`);
    },
    async orbit() {
      const w = fresh(-90), GM = 24000, r = 20, eps = 1, a = GM * r / (r * r + eps * eps) ** 1.5, v = Math.sqrt(a * r), T = 2 * Math.PI * r / v;
      ph.P[5] = 0; ph.P[26] = 0; w.add(r, 20, 0, .5, .5, .5, MAT.concrete, { dyn: 1, v: [0, 0, v, 0] }); ph.load(w); ph.P.set([0, 20, 0, GM, eps, 0, 0, 1], 8);
      let turn = 0, last = 0, t = 0, rmin = 1e9, rmax = 0; while (turn < 2 * Math.PI && t < 9) { ph.tick(); t += 1 / 60; const p = await poses(1), an = Math.atan2(p[2], p[0]); let d = an - last; if (d < -Math.PI) d += 2 * Math.PI; if (d > Math.PI) d -= 2 * Math.PI; turn += d; last = an; const q = Math.hypot(p[0], p[2]); rmin = Math.min(rmin, q); rmax = Math.max(rmax, q); }
      check('Orbit around Blue matches Kepler', Math.abs(t / T - 1) < .03, `one lap ${t.toFixed(2)} s, Kepler says ${T.toFixed(2)} s, radius stayed ${rmin.toFixed(2)}-${rmax.toFixed(2)} m`);
    },
    async blast() {                                             // the front of 1 t of TNT passes rings of blocks: when does it reach them, and how hard does it push?
      const w = fresh(-90); ph.P[5] = 0; ph.P[26] = 0; const D = [15, 25, 40, 60], K = 40, at = [0, 40, 0], c = 343, E = TNT, tc = (.4 ** 5 * E / 1.2 / c ** 5) ** (1 / 3), R = t => t <= tc ? (E * t * t / 1.2) ** .2 : (E * tc * tc / 1.2) ** .2 + c * (t - tc), J = r => 9e4 / (r + 1.2);
      for (const d of D) for (let k = 0; k < K; k++) w.add(Math.sin(k / K * 6.2832) * d, 40, Math.cos(k / K * 6.2832) * d, .4, .4, .4, MAT.metal, { dyn: 1 }); ph.load(w); const seen = D.map(() => 0), v = D.map(() => 0); let was = 0;
      for (let n = 1; n < 24; n++) { const now = R(n / 60); ph.P.set([...at, 1], 36); ph.P.set([was, now, J(now)], 52); was = now; ph.tick(); const q = await vels(w.n); D.forEach((d, i) => { if (seen[i]) return; let s = 0; for (let k = 0; k < K; k++) { const j = (i * K + k) * 8; s += Math.hypot(q[j], q[j + 1], q[j + 2]) / K; } if (s > .05) { seen[i] = n; v[i] = s; } }); } ph.P[39] = 0;
      const due = D.map(d => { let t = 0; while (R(t) < d) t += 1e-5; return t; }), want = D.map(d => J(d) * .64 / (.512 * 700) * Math.hypot(1, .18)), late = Math.max(...due.map((t, i) => Math.abs(seen[i] / 60 - t))), off = Math.max(...want.map((x, i) => Math.abs(v[i] / x - 1)));
      check('A blast front arrives on time and pushes as hard as it should', late < .018 && off < .08, D.map((d, i) => `${d} m: after ${(due[i] * 1000).toFixed(0)} ms (seen in the step ending at ${(seen[i] / 60 * 1000).toFixed(0)}), ${v[i].toFixed(1)} m/s (${want[i].toFixed(1)})`).join('; '));
    },
    async light() {                                             // the same code that bends the picture around Blue, with the number of steps the picture uses
      const pipe = await dev.createComputePipelineAsync({ layout: 'auto', compute: { module: await shader('bend'), entryPoint: 'bend' } });
      const cast = async rows => { const a = new Float32Array(rows.flat()), b = buffer('rays', a.byteLength, BU.STORAGE | BU.COPY_SRC | BU.COPY_DST); dev.queue.writeBuffer(b, 0, a); const e = dev.createCommandEncoder(), p = e.beginComputePass(); p.setPipeline(pipe); p.setBindGroup(0, dev.createBindGroup({ layout: pipe.getBindGroupLayout(0), entries: [{ binding: 0, resource: { buffer: b } }] })); p.dispatchWorkgroups(Math.ceil(rows.length / 64)); p.end(); dev.queue.submit([e.finish()]); return new Float32Array(await readBuffer(b, a.byteLength)); };
      const N = 8192, B = i => 2.3 + .6 * i / N, a = await cast(Array.from({ length: N }, (_, i) => [B(i), Math.sqrt(121 - B(i) ** 2), 11, 56])); let edge = 0; for (let i = 0; i < N; i++) if (a[i * 4 + 1] > .5) edge = B(i);
      const bs = [8, 20, 60], turn = await cast(bs.map(b => [b, 4000, 4000, 4000])), exact = bs.map(b => 2 / b + 15 * Math.PI / 16 / b ** 2 + 16 / 3 / b ** 3), off = Math.max(...bs.map((b, i) => Math.abs(turn[i * 4] / exact[i] - 1))), crit = Math.sqrt(27) / 2;
      check('Light bends around Blue as Einstein says', Math.abs(edge / crit - 1) < .015 && off < .02, `shadow radius ${edge.toFixed(3)} horizon radii (exact ${crit.toFixed(3)}). Turned by ${bs.map((b, i) => `${(turn[i * 4] * 57.2958).toFixed(2)} degrees at ${b} radii (${(exact[i] * 57.2958).toFixed(2)})`).join(', ')}`);
    },
    async infinity() {                                          // the space left has to shrink like 1 / (1 + vt/L): then it never gets to nothing
      const w = fresh(-90); ph.P[5] = 0; w.add(9, 10, 0, .3, .3, .3, MAT.concrete, { dyn: 1, v: [-20, 0, 0, 0] }); ph.load(w); ph.P.set([0, 10, 0, 1, 1, 6, 0, 0], 20); ph.P.set([0, 9, 0, .35, 0, 0, 0, 1.8], 76);
      await go(.2); const rows = []; let worst = 0, r0 = 0; for (let k = 0; k < 6; k++) { const p = await poses(1), r = p[0] - 1.3; if (k) worst = Math.max(worst, Math.abs((1 / r - 1 / r0) / (20 / 25 * .1) - 1)); r0 = r; rows.push(r.toFixed(2)); await go(.1); }
      await go(4); const far = (await poses(1))[0] - 1.3, v = (await vels(1))[0]; await go(6); const far2 = (await poses(1))[0] - 1.3; ph.P[23] = ph.P[83] = 0; await go(.25); const x = (await poses(1))[0];      // field off, and nobody standing in the way
      check('Infinity: always closer, never there', worst < .03 && far > 0 && far2 > 0 && far2 < far && x < 0, `largest difference from the exact law ${(worst * 100).toFixed(1)}%, space left every 0.1 s: ${rows.join(', ')} m. After 4 more seconds ${far.toFixed(3)} m, after 10 ${far2.toFixed(3)} m. It still "flies" at ${(-v).toFixed(1)} m/s and does so again once the field is off.`);
    },
    async crowd() {                                             // everything at once, from all sides, while you stand, walk and run
      const w = fresh(0); let s = 11; const R = () => (s = (s * 16807) % 2147483647) / 2147483647; const aim = (x, y, z, v) => { const d = [-x + R() * 1.4 - .7, 1 - y + R() * 1.6 - .8, -z + R() * 1.4 - .7], l = Math.hypot(...d); return [d[0] / l * v, d[1] / l * v + 1.5, d[2] / l * v, 0]; };
      for (let i = 0; i < 2400; i++) { const a = R() * 6.2832, h = R() * .9, D = 9 + 46 * R(), x = Math.cos(a) * D, z = Math.sin(a) * D, y = 1 + h * D * .6, big = i % 12 === 0, e = big ? [1.2, .14, .9] : [.08 + .4 * R() * R(), .08 + .3 * R() * R(), .08 + .4 * R() * R()]; w.add(x, y, z, ...e, i % 3 ? MAT.concrete : MAT.metal, { dyn: 1, v: aim(x, y, z, 18 + 27 * R()), w: [R() * 8 - 4, R() * 8 - 4, R() * 8 - 4, 0] }); }
      for (let g = 1; g < 11; g++) { const a = g * .63, x = Math.cos(a) * 26, z = Math.sin(a) * 26, v = aim(x, 6, z, 28); for (let k = 0; k < 24; k++) w.add(x + (k % 4) * .8 - 1.2, 6 + (k >> 2) % 3 * .5, z + (k > 11 ? .8 : 0), .4, .25, .4, MAT.car, { dyn: 1, group: g, v }); } w.glue(); ph.load(w);
      const me = [0, 0, 0], set = (vx, vz) => { ph.P.set([me[0], .95, me[2], 1, .62, 6.6], 20); ph.P.set([...me, .35, vx, 0, vz, 1.8], 76); };
      // measured here in another way than on the graphics chip: 63 points along the body against every box
      const least = async () => { const n = MAXB - ph.stats.free, N = Math.min(MAXB, w.n + 60000), p = new Float32Array(await readBuffer(ph.pose, MAXB * 32)), I = new Float32Array(await readBuffer(ph.info, MAXB * 32)), S = await states(MAXB); let m = 99, near = 0, bad = 0; for (let i = 0; i < MAXB; i++) { if (S[i] !== DYN) continue; const o = i * 8, dx = p[o] - me[0], dz = p[o + 2] - me[2], r = Math.hypot(I[o + 4], I[o + 5], I[o + 6]); if (!(Math.hypot(dx, dz) < 9 + r)) { if (p[o] !== p[o]) bad++; continue; } const q = [p[o + 4], p[o + 5], p[o + 6], p[o + 7]], X = Q4.rot(q, [1, 0, 0]), Y = Q4.rot(q, [0, 1, 0]), Z = Q4.rot(q, [0, 0, 1]); let g = 99; for (let k = 0; k < 63; k++) { const c = [me[0] - p[o], .33 + k * .02 - p[o + 1], me[2] - p[o + 2]], l = [V.dot(c, X), V.dot(c, Y), V.dot(c, Z)]; g = Math.min(g, Math.hypot(Math.max(0, Math.abs(l[0]) - I[o + 4]), Math.max(0, Math.abs(l[1]) - I[o + 5]), Math.max(0, Math.abs(l[2]) - I[o + 6]))); } m = Math.min(m, g); if (g < 4) near++; } return { m, near, bad }; };
      const run = async (sec, vx, vz) => { let m = 99, near = 0, bad = 0; for (let i = 0; i < sec * 60; i++) { me[0] += vx / 60; me[2] += vz / 60; set(vx, vz); ph.tick(); if (i % 12 === 11) { const l = await least(); m = Math.min(m, l.m); near = Math.max(near, l.near); bad += l.bad; } } return { m, near, bad }; };
      const a = await run(2.4, 0, 0), b = await run(1.2, 5.6, 0), c = await run(1.2, 0, 11), ok = x => x.m > .60 && !x.bad; const held = ph.stats.held; ph.P[23] = 0; let hit = 99; for (let i = 0; i < 24; i++) { ph.tick(); if (i % 6 === 5) hit = Math.min(hit, (await least()).m); }
      check('Infinity holds against 2,640 pieces at once', ok(a) && ok(b) && ok(c) && a.near > 60 && hit < .5, `closest any surface came to the middle of the body: standing ${a.m.toFixed(3)} m, walking ${b.m.toFixed(3)} m, running ${c.m.toFixed(3)} m (0.62 is the line). Up to ${Math.max(a.near, b.near, c.near)} pieces hung within 4 m, ${held} held at the end. With the field off, the next one came to ${hit.toFixed(2)} m within 0.4 s.`);
    },
    async pile() {
      const w = fresh(); let s = 7; const R = () => (s = (s * 16807) % 2147483647) / 2147483647;
      for (let i = 0; i < 400; i++) { const e = .25 + .3 * R(); w.add((i % 5 - 2) * 1.35 + R() * .2, 1 + Math.floor(i / 25) * 1.3, (Math.floor(i / 5) % 5 - 2) * 1.35 + R() * .2, e, e * (.5 + .5 * R()), e * (.6 + .4 * R()), MAT.concrete, { dyn: 1, w: [R() * 4 - 2, R() * 4 - 2, R() * 4 - 2, 0] }); }
      for (const [x, z, a, b] of [[-4.5, 0, .5, 5], [4.5, 0, .5, 5], [0, -4.5, 4, .5], [0, 4.5, 4, .5]]) for (let y = 0; y < 6; y++) for (let k = -4; k <= 4; k++) w.add(a < 1 ? x : k, y + .5, a < 1 ? k : z, a < 1 ? .5 : .5, .5, .5, MAT.rock, { anchor: 1 });
      ph.load(w); await go(14); const p = await poses(400), S = await states(400); let low = 9, top = 0; for (let i = 0; i < 400; i++) { low = Math.min(low, p[i * 8 + 1]); top = Math.max(top, p[i * 8 + 1]); }
      const live = S.filter(x => x === DYN).length; check('400 blocks dropped in a pit come to rest', low > .05 && live < 24, `lowest ${low.toFixed(2)} m, highest ${top.toFixed(2)} m, still moving ${live}, pieces now ${MAXB - ph.stats.free - w.n + 400}`);
    },
    async tower() {
      const w = fresh(-.01); const F = 8; for (let f = 0; f < F; f++) { const y = f * 3; for (let i = 0; i < 4; i++) for (let k = 0; k < 4; k++) w.add(i * 4, y + 1.375, k * 4, .25, 1.375, .25, MAT.concrete, { anchor: f === 0, group: 1 }); for (let i = 0; i < 7; i++) for (let k = 0; k < 7; k++) w.add(i * 2, y + 2.875, k * 2, 1, .125, 1, MAT.concrete, { group: 1 }); }
      const bonds = w.glue(); ph.load(w); ph.settle(300); const st = new Float32Array(await readBuffer(ph.stru, w.n * 16)); let far = 0, str = 0; for (let i = 0; i < w.n; i++) { far = Math.max(far, st[i * 4]); str = Math.max(str, st[i * 4 + 3]); }
      let base = 0; for (let i = 0; i < 16; i++) base += st[i * 4 + 1]; let mass = 0; for (let i = 0; i < w.n; i++) mass += 8 * w.info[i * 8 + 4] * w.info[i * 8 + 5] * w.info[i * 8 + 6] * 2400;
      check('The 16 ground columns carry the whole tower', Math.abs(base / mass - 1) < .05, `${(base / 1e3).toFixed(0)} t on the columns, tower weighs ${(mass / 1e3).toFixed(0)} t, longest load path ${far.toFixed(1)}, highest stress ${(str * 100).toFixed(0)}% of strength, ${bonds} bonds`);
      ph.P[84] = Math.max(26, far * 1.5); await go(3); check('An untouched tower does not move', ph.stats.active === 0 && ph.stats.fixed === w.n, `${ph.stats.fixed}/${w.n} blocks still in place`);
      ph.P.set([-2, 1.4, 0, 1.6, 9.5, 1.4, 12, 1], 28); ph.P.set([-2, 1.4, 4, 1.6], 28); await go(.05); ph.P.set([-2, 1.4, 0, 1.8, 14, 1.4, 0, 1], 28); await go(.05); ph.P.set([-2, 1.4, 8, 1.8, 14, 1.4, 8, 1], 28); await go(.05); ph.P[35] = 0;
      await go(9); const p = await poses(w.n), S = await states(w.n); let top = 0; for (let i = 0; i < w.n; i++) if (S[i]) top = Math.max(top, p[i * 8 + 1]);
      check('It comes down once its columns are erased', top < 17, `highest block was 23.9 m, now ${top.toFixed(1)} m. ${ph.stats.fallen} blocks lost their support, ${ph.stats.breaks} bonds snapped, ${ph.stats.splits} blocks shattered, ${ph.stats.fixed} still standing`);
    },
    async speed() {
      const w = fresh(); let n = 0; for (let y = 0; y < 12; y++) for (let x = 0; x < 40; x++) for (let z = 0; z < 40; z++, n++) w.add(x * 1.3 - 26, 1 + y * 1.3, z * 1.3 - 26, .45, .4, .5, MAT.concrete, { dyn: 1, w: [x % 3 - 1, 0, z % 3 - 1, 0] });
      ph.load(w); const ms = [], t0 = performance.now(); for (let i = 0; i < 150; i++) { ph.tick(); if (i % 5 === 4) { await dev.queue.onSubmittedWorkDone(); await new Promise(r => setTimeout(r)); ms.push(ph.gpuMs); } } await ph.sync();
      check('Speed with ' + n + ' blocks falling and hitting at once', Math.max(...ms) < 40, `GPU time per step ${ms.filter((_, i) => i % 4 === 3).map(x => x.toFixed(1)).join(', ')} ms, wall ${((performance.now() - t0) / 150).toFixed(1)} ms per step, fastest block ${ph.stats.maxv} m/s. By stage: ${Object.entries(await ph.profile()).map(([k, v]) => k + ' ' + v.toFixed(2)).join(', ')}`);
    },
  };
  for (const k of Object.keys(T)) if (!only || only.split(',').includes(k)) { try { await T[k](); } catch (e) { check(k, false, e.stack); } }
  if (errors.length) check('No graphics errors', false, errors.slice(0, 4).join('\n')); show(`\n${out.filter(x => x.pass).length} passed, ${out.filter(x => !x.pass).length} failed`);
  window.__tests = out; return out;
}
