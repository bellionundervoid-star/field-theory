// ---------- mouse and keyboard ----------
const KEYS = { KeyW: 'w', ArrowUp: 'w', KeyS: 's', ArrowDown: 's', KeyA: 'a', ArrowLeft: 'a', KeyD: 'd', ArrowRight: 'd', ShiftLeft: 'shift', ShiftRight: 'shift', Space: 'jump', Digit1: 'blue', Digit2: 'red', Digit3: 'purple', KeyE: 'purple', Digit4: 'infinity', KeyQ: 'infinity', KeyT: 'throwAt', KeyG: 'car' }, BUTTONS = ['blue', 'purple', 'red'];                 // left hand, both, right hand
class Input {
  constructor(G, canvas) {
    this.G = G; this.k = {}; this.mouse = {}; this.wheel = 0; this.canvas = canvas; this.locked = false; this.on = false;
    addEventListener('keydown', e => { if (e.metaKey || e.ctrlKey || e.altKey) return; const n = KEYS[e.code]; if (!this.on) { if ((e.code === 'Enter' || e.code === 'Space' || e.code === 'Escape' && this.free && G.paused) && !e.repeat) { e.preventDefault(); this.G.hud?.begin(); } return; } if (n || e.code === 'Tab') e.preventDefault(); if (e.repeat) return; if (n) this.k[n] = true; else this.G.command?.(e.code); });
    addEventListener('keyup', e => { const n = KEYS[e.code]; if (n) this.k[n] = false; }); addEventListener('blur', () => { this.k = {}; this.mouse = {}; });
    canvas.addEventListener('contextmenu', e => e.preventDefault());
    canvas.addEventListener('mousedown', e => { e.preventDefault(); if (!this.on) return; if (!this.locked && !this.free) { this.lock(); return; } this.mouse[BUTTONS[e.button] || 'purple'] = true; });
    addEventListener('mouseup', e => { this.mouse[BUTTONS[e.button] || 'purple'] = false; });
    addEventListener('mousemove', e => { if (!this.on || !(this.locked || this.free)) return; const s = .0021 * G.set.sens * clamp(G.cam.fov / 1.12, .5, 1.1), p = G.player; p.yaw -= e.movementX * s; p.pitch = clamp(p.pitch - e.movementY * s, -1.45, 1.45); });
    addEventListener('wheel', e => { if (!this.on) return; e.preventDefault(); if (G.powers.blue.phase) { this.wheel += e.deltaY; return; } G.clock.dial = clamp(G.clock.dial * Math.exp(-e.deltaY * .0022), .04, 1); if (G.clock.dial > .97) G.clock.dial = 1; G.hud?.time?.(); }, { passive: false });
    document.addEventListener('pointerlockchange', () => { this.locked = document.pointerLockElement === canvas; if (this.locked) this.had = true; if (!this.locked && this.on && !this.free) { this.k = {}; this.mouse = {}; this.G.hud?.pause(); } });
  }
  // Takes the mouse. Right after Esc a browser says no for a second, so it asks again. Where it never works, the free mouse turns the view.
  async lock() {
    if (this.locked || this.free || this.asking) return; this.asking = true; const wait = ms => new Promise(r => setTimeout(r, ms));
    for (let n = 0; n < 6 && this.on && !this.locked; n++) { try { await this.canvas.requestPointerLock(n % 2 ? undefined : { unadjustedMovement: true }); } catch { } for (let k = 0; k < 6 && !this.locked; k++) await wait(20); if (this.locked) break; if (!this.had && n > 0) { this.free = true; break; } if (this.had) await wait(260); }
    this.asking = false; if (this.on && !this.locked && !this.free) this.G.hud?.say('Click once to take aim');
  }
  get state() { const w = this.wheel; this.wheel = 0; return { ...this.k, red: this.k.red || this.mouse.red, blue: this.k.blue || this.mouse.blue, purple: this.k.purple || this.mouse.purple, wheel: w }; }
}
