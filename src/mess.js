// ---------- what destruction leaves behind: a map of dust, grit and soot, and the marks that blasts burn ----------
const MESSN = 320, STONES = 25600;
class Mess {
  static async create(ren, phys, air) {
    const m = new Mess(), S = BU.STORAGE | BU.COPY_DST; Object.assign(m, { ren, phys, air, scars: [], live: 0, late: 0, tick: -1, n: 0, any: false, under: [0, 0, 0], feet: [0, 0, 0], peek: 0 }); m.pb = buffer('peek', 16, BU.COPY_DST | BU.MAP_READ); m.got = buffer('got', MESSN * MESSN * 8, S); m.kept = buffer('kept', MESSN * MESSN * 16, S | BU.COPY_SRC); m.ub = buffer('mess', 16, BU.UNIFORM | BU.COPY_DST);
    const mod = await shader('mess'); m.pipe = {}; await Promise.all(['grind', 'landed', 'keep'].map(async e => { m.pipe[e] = await dev.createComputePipelineAsync({ label: e, layout: 'auto', compute: { module: mod, entryPoint: e } }).catch(x => report('mess ' + e + ': ' + x.message)); }));
    const g = (e, o) => m.pipe[e] && dev.createBindGroup({ label: e, layout: m.pipe[e].getBindGroupLayout(0), entries: Object.entries(o).map(([b, r]) => ({ binding: +b, resource: r instanceof GPUBuffer ? { buffer: r } : r })) }), P = phys, B = { 0: ren.ub, 2: P.pose, 3: P.info, 4: P.vel, 5: P.U, 6: m.got };
    m.g = { grind: g('grind', B), landed: g('landed', { 0: ren.ub, 2: P.pose, 3: P.info, 5: P.U, 6: m.got }), keep: [0, 1].map(d => g('keep', { 1: air.ub, 6: m.got, 7: m.kept, 8: air.views.den[d], 9: ren.lin, 10: ren.messT.createView(), 11: m.ub })) }; return m;
  }
  // The mark of a blast. style 0: Red, 1: Blue (no fire, only lightning left in the cracks), 2: Purple
  scar(at, r, style = 0) { this.scars.push({ at: [...at], r, style, t: this.ren.time }); if (this.scars.length > 8) this.scars.shift(); const v = this.ren.scarv, a = this.ren.scatv; v.fill(0); this.scars.forEach((s, k) => { v.set([...s.at, s.r + 1000 * s.style], k * 4); a[k] = s.t; }); }
  clear() { this.scars = []; this.ren.scarv.fill(0); this.any = false; this.ren.broken = false; this.wipe = true; this.live = 1; this.grace = 30; this.air.list = []; this.air.sweep = 3; }      // the smoke goes as well
  // What is under your feet, read back a few times a second for the sound of your steps.
  look(e) {
    if (this.peek === 1) { this.peek = 2; this.pb.mapAsync(GPUMapMode.READ).then(() => { this.under = [...new Float32Array(this.pb.getMappedRange().slice(0, 12))]; this.pb.unmap(); this.peek = 0; }).catch(() => { this.peek = 0; }); return; }
    if (!this.any) { this.under = [0, 0, 0]; return; } if (this.peek || this.ren.frameNo % 9) return; const x = Math.floor((this.feet[0] + 80) / .5), z = Math.floor((this.feet[2] + 80) / .5); if (x < 0 || z < 0 || x >= MESSN || z >= MESSN) return; e.copyBufferToBuffer(this.kept, (z * MESSN + x) * 16, this.pb, 0, 16); this.peek = 1;
  }
  step(e, dt) {
    this.look(e);
    const s = this.phys.stats, busy = s.active > 0 || s.events > 0 || this.air.busy > 0; if (this.grace > 0) this.grace--; else if (s.breaks > 0 || s.active > 0) this.any = true; this.ren.broken = this.any; if (busy) this.live = 3; else this.live -= dt; this.late += dt; if (this.wipe) { this.wipe = false; for (const b of [this.got, this.kept]) e.clearBuffer(b); } if (this.live <= 0) return;
    const fresh = this.tick !== this.phys.PI[3], look = ++this.n % 4 === 0; this.tick = this.phys.PI[3]; if (!fresh && !look) return; const p = e.beginComputePass(this.ren.ts('dust on the ground'));
    if (fresh && this.pipe.grind && this.pipe.landed) { p.setPipeline(this.pipe.grind); p.setBindGroup(0, this.g.grind); p.dispatchWorkgroupsIndirect(this.phys.ind, 0); p.setPipeline(this.pipe.landed); p.setBindGroup(0, this.g.landed); p.dispatchWorkgroups(64); }
    if (look && this.pipe.keep) { dev.queue.writeBuffer(this.ub, 0, new Float32Array([Math.min(this.late, .2), this.ren.rain || 0, 0, 0])); this.late = 0; p.setPipeline(this.pipe.keep); p.setBindGroup(0, this.g.keep[this.air.d]); p.dispatchWorkgroups(MESSN / 8, MESSN / 8); } p.end();
  }
}
