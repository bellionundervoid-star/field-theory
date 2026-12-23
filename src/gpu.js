'use strict';
// ---------- talking to the graphics chip ----------
let adapter, dev;
const errors = window.__errors = [];
function report(m) { if (errors.length < 40) { errors.push(m); console.error(m); } }
async function startGPU() {
  if (!navigator.gpu) throw new Error('no-webgpu');
  adapter = await navigator.gpu.requestAdapter({ powerPreference: 'high-performance' });
  if (!adapter) throw new Error('no-adapter');
  const L = adapter.limits;
  if (L.maxStorageBuffersPerShaderStage < 10) throw new Error('weak-gpu');
  const want = ['timestamp-query', 'rg11b10ufloat-renderable', 'float32-filterable', 'indirect-first-instance'];
  dev = await adapter.requestDevice({
    requiredFeatures: want.filter(f => adapter.features.has(f)),
    requiredLimits: {
      maxStorageBuffersPerShaderStage: 10,
      maxStorageBufferBindingSize: Math.min(L.maxStorageBufferBindingSize, 2 ** 28), maxBufferSize: Math.min(L.maxBufferSize, 2 ** 28),
      maxColorAttachmentBytesPerSample: Math.min(L.maxColorAttachmentBytesPerSample, 64),
    },
  });
  dev.addEventListener('uncapturederror', e => report(e.error.message));
  dev.lost.then(i => { if (i.reason !== 'destroyed') report('The graphics chip was lost: ' + i.message); });
}
async function shader(name) {
  const code = WGSL[name].replace('//#frame', globalThis.FRAME_WGSL || ''), m = dev.createShaderModule({ label: name, code });
  for (const x of (await m.getCompilationInfo()).messages) if (x.type === 'error') report(`${name}.wgsl:${x.lineNum}: ${x.message}  >>  ${(code.split('\n')[x.lineNum - 1] || '').trim().slice(0, 160)}`);
  return m;
}
const BU = globalThis.GPUBufferUsage || {}, SS = globalThis.GPUShaderStage || {}, TU = globalThis.GPUTextureUsage || {};
const buffer = (label, size, usage) => dev.createBuffer({ label, size, usage });
async function readBuffer(buf, bytes, offset = 0) {
  const s = buffer('read', bytes, BU.COPY_DST | BU.MAP_READ), e = dev.createCommandEncoder();
  e.copyBufferToBuffer(buf, offset, s, 0, bytes); dev.queue.submit([e.finish()]);
  await s.mapAsync(GPUMapMode.READ); const r = s.getMappedRange().slice(0); s.destroy(); return r;
}
