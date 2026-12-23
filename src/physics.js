// ---------- the physics engine, CPU side ----------
const MAXB = 131072, MAXA = 65536, CANDS = 24, NEARMAX = 1000;
const U_STATE = 64, U_HITS = U_STATE + MAXB, U_FREE = U_HITS + 2 * MAXB, U_EVT = U_FREE + 2 * MAXB, U_HEAD = U_EVT + MAXB;
const MAT = { concrete: 0, panel: 1, glass: 2, metal: 3, asphalt: 4, paving: 5, sign: 6, wood: 7, leaf: 8, soil: 9, car: 10, tire: 11, carglass: 12, lamp: 13, room: 14, rock: 15 };
const DENS = [2400, 1800, 2500, 700, 2300, 2400, 300, 650, 45, 1800, 190, 300, 260, 500, 260, 2600];
const FIXED = 1, DYN = 2, SLEEP = 3, ANCHOR = 8;

// Collects blocks, then finds which ones touch and glues them together.
class World {
  constructor() {
    this.n = 0; this.pose = new Float32Array(MAXB * 8); this.info = new Float32Array(MAXB * 8); this.infoU = new Uint32Array(this.info.buffer);
    this.bonds = new Uint32Array(MAXB * 8); this.state = new Uint32Array(MAXB); this.vel = new Float32Array(MAXB * 8); this.group = new Int32Array(MAXB);
  }
  // x,y,z: place in the intact structure. at: {x,y,z,yaw} moves the whole structure into the world.
  add(x, y, z, hx, hy, hz, mat, o = {}) {
    const i = this.n++, a = i * 8; if (i >= MAXB) throw new Error('too many blocks');
    let X = x, Y = y, Z = z, qy = 0, qw = 1; const at = o.at;
    if (at) { const c = Math.cos(at.yaw || 0), s = Math.sin(at.yaw || 0); X = at.x + c * x + s * z; Z = at.z - s * x + c * z; Y = at.y + y; qy = Math.sin((at.yaw || 0) / 2); qw = Math.cos((at.yaw || 0) / 2); }
    const m = 8 * hx * hy * hz * DENS[mat], dyn = o.dyn;
    this.pose.set([X, Y, Z, dyn ? 1 / m : 0, o.q ? o.q[0] : 0, o.q ? o.q[1] : qy, o.q ? o.q[2] : 0, o.q ? o.q[3] : qw], a);
    this.info.set([x, y, z, o.seed ?? (o.group ? o.group : 100000 + i), hx, hy, hz, 0], a);      // the 4th number tells structures apart
    this.infoU[a + 7] = 0x40000000 | mat | ((o.look || 0) & 0x7ffff) << 4;       // the top bit pattern keeps it an ordinary float
    this.state[i] = this.hiding ? 0 : (dyn ? DYN : FIXED) | (o.anchor ? ANCHOR : 0); this.group[i] = o.group || 0;
    if (o.v) this.vel.set(o.v, a); if (o.w) this.vel.set(o.w, a + 4);
    return i;
  }
  glue(gap = 0.03) {
    const C = 2.5, map = new Map(), I = this.info, key = (g, x, y, z) => ((g * 73856093) ^ (x * 19349663) ^ (y * 83492791) ^ (z * 49979693)) | 0;
    const cx = new Int32Array(this.n), cy = new Int32Array(this.n), cz = new Int32Array(this.n);
    for (let i = 0; i < this.n; i++) {
      if (this.group[i] < 0) continue; const a = i * 8; cx[i] = Math.floor(I[a] / C); cy[i] = Math.floor(I[a + 1] / C); cz[i] = Math.floor(I[a + 2] / C);
      const k = key(this.group[i], cx[i], cy[i], cz[i]); let l = map.get(k); if (!l) map.set(k, l = []); l.push(i);
    }
    const pi = [], pj = [], score = [];
    for (let i = 0; i < this.n; i++) {
      if (this.group[i] < 0) continue; const a = i * 8, g = this.group[i];
      for (let dx = -2; dx <= 2; dx++) for (let dy = -2; dy <= 2; dy++) for (let dz = -2; dz <= 2; dz++) {
        const l = map.get(key(g, cx[i] + dx, cy[i] + dy, cz[i] + dz)); if (!l) continue;
        for (const j of l) {
          if (j <= i || this.group[j] !== g) continue; const b = j * 8;
          const gx = Math.abs(I[a] - I[b]) - I[a + 4] - I[b + 4]; if (gx > gap) continue;
          const gy = Math.abs(I[a + 1] - I[b + 1]) - I[a + 5] - I[b + 5]; if (gy > gap) continue;
          const gz = Math.abs(I[a + 2] - I[b + 2]) - I[a + 6] - I[b + 6]; if (gz > gap) continue;
          const T = -0.03, tx = gx > T, ty = gy > T, tz = gz > T; if (tx + ty + tz !== 1) continue;     // must share a face, not an edge
          const area = tx ? gy * gz : ty ? gx * gz : gx * gy;
          const soft = [2, 6, 8, 12].includes(this.infoU[a + 7] & 15) || [2, 6, 8, 12].includes(this.infoU[b + 7] & 15);
          pi.push(i); pj.push(j); score.push(area * (ty ? 5 : 3) * (soft ? 0.05 : 1));
        }
      }
    }
    const order = new Uint32Array(pi.length).map((_, k) => k).sort((x, y) => score[y] - score[x]), used = new Uint8Array(this.n), done = new Uint8Array(pi.length); let made = 0;
    const bond = k => { const i = pi[k], j = pj[k]; if (!done[k] && used[i] < 8 && used[j] < 8) { this.bonds[i * 8 + used[i]++] = j + 1; this.bonds[j * 8 + used[j]++] = i + 1; done[k] = 1; made++; } };
    for (const k of order) if (!used[pi[k]] || !used[pj[k]]) bond(k);                  // everything gets its best bond first, so nothing is left hanging
    for (const k of order) bond(k);
    return made;
  }
}

class Physics {
  static async create(grid = { x: 96, y: 36, z: 96, cell: 2, ox: -96, oy: -8, oz: -96 }) {
    const p = new Physics(); p.grid = grid; p.cells = grid.x * grid.y * grid.z; p.sub = 6; p.supportRuns = 2; p.stats = {}; p.near = { n: 0, f: new Float32Array(0) }; p.gpuMs = 0;
    const S = BU.STORAGE | BU.COPY_DST | BU.COPY_SRC;
    p.pose = buffer('pose', MAXB * 32, S); p.prev = buffer('prev', MAXB * 32, S); p.vel = buffer('vel', MAXB * 32, S); p.info = buffer('info', MAXB * 32, S);
    p.bonds = buffer('bonds', MAXB * 32, S); p.delta = buffer('delta', MAXB * 64, S); p.cand = buffer('cand', (MAXA * CANDS / 4 + MAXB) * 16, S); p.stru = buffer('stru', MAXB * 16, S);
    p.U = buffer('U', (U_HEAD + p.cells + Math.ceil(p.cells / 256) + 1) * 4, S); p.ind = buffer('ind', 16, S | BU.INDIRECT); p.nearBuf = buffer('near', NEARMAX * 48 + 1536, S);
    p.par = buffer('params', 400, BU.UNIFORM | BU.COPY_DST);
    p.P = new Float32Array(100); p.P[96] = 80; p.loud = 80; p.heard = null; p.PI = new Uint32Array(p.P.buffer);
    const P = p.P; P[0] = 1 / 60; P[5] = -9.81; P[7] = -3; P[12] = 4; P[17] = 1; P[19] = 1; P[24] = .62; P[25] = 6.6; P[26] = .63;
    P.set([grid.ox, grid.oy, grid.oz, 1 / grid.cell], 68); p.PI.set([grid.x, grid.y, grid.z, MAXB], 72); P[79] = 0.35; P[84] = 0; P[85] = 30e6; P[86] = 1e6; P[87] = 7; P[91] = 0; P[93] = -1;
    const mod = await shader('physics');
    const l0 = dev.createBindGroupLayout({ entries: [{ binding: 0, visibility: SS.COMPUTE, buffer: { type: 'uniform' } }, ...Array.from({ length: 9 }, (_, i) => ({ binding: i + 1, visibility: SS.COMPUTE, buffer: { type: 'storage' } }))] });
    const l1 = dev.createBindGroupLayout({ entries: [{ binding: 0, visibility: SS.COMPUTE, buffer: { type: 'storage' } }] });
    const A = dev.createPipelineLayout({ bindGroupLayouts: [l0] }), B = dev.createPipelineLayout({ bindGroupLayouts: [l0, l1] });
    p.pipe = {};
    await Promise.all(['reset', 'activate', 'shatter', 'count', 'sum1', 'sum2', 'scatter', 'broad', 'integrate', 'contacts', 'joints', 'correct', 'finish', 'tally', 'hanging', 'support', 'baseline', 'sizes', 'nearby'].map(async e => {
      p.pipe[e] = await dev.createComputePipelineAsync({ label: e, layout: e === 'sizes' || e === 'nearby' ? B : A, compute: { module: mod, entryPoint: e } }).catch(x => report(e + ': ' + x.message));
    }));
    const bind = (layout, bufs) => dev.createBindGroup({ layout, entries: bufs.map((b, i) => ({ binding: i, resource: { buffer: b } })) });
    p.g0 = bind(l0, [p.par, p.pose, p.prev, p.vel, p.info, p.bonds, p.delta, p.cand, p.stru, p.U]); p.gInd = bind(l1, [p.ind]); p.gNear = bind(l1, [p.nearBuf]);
    p.ring = Array.from({ length: 4 }, () => ({ buf: buffer('stats', 256 + NEARMAX * 48 + 1536 + 16, BU.COPY_DST | BU.MAP_READ), busy: false }));
    if (dev.features.has('timestamp-query')) { p.qs = dev.createQuerySet({ type: 'timestamp', count: 2 }); p.qb = buffer('qb', 16, BU.QUERY_RESOLVE | BU.COPY_SRC); }
    return p;
  }
  load(w) {
    const q = dev.queue, n = w.n, e = dev.createCommandEncoder(); this.n0 = n; this.world = w;
    for (const b of [this.pose, this.prev, this.vel, this.info, this.bonds, this.delta, this.stru, this.U]) e.clearBuffer(b);
    q.submit([e.finish()]);
    q.writeBuffer(this.pose, 0, w.pose, 0, n * 8); q.writeBuffer(this.info, 0, w.info, 0, n * 8); q.writeBuffer(this.vel, 0, w.vel, 0, n * 8);
    q.writeBuffer(this.bonds, 0, w.bonds, 0, n * 8); q.writeBuffer(this.U, U_STATE * 4, w.state, 0, n);
    const free = new Uint32Array(MAXB - n); for (let k = 0; k < free.length; k++) free[k] = MAXB - 1 - k;
    if (free.length) q.writeBuffer(this.U, U_FREE * 4, free); q.writeBuffer(this.U, 4, new Uint32Array([free.length]));
    this.PI[3] = 0; this.P[2] = 0;
  }
  // Works out the load paths before anything happens.
  settle(k = 240) {
    dev.queue.writeBuffer(this.par, 0, this.P); const e = dev.createCommandEncoder(), p = e.beginComputePass(); p.setBindGroup(0, this.g0); p.setPipeline(this.pipe.support);
    for (let i = 0; i < k; i++) p.dispatchWorkgroups(MAXB / 256); p.setPipeline(this.pipe.baseline); p.dispatchWorkgroups(MAXB / 256); p.end(); dev.queue.submit([e.finish()]);
  }
  tick() {
    const P = this.P; P[1] = P[0] / this.sub; P[2] += P[0]; this.PI[3]++;
    dev.queue.writeBuffer(this.par, 0, P);
    const e = dev.createCommandEncoder(); e.clearBuffer(this.U, U_HEAD * 4, this.cells * 4);
    const slot = this.ring.find(r => !r.busy), time = this.qs && slot;
    const p = e.beginComputePass(time ? { timestampWrites: { querySet: this.qs, beginningOfPassWriteIndex: 0, endOfPassWriteIndex: 1 } } : {});
    const run = (k, x) => { p.setPipeline(this.pipe[k]); p.dispatchWorkgroups(x); }, ind = k => { p.setPipeline(this.pipe[k]); p.dispatchWorkgroupsIndirect(this.ind, 0); };
    p.setBindGroup(0, this.g0); p.setBindGroup(1, this.gInd);
    run('reset', 1); run('activate', MAXB / 256); run('shatter', MAXB / 64); run('count', MAXB / 256); run('sum1', Math.ceil(this.cells / 16384)); run('sum2', 1); run('scatter', MAXB / 256); run('sizes', 1); ind('broad');
    for (let s = 0; s < this.sub; s++) { ind('integrate'); ind('contacts'); ind('correct'); ind('joints'); ind('correct'); ind('finish'); }
    ind('tally'); run('hanging', MAXB / 1024); for (let s = 0; s < this.supportRuns; s++) run('support', MAXB / 256);
    p.setBindGroup(1, this.gNear); run('nearby', MAXB / 256); p.end();
    if (slot) {
      e.copyBufferToBuffer(this.U, 0, slot.buf, 0, 256); e.copyBufferToBuffer(this.nearBuf, 0, slot.buf, 256, NEARMAX * 48 + 1536);
      if (time) { e.resolveQuerySet(this.qs, 0, 2, this.qb, 0); e.copyBufferToBuffer(this.qb, 0, slot.buf, 256 + NEARMAX * 48 + 1536, 16); }
    }
    dev.queue.submit([e.finish()]);
    if (slot) {
      slot.busy = true; slot.buf.mapAsync(GPUMapMode.READ).then(() => {
        const r = slot.buf.getMappedRange(), c = new Uint32Array(r.slice(0, 256)), n = Math.min(c[15], NEARMAX);
        this.stats = { active: c[0], free: c[1], sleep: c[2], fixed: c[3], erased: c[4], breaks: c[5], impact: c[6], maxv: c[7] / 100, eaten: c[8], held: c[9], near: c[10] === 0xffffffff ? -1 : c[10] / 1e7, splits: c[11], events: c[12], ballKg: c[13], fallen: c[14], aim: c[16] === 0xffffffff ? -1 : c[16] / 1000 };
        const nb = r.slice(256, 256 + n * 48); this.near = { n, f: new Float32Array(nb), u: new Uint32Array(nb) };
        { const a = r.slice(256 + NEARMAX * 48, 256 + NEARMAX * 48 + 1536), f = new Float32Array(a), u = new Uint32Array(a), L = [], hits = Math.min(c[17], 48), brk = Math.min(c[12], 48); for (let k = 0; k < hits; k++) { const w = u[k * 4 + 3]; L.push({ p: [f[k * 4], f[k * 4 + 1], f[k * 4 + 2]], m: w & 15, r: (w >>> 4 & 1023) / 250, hit: (w >>> 14) * 4 }); } for (let k = 48; k < 48 + brk; k++) { const w = u[k * 4 + 3]; if (w) L.push({ p: [f[k * 4], f[k * 4 + 1], f[k * 4 + 2]], m: w & 15, r: (w >>> 4 & 1023) / 250, broke: true }); } this.heard = L; this.loud = Math.max(40, Math.min(60000, this.loud * (c[17] > 60 ? 1.35 : c[17] < 22 ? .9 : 1))); this.P[96] = this.loud; }      // where things hit and broke, for the ears
        if (time) { const t = new BigUint64Array(r.slice(256 + NEARMAX * 48 + 1536)); this.gpuMs = Number(t[1] - t[0]) / 1e6; }
        slot.buf.unmap(); slot.busy = false;
      }).catch(() => {});
    }
  }
  // One step with every stage timed on its own. For tuning.
  async profile() {
    const names = [], qs = dev.createQuerySet({ type: 'timestamp', count: 256 }), qb = buffer('prof', 2048, BU.QUERY_RESOLVE | BU.COPY_SRC), P = this.P; P[1] = P[0] / this.sub; this.PI[3]++;
    dev.queue.writeBuffer(this.par, 0, P); const e = dev.createCommandEncoder(); e.clearBuffer(this.U, U_HEAD * 4, this.cells * 4);
    const run = (k, x) => { const i = names.length * 2, p = e.beginComputePass({ timestampWrites: { querySet: qs, beginningOfPassWriteIndex: i, endOfPassWriteIndex: i + 1 } }); names.push(k); p.setBindGroup(0, this.g0); p.setBindGroup(1, k === 'nearby' ? this.gNear : this.gInd); p.setPipeline(this.pipe[k]); x ? p.dispatchWorkgroups(x) : p.dispatchWorkgroupsIndirect(this.ind, 0); p.end(); };
    run('reset', 1); run('activate', MAXB / 256); run('shatter', MAXB / 64); run('count', MAXB / 256); run('sum1', Math.ceil(this.cells / 16384)); run('sum2', 1); run('scatter', MAXB / 256); run('sizes', 1); run('broad');
    for (let s = 0; s < this.sub; s++) for (const k of ['integrate', 'contacts', 'correct', 'joints', 'correct', 'finish']) run(k);
    run('tally'); run('hanging', MAXB / 1024); run('support', MAXB / 256); run('nearby', MAXB / 256);
    e.resolveQuerySet(qs, 0, names.length * 2, qb, 0); dev.queue.submit([e.finish()]); const t = new BigUint64Array(await readBuffer(qb, names.length * 16)), r = {};
    names.forEach((k, i) => r[k] = (r[k] || 0) + Number(t[i * 2 + 1] - t[i * 2]) / 1e6); return r;
  }
  // Puts a block that was kept aside into the world, moving.
  spawn(i, p, q, v, w, glued) {
    const W = this.world, I = W.info, m = 8 * I[i * 8 + 4] * I[i * 8 + 5] * I[i * 8 + 6] * DENS[W.infoU[i * 8 + 7] & 15], d = dev.queue, o = i * 32; d.writeBuffer(this.pose, o, new Float32Array([...p, 1 / m, ...q])); if (this.was) d.writeBuffer(this.was, o, new Float32Array([...p, 1 / m, ...q])); d.writeBuffer(this.vel, o, new Float32Array([...v, 0, ...w, 0]));
    d.writeBuffer(this.info, o, W.info, i * 8, 8); d.writeBuffer(this.bonds, o, glued ? W.bonds : new Uint32Array(8), glued ? i * 8 : 0, 8); d.writeBuffer(this.delta, i * 64, new Float32Array(4)); d.writeBuffer(this.U, (U_HITS + i) * 4, new Uint32Array(1)); d.writeBuffer(this.U, (U_STATE + i) * 4, new Uint32Array([DYN | 16]));
  }
  async sync() { await dev.queue.onSubmittedWorkDone(); await new Promise(r => setTimeout(r, 5)); }
}
