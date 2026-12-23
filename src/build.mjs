// Joins everything in this folder into one HTML file.   node build.mjs [another folder: writes index.html there instead]
import { readFileSync, writeFileSync, readdirSync, existsSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
const here = dirname(fileURLToPath(import.meta.url)), rd = f => readFileSync(join(here, f), 'utf8');
const inc = s => s.replace(/^\/\/#include (\w+).*$/gm, (_, n) => inc(rd(n + '.wgsl')));
const wgsl = {}; for (const f of readdirSync(here)) if (f.endsWith('.wgsl') && !['common.wgsl', 'common_draw.wgsl', 'frame.wgsl', 'bind.wgsl', 'hole.wgsl', 'airgrid.wgsl', 'lightbase.wgsl', 'stones.wgsl'].includes(f)) wgsl[f.slice(0, -5)] = inc(rd(f));
// Names the shader language keeps for itself.
const taken = new Set('NULL Self abstract active alignas alignof as asm async attribute auto await become cast catch class coherent common compile concept constexpr crate debugger delete demote do enum explicit export extends extern external filter final finally friend from fxgroup get goto handle highp impl implements import inline instanceof interface layout lowp macro match mediump meta mod module move mut mutable namespace new nil noexcept noinline null nullptr of operator package packoffset partial pass patch pixelfragment precise precision premerge priv protected pub public readonly ref regardless register require resource restrict self set shared sizeof smooth snorm static std subroutine super target template this throw trait try type typedef typeid typename typeof union unless unorm unsafe unsized use using varying virtual volatile where with writeonly yield'.split(' '));
let bad = 0; for (const [f, s] of Object.entries(wgsl)) s.split('\n').forEach((l, n) => { for (const m of l.replace(/\/\/.*/, '').matchAll(/(?:\b(?:let|var|fn|struct|const)\s+|[{(,;]\s*)([A-Za-z_]\w*)\s*(?=[:=(<])/g)) if (taken.has(m[1])) { console.error(`${f}.wgsl:${n + 1}: "${m[1]}" is a reserved word`); bad = 1; } });
if (bad) process.exit(1);
const order = ['gpu', 'physics', 'city', 'render', 'character', 'air', 'mess', 'fx', 'audio', 'player', 'powers', 'hud', 'input', 'tests', 'main'].filter(f => existsSync(join(here, f + '.js')));
const assets = existsSync(join(here, 'assets.json')) ? rd('assets.json') : '{}';
const extra = ['surfaces', 'sounds'].map(k => `const ${k.toUpperCase()}=${existsSync(join(here, k + '.json')) ? rd(k + '.json') : '[]'};\n`).join('');
const js = `'use strict';\nconst WGSL=${JSON.stringify(wgsl)};\nconst ASSETS=${assets};\n${extra}` + order.map(f => rd(f + '.js')).join('\n');
const lib = existsSync(join(here, 'resonance-audio.min.js')) ? rd('resonance-audio.min.js') : '';
const html = rd('index.html').replace('/*LIB*/', () => lib.replace(/<\/script/gi, '<\\/script')).replace('/*SCRIPT*/', () => js.replace(/<\/script/gi, '<\\/script'));
for (const f of process.argv[2] ? [join(process.argv[2], 'index.html')] : [join(here, '..', 'Field Theory.html'), join(here, '..', 'index.html')]) writeFileSync(f, html);      // the same game twice: one to double-click, one for the web page
console.log(`${process.argv[2] ? 'Test build' : 'Field Theory.html and index.html'}: ${(html.length / 1024).toFixed(0)} KB from ${order.join(', ')}`);
