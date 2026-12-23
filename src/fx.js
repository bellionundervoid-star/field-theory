// ---------- effects: particles, ribbons of light, bent pictures ----------
const DUST = 0, SPARK = 1, MOTE = 2, PETAL = 3, GLITTER = 4, SMOKE = 5, CHIP = 6;        // kinds of particle
const BURST = 0, INWARD = 1, RING = 2, LINE = 3, BOX = 4;                                // ways to be born
const ND = 7168, NB = 40960, WINDS = 28, WS = 20;

class FX {
  static async create(ren, phys) {
    const x = new FX(); Object.assign(x, { ren, phys, em: [], tickSeen: -1, winds: new Float32Array(WINDS * WS), alive: 0, warpOn: false }); const S = BU.STORAGE | BU.COPY_DST;
    x.pt = buffer('particles', (ND + NB) * 48, S); x.hd = buffer('heads', 16, S); x.emb = buffer('emitters', 2048, BU.UNIFORM | BU.COPY_DST); x.wb = buffer('winds', WINDS * WS * 4, S); x.emv = new Float32Array(512);
    const L = e => dev.createBindGroupLayout({ entries: e }), C = SS.COMPUTE, V = SS.VERTEX, FR = SS.FRAGMENT, ro = { type: 'read-only-storage' }, st = { type: 'storage' };
    const lc = L([{ binding: 0, visibility: C, buffer: {} }, { binding: 1, visibility: C, buffer: st }, { binding: 2, visibility: C, buffer: st }, { binding: 3, visibility: C, buffer: {} }, ...[4, 5, 6, 7].map(b => ({ binding: b, visibility: C, buffer: ro })), { binding: 8, visibility: C, texture: { viewDimension: '3d' } }, { binding: 9, visibility: C, sampler: {} }]);
    const depth = b => ({ binding: b, visibility: V | FR, texture: { sampleType: 'depth' } }); x.lp = L([{ binding: 0, visibility: V, buffer: ro }, depth(1), depth(2)]); x.lw = L([{ binding: 0, visibility: V, buffer: ro }, depth(1)]);
    const [parts, draw, rib, warp] = await Promise.all(['parts', 'partsdraw', 'ribbon', 'warp'].map(shader)), PL = (...l) => dev.createPipelineLayout({ bindGroupLayouts: l }), rp = d => dev.createRenderPipelineAsync(d).catch(e => report(d.label + ': ' + e.message)), H = 'rgba16float';
    const add = { color: { srcFactor: 'one', dstFactor: 'one' }, alpha: { srcFactor: 'zero', dstFactor: 'one' } }, sum = { color: { srcFactor: 'one', dstFactor: 'one' }, alpha: { srcFactor: 'one', dstFactor: 'one' } }, dim = { color: { srcFactor: 'zero', dstFactor: 'one-minus-src' }, alpha: { srcFactor: 'zero', dstFactor: 'one-minus-src' } }, over = { color: { srcFactor: 'one', dstFactor: 'one-minus-src-alpha' }, alpha: { srcFactor: 'zero', dstFactor: 'one' } }, mixA = { color: { srcFactor: 'src-alpha', dstFactor: 'one-minus-src-alpha' }, alpha: { srcFactor: 'zero', dstFactor: 'one' } };
    const behind = { format: 'depth32float', depthWriteEnabled: false, depthCompare: 'greater' };
    x.pipe = {}; const jobs = {
      dust: rp({ label: 'dust', layout: PL(ren.l0, x.lp), vertex: { module: draw, entryPoint: 'dustVS' }, fragment: { module: draw, entryPoint: 'dustFS', targets: [{ format: H, blend: sum }, { format: 'r8unorm', blend: dim }] } }),
      sparks: rp({ label: 'sparks', layout: PL(ren.l0, x.lp), vertex: { module: draw, entryPoint: 'sparkVS' }, fragment: { module: draw, entryPoint: 'sparkFS', targets: [{ format: H, blend: over }] }, depthStencil: behind }),
      ribbon: rp({ label: 'ribbon', layout: PL(ren.l0, x.lw), vertex: { module: rib, entryPoint: 'vs' }, fragment: { module: rib, entryPoint: 'fs', targets: [{ format: H, blend: over }] }, primitive: { topology: 'triangle-strip' }, depthStencil: behind }),
      comp: rp({ label: 'dust over', layout: PL(ren.l0, ren.lPost), vertex: { module: warp, entryPoint: 'full' }, fragment: { module: warp, entryPoint: 'dust', targets: [{ format: H, blend: mixA }] } }),
      warp: rp({ label: 'warp', layout: PL(ren.l0, ren.lPost), vertex: { module: warp, entryPoint: 'full' }, fragment: { module: warp, entryPoint: 'warp', targets: [{ format: H }] } }),
    };
    for (const e of ['broke', 'trail', 'emit', 'flow']) jobs[e] = dev.createComputePipelineAsync({ label: e, layout: PL(lc), compute: { module: parts, entryPoint: e } }).catch(m => report(e + ': ' + m.message));
    await Promise.all(Object.entries(jobs).map(async ([k, p]) => { x.pipe[k] = await p; }));
    x.gc = ren.bind(lc, [ren.ub, x.pt, x.hd, x.emb, phys.pose, phys.vel, phys.info, phys.U, ren.noise.createView(), ren.rep]);
    const views = () => { x.gp = ren.bind(x.lp, [x.pt, ren.view(ren.gZ), ren.view(ren.sm[1])]); x.gw = ren.bind(x.lw, [x.wb, ren.view(ren.gZ)]); }; views(); ren.onResize = () => { views(); x.air?.onResize(); }; ren.before = (e, dt) => { x.move(e); x.air?.step(e, dt, x.look || [0, 0, 0], ren.time, x.stir); x.mess?.step(e, dt); }; ren.extraGlow = (e, quad) => x.draw(e, quad); return x;
  }
  // Rain needs to know where walls and roofs are, so it starts after the air.
  async makeRain(air) {
    const m = await shader('rain'), r = this.ren, N = this.drops = 40960, H = 'rgba16float', L = this.lr = dev.createBindGroupLayout({ entries: [{ binding: 1, visibility: SS.VERTEX, buffer: { type: 'read-only-storage' } }, { binding: 4, visibility: SS.VERTEX, texture: { viewDimension: '3d' } }, { binding: 5, visibility: SS.VERTEX, buffer: {} }] });
    this.db = buffer('drops', N * 32, BU.STORAGE | BU.COPY_DST); const [c, d] = await Promise.all([dev.createComputePipelineAsync({ label: 'shower', layout: 'auto', compute: { module: m, entryPoint: 'shower' } }), dev.createRenderPipelineAsync({ label: 'rain', layout: dev.createPipelineLayout({ bindGroupLayouts: [r.l0, L] }), vertex: { module: m, entryPoint: 'rainVS' }, fragment: { module: m, entryPoint: 'rainFS', targets: [{ format: H, blend: { color: { srcFactor: 'one', dstFactor: 'one' }, alpha: { srcFactor: 'zero', dstFactor: 'one' } } }] }, depthStencil: { format: 'depth32float', depthWriteEnabled: false, depthCompare: 'greater' } })]).catch(e => { report('rain: ' + e.message); return []; }); if (!c) return;
    const G = (p, k, o) => dev.createBindGroup({ layout: p.getBindGroupLayout(k), entries: Object.entries(o).map(([b, x]) => ({ binding: +b, resource: x instanceof GPUBuffer ? { buffer: x } : x })) }), v = t => t.createView(); this.pipe.shower = c; this.pipe.rain = d; this.gs = [G(c, 0, { 0: r.ub, 11: r.lin }), G(c, 1, { 0: this.db, 2: v(air.vox), 3: v(air.open) })]; this.gr = dev.createBindGroup({ layout: L, entries: [{ binding: 1, resource: { buffer: this.db } }, { binding: 4, resource: v(air.lit) }, { binding: 5, resource: { buffer: air.ub2 } }] });
  }
  // at, r: where. dir, speed, spread: how fast. n: how many (fractions add up over time).
  emit(o) { if ((o.kind === DUST || o.kind === SMOKE) && (o.size > .2 || o.mode === INWARD)) return; if (this.em.length < 31) this.em.push(o); }      // big clouds belong to the air itself
  some(rate, dt) { const x = rate * dt; return Math.floor(x) + (Math.random() < x % 1 ? 1 : 0); }
  // One bundle of strokes. kind: 0 threads winding in, 1 curls, 2 lightning, 3 streaks along an axis, 5 long ellipses, 6 needles, 7 wide ribbons falling in, 8 strokes flying out of a blast
  // alpha: how much a painted stroke covers (0: only light). fray: torn edges. dash: broken into pieces. white: how much of it is the light core
  wind(k, o) { const w = this.winds; if (!o || !(o.a > 0)) { w[k * WS + 7] = 0; return; } w.set([...o.at, o.r, ...o.color, o.a, ...(o.axis || [0, 1, 0]), o.kind || 0, o.t || 0, o.w || .02, o.turns ?? 1.5, Math.min(40, o.n || 14), o.alpha || 0, o.fray || 0, o.dash || 0, o.white || 0], k * WS); }
  move(e) {
    const v = this.emv; v.fill(0); let first = 0, k = 0; for (const o of this.em) { const n = Math.floor(o.n); if (n < 1) continue; const d = o.dir || [0, 1, 0]; v.set([...o.at, o.r || 0, ...d, o.speed || 0, n, o.kind, o.life || 1, o.size || .05, o.spread ?? 1, o.mode || 0, first, o.glow ?? (o.kind === DUST ? 0 : 1)], k * 16); first += n; k++; } this.em = [];
    dev.queue.writeBuffer(this.emb, 0, v); dev.queue.writeBuffer(this.wb, 0, this.winds); const p = e.beginComputePass(this.ren.ts('particles')); p.setBindGroup(0, this.gc); const run = (n, x) => { p.setPipeline(this.pipe[n]); p.dispatchWorkgroups(x); };
    if (this.tickSeen !== this.phys.PI[3]) { this.tickSeen = this.phys.PI[3]; run('broke', 64); const n = this.phys.stats.active || 0; if (n) run('trail', Math.min(192, Math.ceil(n * 1.3 / 704) + 1)); }
    if (first) run('emit', Math.ceil(first / 64)); run('flow', Math.ceil((ND + NB) / 256)); if (this.pipe.shower && this.ren.rain > 0) { p.setPipeline(this.pipe.shower); p.setBindGroup(0, this.gs[0]); p.setBindGroup(1, this.gs[1]); p.dispatchWorkgroups(this.drops / 256); } p.end();
  }
  draw(e, quad) {
    this.air?.draw(e, quad); const r = this.ren, at = (t, load, v) => ({ view: r.view(t), loadOp: load, storeOp: 'store', clearValue: v || [0, 0, 0, 0] }), D = { view: r.view(r.gZ), depthReadOnly: true };
    { const p = e.beginRenderPass({ colorAttachments: [at(r.half[0], 'clear'), at(r.half[1], 'clear', [1, 1, 1, 1])], ...r.ts('dust') }); p.setViewport(0, 0, r.W / 2, r.H / 2, 0, 1); p.setPipeline(this.pipe.dust); p.setBindGroup(0, r.g0); p.setBindGroup(1, this.gp); p.draw(6, ND); p.end(); }
    quad(this.pipe.comp, r.view(r.hdr), r.bDust, 'load', undefined, r.g0, 1);
    { const p = e.beginRenderPass({ colorAttachments: [at(r.hdr, 'load')], depthStencilAttachment: D, ...r.ts('sparks, strokes') }); p.setViewport(0, 0, r.W, r.H, 0, 1); p.setBindGroup(0, r.g0); p.setPipeline(this.pipe.sparks); p.setBindGroup(1, this.gp); p.draw(6, NB); p.setPipeline(this.pipe.ribbon); p.setBindGroup(1, this.gw); p.draw(82, WINDS * 40); if (this.pipe.rain && r.rain > 0) { p.setPipeline(this.pipe.rain); p.setBindGroup(1, this.gr); p.draw(6, this.drops); } p.end(); }
    if (!this.warpOn) return false; quad(this.pipe.warp, r.view(r.hdr2), r.bWarp, 'clear', 'warp', r.g0, 1); return true;
  }
}
