// ---------- the city: every wall, window, car and tree is made of blocks that can break ----------
const rng = seed => () => (seed = (seed * 16807) % 2147483647) / 2147483647;
const HALF = 80, FLOOR = 3.2, BED = -2.75;
// Colours of paint, see PAL in scene.wgsl.
const PAINT = { white: 0, cream: 1, terracotta: 2, brick: 3, slate: 4, teal: 5, charcoal: 6, grey: 7, ochre: 8, pink: 9, olive: 10, navy: 11, snow: 12, mint: 13, coral: 14, gun: 15 };
const look = (paint, pattern = 0, extra = 0) => paint | pattern << 4 | extra << 8;      // 4 + 4 + 11 bits
const SHOPS = ['ENTROPY CAFE', 'QUANTA', 'HOTEL PARSEC', 'OHM RECORDS', 'KELVIN ICE', 'MASS & CO', 'PARALLAX', 'FLUX MARKET', 'DELTA-V', 'THE LONG WAVE', 'HALF-LIFE BAKERY', 'NOODLES 299 792', 'INERTIA GYM', 'LOW ORBIT', 'BOLTZMANN BOOKS', 'NIGHT SHIFT', 'SIGMA TAILOR', 'VOLT', 'TANGENT', 'ABSOLUTE ZERO'];

class City {
  constructor(seed = 20) {
    this.w = new World(); this.R = rng(seed); this.group = 1; this.signs = []; this.lamps = []; this.cars = []; this.trees = [];
    this.ground(); this.blocks(); this.street(); this.spare(); this.bonds = this.w.glue();
  }
  ground() {
    const w = this.w, g = this.group++;
    for (let i = 0; i < HALF; i++) for (let k = 0; k < HALF; k++) {
      const x = -HALF + 1 + 2 * i, z = -HALF + 1 + 2 * k, ax = Math.abs(x), az = Math.abs(z), road = ax < 8 || az < 6;
      const park = x < -13 && x > -41 && z > 11 && z < 39, lawn = park && !(Math.abs(x + 27) < 3 || Math.abs(z - 25) < 3 || Math.hypot(x + 27, z - 25) < 8);
      const t = road ? .125 : .19, top = road ? 0 : .13;
      w.add(x, top - t, z, 1, t, 1, road ? MAT.asphalt : lawn ? MAT.soil : MAT.paving, { group: g, look: look(road ? 6 : 7, lawn ? 1 : 0) });
      for (let l = 0; l < 2; l++) w.add(x, -.25 - .625 - l * 1.25, z, 1, .625, 1, MAT.soil, { group: g, anchor: l === 1, look: look(10, 0) });
    }
  }
  // One building. W, D: size, n: floors, kind of facade: 'punched' windows, 'glass' curtain, 'ribbon' windows, 'balcony'
  building(x, z, W, D, n, kind, paint, pattern, o = {}) {
    const w = this.w, R = this.R, g = this.group++, at = { x, y: .13, z, yaw: o.yaw || 0 }, trim = o.trim ?? PAINT.white, H = FLOOR;
    const add = (a, b, c, ha, hb, hc, m, l, more) => w.add(a, b, c, ha, hb, hc, m, { group: g, at, look: l, ...more });
    const sides = [{ s: 1, z: 1, L: W, off: D / 2, in: 0 }, { s: -1, z: 1, L: W, off: D / 2, in: 0 }, { s: 1, z: 0, L: D, off: W / 2, in: .2 }, { s: -1, z: 0, L: D, off: W / 2, in: .2 }];
    // u: along the wall, d: how deep its centre sits behind the facade
    const put = (S, u, y, hu, hy, ht, d, m, l, more) => S.z ? add(u, y, S.s * (S.off - d), hu, hy, ht, m, l, more) : add(S.s * (S.off - d), y, u, ht, hy, hu, m, l, more);
    const nx = Math.round(W / 4), nz = Math.round(D / 4), room = () => Math.floor(R() * 1024);
    for (let f = 0; f < n; f++) {
      const y = f * H, a = { anchor: f === 0 }, hc = f < 2 ? .26 : .21, ch = (H - .25) / 2;
      for (let i = 0; i <= nx; i++) for (let k = 0; k <= nz; k++) add((i / nx - .5) * (W - .96), y + ch, (k / nz - .5) * (D - .96), hc, ch, hc, MAT.concrete, look(7, 0), a);
      for (let i = 0; i < W / 2; i++) for (let k = 0; k < D / 2; k++) add(-W / 2 + 1 + 2 * i, y + H - .125, -D / 2 + 1 + 2 * k, 1, .125, 1, MAT.concrete, look(trim, f === n - 1 ? 2 : 1, f));
      for (const S of sides) {
        const bays = S.L / 2, bw = (S.L - 2 * S.in) / bays, shop = f === 0 && (o.shop || 0) & (S.z ? S.s > 0 ? 1 : 2 : S.s > 0 ? 4 : 8);
        for (let b = 0; b < bays; b++) {
          const u = -S.L / 2 + S.in + bw * (b + .5), hb = bw / 2, P = look(paint, pattern), glass = look(paint, kind === 'glass' ? 1 : 0, room());
          if (shop) {
            put(S, u, y + 1.25, hb - .06, 1.25, .035, .14, MAT.glass, look(paint, 2, room()), a); put(S, u - hb + .03, y + 1.25, .03, 1.25, .07, .1, MAT.metal, look(6), a);
            put(S, u, y + 2.725, hb, .225, .1, .1, MAT.panel, look(trim, 0), {});
          } else if (kind === 'glass') {
            put(S, u, y + ch, hb - .035, ch, .035, .1, MAT.glass, glass, a); put(S, u - hb + .035, y + ch, .035, ch, .08, .09, MAT.metal, look(o.frame ?? 6), a);
          } else if (kind === 'ribbon') {
            put(S, u, y + .5, hb, .5, .1, .1, MAT.panel, P, a); put(S, u, y + 1.7, hb - .02, .7, .03, .12, MAT.glass, glass); put(S, u, y + 2.675, hb, .275, .1, .1, MAT.panel, P);
          } else {
            put(S, u, y + .45, hb, .45, .1, .1, MAT.panel, P, a); put(S, u, y + 1.65, hb - .26, .75, .03, .14, MAT.glass, glass);
            put(S, u - hb + .13, y + 1.65, .13, .75, .1, .1, MAT.panel, P); put(S, u + hb - .13, y + 1.65, .13, .75, .1, .1, MAT.panel, P); put(S, u, y + 2.675, hb, .275, .1, .1, MAT.panel, P);
            if (kind === 'balcony' && f > 0 && S.z && b % 3 !== 2) { put(S, u, y - .125, hb, .1, .5, -.5, MAT.concrete, look(trim, 1, f)); put(S, u, y + .45, hb, .45, .03, -.94, MAT.metal, look(o.frame ?? 6, 1)); }
            else if (f > 0 && R() < .1) put(S, u, y + .5, .42, .3, .17, -.17, MAT.metal, look(7, 2));       // air conditioner
          }
        }
      }
      for (let k = 0; k < Math.round(W * D / 60); k++) {                                                     // walls and furniture inside
        const px = (Math.floor(R() * nx) + .5) / nx * (W - 1) - (W - 1) / 2, pz = (Math.floor(R() * nz) + .5) / nz * (D - 1) - (D - 1) / 2;
        if (R() < .5) R() < .5 ? add(px, y + ch, pz, 1, ch, .07, MAT.room, look(R() < .5 ? 0 : 1), a) : add(px, y + ch, pz, .07, ch, 1, MAT.room, look(R() < .5 ? 12 : 9), a);
        else { add(px, y + .38, pz, .65, .38, .36, MAT.wood, look(R() < .5 ? 2 : 8), a); if (R() < .6) add(px + .1, y + .76 + .22, pz, .3, .22, .05, MAT.metal, look(6)); }
      }
    }
    const top = n * H;                                                                                        // roof
    for (const S of sides) { const m = S.L / 2, bw = (S.L - 2 * S.in) / m; for (let b = 0; b < m; b++) put(S, -S.L / 2 + S.in + bw * (b + .5), top + .32, bw / 2, .32, .1, .1, MAT.panel, look(paint, pattern)); }
    const rx = () => (R() - .5) * (W - 5), rz = () => (R() - .5) * (D - 5);
    for (let k = 0; k < 2 + W * D / 90; k++) add(-W / 2 + 6 + R() * (W - 9), top + .5, (k + .5) / (2 + W * D / 90) * (D - 3) - (D - 3) / 2, .55 + R() * .5, .5, .45 + R() * .2, MAT.metal, look(R() < .5 ? 7 : 0, 2));
    if (n > 5) { const a = -W / 2 + 3.2, b = (R() - .5) * (D - 7); for (const [i, k] of [[-1, -1], [1, -1], [-1, 1], [1, 1]]) add(a + i * .85, top + .9, b + k * .85, .07, .9, .07, MAT.metal, look(15)); add(a, top + 1.86, b, 1.05, .06, 1.05, MAT.metal, look(15)); for (const [i, k] of [[-.5, -.5], [.5, -.5], [-.5, .5], [.5, .5]]) for (let l = 0; l < 2; l++) add(a + i, top + 1.92 + .55 + l * 1.1, b + k, .5, .55, .5, MAT.wood, look(2, 1)); }
    { const a = W / 2 - 1.3, b = rz(); for (let l = 0; l < 3; l++) add(a, top + 1.2 + l * 2.4, b, .045, 1.2, .045, MAT.metal, look(12)); }
    const B = { g, at, W, D, top, put, add, sides };
    if (o.blade) for (const [side, u, y0, len, shop, hue] of o.blade) this.blade(B, side, u, y0, len, shop, hue);
    if (o.name) for (const [side, u, y0, len, h, shop, hue] of o.name) this.nameplate(B, side, u, y0, len, h, shop, hue);
    return B;
  }
  sign(o) { this.signs.push(o); return this.signs.length - 1; }
  // Sign along the wall.
  nameplate(B, side, u, y, len, h, shop, hue) {
    const S = B.sides[side], id = this.sign({ text: shop, hue, w: len, h, u0: u - len / 2, v0: y, axis: S.z ? 0 : 2, dir: S.z ? S.s : -S.s, tall: 0 }), n = Math.ceil(len / 2);
    for (let k = 0; k < n; k++) { const i = B.put(S, u - len / 2 + (k + .5) * len / n, y + h / 2, len / n / 2, h / 2, .06, -.07, MAT.sign, look(0, 0, id)); if (k === n >> 1) this.lamps.push({ block: i, hue, power: 5 * h * Math.sqrt(len), reach: 9 }); }
  }
  // Tall sign that sticks out of the wall.
  blade(B, side, u, y, len, shop, hue) {
    const S = B.sides[side], id = this.sign({ text: shop, hue, w: 1.1, h: len, u0: S.s * S.off + (S.s > 0 ? 0 : -1.1), v0: y, axis: S.z ? 2 : 0, dir: 1, tall: 1 }), n = Math.ceil(len / 1.4);
    for (let k = 0; k < n; k++) { const i = B.put(S, u, y + (k + .5) * len / n, .09, len / n / 2, .55, -.55, MAT.sign, look(0, 1, id)); if (k === n >> 1) this.lamps.push({ block: i, hue, power: 3.5 * len, reach: 12 }); }
  }
  blocks() {
    const p = PAINT, S = k => SHOPS[k % SHOPS.length], b = (x0, z0, W, D, ...r) => this.building(x0 + W / 2, z0 + D / 2, W, D, ...r);
    // north-east
    b(12, 10, 16, 12, 7, 'punched', p.terracotta, 1, { shop: 1 | 2 | 8, trim: p.cream, blade: [[3, 3, 4.5, 8, S(5), .08]], name: [[3, -2, 2.6, 7, .75, S(0), .06], [1, 0, 2.6, 8, .75, S(10), .12]] });
    b(12, 24, 12, 16, 10, 'ribbon', p.white, 2, { shop: 8, trim: p.grey, blade: [[3, -6, 5, 10, S(2), .93]], name: [[3, 1, 2.6, 9, .7, S(2), .93]] });
    b(12, 42, 16, 12, 6, 'balcony', p.pink, 0, { shop: 8, trim: p.white, frame: p.navy, name: [[3, 0, 2.6, 6, .7, S(6), .48]] });
    b(12, 56, 16, 20, 9, 'punched', p.slate, 3, { shop: 8, blade: [[3, 7, 4, 9, S(17), .55]] });
    b(30, 10, 16, 16, 12, 'glass', p.navy, 0, { shop: 2, frame: p.gun, trim: p.charcoal, name: [[1, 0, 2.6, 9, .8, S(8), .52], [1, 0, 33.5, 12, 2.2, S(8), .52]] });
    b(48, 10, 20, 12, 6, 'balcony', p.cream, 0, { shop: 2, trim: p.terracotta, frame: p.charcoal, name: [[1, 3, 2.6, 8, .7, S(16), .1]] });
    b(32, 30, 16, 16, 5, 'punched', p.olive, 1, {}); b(52, 28, 16, 16, 8, 'ribbon', p.grey, 3, {}); b(34, 52, 20, 16, 7, 'punched', p.ochre, 0, {});
    // north-west: park in front, buildings behind it
    b(-60, 10, 16, 16, 9, 'punched', p.brick, 1, { shop: 2 | 4, trim: p.cream, blade: [[1, 5, 5, 9, S(13), .75]], name: [[1, -2, 2.6, 8, .8, S(4), .5]] });
    b(-78, 10, 16, 12, 6, 'ribbon', p.mint, 0, { shop: 2 }); b(-28, 42, 16, 16, 8, 'balcony', p.snow, 0, { shop: 4, trim: p.coral, frame: p.gun, blade: [[2, -5, 4.5, 9, S(11), .02]], name: [[2, 1, 2.6, 9, .75, S(11), .04]] });
    b(-48, 42, 16, 12, 11, 'ribbon', p.charcoal, 3, { trim: p.gun }); b(-70, 30, 16, 20, 7, 'punched', p.cream, 2, {}); b(-30, 60, 20, 16, 5, 'punched', p.teal, 0, {});
    // south-east: the tall one
    b(12, -30, 20, 20, 16, 'glass', p.slate, 0, { shop: 1 | 8, frame: p.snow, trim: p.grey, name: [[3, 0, 2.6, 12, .9, S(18), .6], [0, 0, 2.6, 10, .9, S(15), .85], [3, 0, 46, 14, 3, S(18), .6]] });
    b(12, -48, 16, 16, 8, 'punched', p.coral, 0, { shop: 8, trim: p.snow, blade: [[3, 5, 4.5, 9, S(3), .33]] }); b(34, -24, 16, 14, 7, 'balcony', p.grey, 3, { shop: 1, name: [[0, 0, 2.6, 8, .8, S(7), .38]] });
    b(52, -26, 16, 16, 10, 'ribbon', p.terracotta, 2, { shop: 1 }); b(12, -72, 20, 20, 6, 'balcony', p.navy, 0, { trim: p.white, shop: 8 }); b(38, -48, 16, 16, 9, 'punched', p.white, 1, {});
    // south-west
    b(-28, -22, 16, 12, 8, 'punched', p.white, 0, { shop: 1 | 4, trim: p.charcoal, blade: [[2, 3, 4.5, 9, S(9), .15], [0, -5, 5, 8, S(12), .97]], name: [[2, -2, 2.6, 7, .75, S(9), .14], [0, 2, 2.6, 9, .8, S(19), .56]] });
    b(-24, -40, 12, 16, 12, 'ribbon', p.navy, 3, { shop: 4, trim: p.gun, name: [[2, 0, 2.6, 9, .8, S(1), .7]] }); b(-48, -24, 18, 14, 6, 'balcony', p.ochre, 1, { shop: 1, trim: p.cream, name: [[0, 0, 2.6, 9, .8, S(14), .09]] });
    b(-28, -60, 16, 18, 7, 'punched', p.mint, 2, { shop: 4 }); b(-70, -26, 20, 16, 9, 'glass', p.charcoal, 0, { shop: 1, frame: p.ochre, trim: p.ochre }); b(-50, -52, 18, 16, 8, 'punched', p.pink, 1, {});
  }
  tree(x, z, s = 1) {
    const w = this.w, R = this.R, g = this.group++, at = { x, y: .13, z, yaw: R() * 6 }, o = { group: g, at };
    for (let k = 0; k < 3; k++) w.add(0, .6 * s + k * 1.2 * s, 0, (.17 - k * .03) * s, .6 * s, (.17 - k * .03) * s, MAT.wood, { ...o, look: look(2, 2), anchor: k === 0 });
    const c = 5.02 * s; for (let i = -1; i <= 1; i++) for (let j = -1; j <= 1; j++) for (let k = -1; k <= 1; k++) {
      const m = Math.abs(i) + Math.abs(j) + Math.abs(k); if (m > 2 || (m === 2 && j > 0 && R() < .4)) continue;
      w.add(i * 1.05 * s, c + j * .95 * s, k * 1.05 * s, .53 * s, .485 * s, .53 * s, MAT.leaf, { ...o, look: look(9, 0, Math.floor(R() * 1000)) });
    }
    this.trees.push([x, z]);
  }
  // Kept aside, invisible, until something gets thrown at you.
  spare() {
    const w = this.w, R = this.R, rubble = [], cars = []; w.hiding = true;
    for (let k = 0; k < 1560; k++) { const r = R(), m = r < .45 ? MAT.concrete : r < .68 ? MAT.panel : r < .80 ? MAT.metal : r < .92 ? MAT.wood : MAT.paving, s = .10 + .24 * R() * R(); rubble.push(w.add(0, -60, 0, s * (.8 + R()), s * (.5 + .6 * R()), s * (.7 + .7 * R()), m, { group: -1, seed: 300000 + k, look: look([7, 12, 3, 8, 1, 4][Math.floor(R() * 6)], 0) })); }
    for (let k = 0; k < 16; k++) { const a = w.n; this.car(0, 0, 0, [14, 5, 12, 8, 11, 2][k % 6]); this.cars.pop(); cars.push([a, w.n]); } w.hiding = false; this.ammo = { rubble, cars, next: 0, car: 0 };
  }
  car(x, z, yaw, paint) {
    const w = this.w, g = this.group++, at = { x, y: 0, z, yaw }, i0 = w.n, C = (a, b, c, ha, hb, hc, m, shape = 0, extra = 0) => w.add(a, b, c, ha, hb, hc, m, { group: g, at, look: look(paint, shape, extra), anchor: m === MAT.tire });
    for (const sx of [-1, 1]) { C(sx * .95, .46, 0, .96, .13, .69, MAT.metal); C(sx * 1.55, .76, 0, .62, .17, .86, MAT.car, sx > 0 ? 1 : 2); C(sx * 2.06, .5, 0, .13, .17, .84, MAT.car, 0); }
    for (const sz of [-1, 1]) { C(-.43, .8, sz * .79, .485, .21, .06, MAT.car); C(.49, .8, sz * .79, .43, .21, .06, MAT.car); C(-.05, 1.2, sz * .72, .78, .19, .04, MAT.carglass, 3); for (const sx of [-1, 1]) { C(sx * 1.32, .33, sz * .8, .33, .33, .11, MAT.tire); C(sx * 2.2, .62, sz * .6, .03, .07, .17, MAT.lamp, 1, sx > 0 ? 1 : 2); } }
    C(.79, 1.2, 0, .05, .19, .74, MAT.carglass, 4); C(-.89, 1.2, 0, .05, .19, .74, MAT.carglass, 5); C(-.05, 1.42, 0, .86, .035, .74, MAT.car, 6); C(-.1, .78, 0, .3, .2, .6, MAT.wood, 3);
    this.cars.push(i0);
  }
  lamp(x, z, yaw) {
    const w = this.w, g = this.group++, at = { x, y: .13, z, yaw }, o = { group: g, at };
    w.add(0, .3, 0, .13, .3, .13, MAT.metal, { ...o, look: look(6), anchor: true }); for (let k = 0; k < 3; k++) w.add(0, 1.6 + k * 2, 0, .06, 1, .06, MAT.metal, { ...o, look: look(6) });
    w.add(.75, 6.66, 0, .81, .06, .05, MAT.metal, { ...o, look: look(6) }); this.lamps.push({ block: w.add(1.35, 6.56, 0, .32, .04, .13, MAT.lamp, { ...o, look: look(0, 0, 0) }), hue: -1, power: 17, reach: 15, drop: .4 });
  }
  street() {
    const w = this.w, R = this.R, paints = [12, 6, 14, 11, 8, 15, 5, 3, 0];
    for (const s of [-1, 1]) for (const z of [-68, -52, -36, -20, 18, 34, 50, 66]) this.lamp(s * 9, z, s > 0 ? Math.PI : 0);
    for (const s of [-1, 1]) for (const x of [-64, -46, -28, 28, 46, 64]) this.lamp(x, s * 7, s > 0 ? Math.PI / 2 : -Math.PI / 2);
    for (const [x, z, y] of [[6.4, 22, 1], [6.4, 29, 1], [6.4, 47, 1], [6.3, 60, 1], [-6.4, 16, -1], [-6.3, 33, -1], [-6.4, 52, -1], [-3.2, 40, -1], [3, 14, 1], [-6.4, -18, -1], [-6.4, -25, -1], [-6.3, -44, -1], [6.4, -14, 1], [6.4, -34, 1], [6.4, -41, 1], [3.1, -26, 1], [-3, -58, -1]]) this.car(x, z, -y * Math.PI / 2 + (R() - .5) * .06, paints[Math.floor(R() * paints.length)]);
    for (const [x, z, y] of [[22, 4.6, 0], [30, 4.6, 0], [52, 4.6, 0], [18, -4.6, 1], [40, -4.6, 1], [-20, 4.6, 0], [-36, -4.6, 1], [-44, 1.8, 0], [-60, -4.6, 1], [34, -1.8, 1]]) this.car(x, z, y * Math.PI + (R() - .5) * .06, paints[Math.floor(R() * paints.length)]);
    for (const [x, z] of [[-16, 14], [-16, 20], [-16, 30], [-16, 36], [-22, 14], [-32, 14], [-38, 14], [-22, 36], [-32, 36], [-38, 36], [-38, 20], [-38, 30], [-21, 19], [-33, 19], [-21, 31], [-33, 31]]) this.tree(x + R() - .5, z + R() - .5, .9 + R() * .35);
    for (const s of [-1, 1]) for (const z of [-62, -44, -28, 26, 42, 58]) this.tree(s * 10.6, z, .78 + R() * .12);
    for (const s of [-1, 1]) for (const x of [-55, -37, 37, 55]) this.tree(x, s * 8.6, .78 + R() * .12);
    // the sculpture in the park: stacked rings of stone
    { const g = this.group++, at = { x: -27, y: .13, z: 25 }, o = { group: g, at }; for (let k = 0; k < 9; k++) { const a = k * .33, r = 1.5 - k * .1; for (const [i, j] of [[-1, 0], [1, 0], [0, -1], [0, 1]]) w.add(i * r * .5, .3 + k * .6, j * r * .5, i ? .3 : r * .5 + .3, .3, j ? .3 : r * .5 - .3 + .01, MAT.concrete, { ...o, look: look(12, 3), anchor: k === 0 }); } this.lamps.push({ block: w.add(0, 5.95, 0, .5, .55, .5, MAT.lamp, { ...o, look: look(0, 2, 0) }), hue: .42, power: 26, reach: 16 }); }
    for (const [x, z, y] of [[-24, 21, 0], [-30, 21, 0], [-24, 29, 0], [-30, 29, 0], [-14, 25, 1], [-40, 25, 1]]) { const g = this.group++, o = { group: g, at: { x, y: .13, z, yaw: y * Math.PI / 2 } }; w.add(0, .42, 0, .95, .05, .25, MAT.wood, { ...o, look: look(8) }); w.add(0, .69, -.22, .95, .22, .04, MAT.wood, { ...o, look: look(8) }); for (const s of [-1, 1]) w.add(s * .75, .18, 0, .06, .18, .22, MAT.metal, { ...o, look: look(6), anchor: true }); }
    for (const [x, z, y] of [[11.4, 13, -1], [11.4, 14.1, -1], [-11.5, -13, 1], [-11.5, -46, 1], [11.4, 45, -1]]) { const g = this.group++, o = { group: g, at: { x, y: .13, z, yaw: y * Math.PI / 2 } }; w.add(0, .5, 0, .48, .5, .36, MAT.metal, { ...o, look: look(14, 2), anchor: true }); this.lamps.push({ block: w.add(0, 1.45, 0, .48, .45, .36, MAT.lamp, { ...o, look: look(0, 3, 0) }), hue: -2, power: 4, reach: 6 }); }   // drink machines
  }
}
