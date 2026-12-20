// The on-screen keyboard: draws the keys, turns touches into taps, holds and swipes.
// It knows nothing about words; it reports what the fingers did through callbacks.
import { LAYOUTS, NUMBER_ROW, NUMBERS, SYMBOLS, VARIANTS } from './layouts.js';

const HOLD_MS = 380;       // press this long for accents and for backspace repeat
const SWIPE_START = 0.45;  // key widths of travel before a press becomes a swipe
const SWIPE_MIN = 0.8;     // shorter swipes than this are sloppy taps
const TRAIL_MS = 420;

const el = (tag, cls, text) => {
  const n = document.createElement(tag);
  if (cls) n.className = cls;
  if (text !== undefined) n.textContent = text;
  return n;
};
const isLetter = (ch) => /^[a-z]$/.test(ch);

export class Keyboard {
  // on: { char(ch), space(), backspace(), backspaceWord(), enter(), shift(), swipe(points),
  //       swipeProgress(points), caret(steps), layout(centers), globe() }
  constructor(root, on) {
    this.root = root;
    this.on = on;
    this.opts = { layout: 'qwerty', numberRow: false, punctKeys: true, popups: true, swipe: true, trail: true, globe: false, enterLabel: 'return' };
    this.shift = 'off';   // off | once | lock
    this.layer = 'letters'; // letters | numbers | symbols
    this.keys = [];
    this.active = new Map();
    this.centers = new Map();
    this.pitch = 36;

    this.rows = el('div', 'kb-rows');
    this.canvas = el('canvas', 'kb-trail');
    this.balloon = el('div', 'kb-balloon');
    this.balloon.hidden = true;
    this.variants = el('div', 'kb-variants');
    this.variants.hidden = true;
    root.append(this.rows, this.canvas, this.balloon, this.variants);
    this.ctx = this.canvas.getContext('2d');
    this.trail = [];

    root.addEventListener('pointerdown', (e) => this._down(e));
    root.addEventListener('pointermove', (e) => this._move(e));
    root.addEventListener('pointerup', (e) => this._up(e));
    root.addEventListener('pointercancel', (e) => this._cancel(e));
    // Keep the text field focused and stop the browser's own gestures.
    root.addEventListener('touchstart', (e) => e.preventDefault(), { passive: false });
    root.addEventListener('mousedown', (e) => e.preventDefault());
    root.addEventListener('contextmenu', (e) => e.preventDefault());
    new ResizeObserver(() => this.measure()).observe(root);
    this.render();
  }

  configure(opts) {
    Object.assign(this.opts, opts);
    this.render();
  }

  setShift(shift) {
    if (shift === this.shift) return;
    this.shift = shift;
    this.root.dataset.shift = shift;
    for (const k of this.keys) if (k.type === 'char' && isLetter(k.ch)) k.el.firstChild.textContent = this._shown(k.ch);
  }

  setLayer(layer) {
    this.layer = layer;
    this.render();
  }

  _shown(ch) { return this.shift !== 'off' && this.layer === 'letters' ? ch.toUpperCase() : ch; }

  // ---------------------------------------------------------------- drawing

  render() {
    this._cancelAll();
    this.rows.textContent = '';
    this.keys = [];
    this.root.dataset.shift = this.shift;
    this.root.dataset.layer = this.layer;
    const row = () => { const r = el('div', 'kb-row'); this.rows.append(r); return r; };
    const add = (r, type, label, ch, cls = '') => {
      const k = el('div', `key ${type === 'char' ? 'key-char' : 'key-mod'} ${cls}`.trim());
      k.append(el('span', null, label));
      r.append(k);
      this.keys.push({ el: k, type, ch });
      return k;
    };
    const chars = (r, str, cls) => { for (const ch of str) add(r, 'char', this._shown(ch), ch, cls); };

    if (this.layer === 'letters') {
      const rows = LAYOUTS[this.opts.layout].rows;
      if (this.opts.numberRow) chars(row(), NUMBER_ROW, 'key-num');
      chars(row(), rows[0]);
      chars(row(), rows[1]);
      const r3 = row();
      add(r3, 'shift', '', null, 'key-shift').setAttribute('aria-label', 'Shift');
      chars(r3, rows[2]);
      add(r3, 'back', '', null, 'key-back').setAttribute('aria-label', 'Delete');
    } else {
      const set = this.layer === 'numbers' ? NUMBERS : SYMBOLS;
      chars(row(), set[0]);
      chars(row(), set[1]);
      const r3 = row();
      add(r3, 'layer', this.layer === 'numbers' ? '#+=' : '123', this.layer === 'numbers' ? 'symbols' : 'numbers', 'key-small');
      chars(r3, set[2], 'key-wide');
      add(r3, 'back', '', null, 'key-back').setAttribute('aria-label', 'Delete');
    }
    const r4 = row();
    r4.classList.add('kb-row-bottom');
    add(r4, 'layer', this.layer === 'letters' ? '123' : 'ABC', this.layer === 'letters' ? 'numbers' : 'letters', 'key-small key-layer');
    if (this.opts.globe) add(r4, 'globe', '', null, 'key-small key-globe').setAttribute('aria-label', 'Next keyboard');
    if (this.opts.punctKeys) add(r4, 'char', ',', ',');
    add(r4, 'space', 'space', null, 'key-space');
    if (this.opts.punctKeys) add(r4, 'char', '.', '.');
    add(r4, 'enter', this.opts.enterLabel || 'return', null, 'key-small key-enter');
    this.measure();
  }

  // Record where every key is, and report the letter centres in key widths.
  measure() {
    const box = this.root.getBoundingClientRect();
    if (!box.width) return;
    for (const k of this.keys) {
      const r = k.el.getBoundingClientRect();
      k.x0 = r.left - box.left; k.x1 = r.right - box.left;
      k.y0 = r.top - box.top; k.y1 = r.bottom - box.top;
      k.cx = (k.x0 + k.x1) / 2; k.cy = (k.y0 + k.y1) / 2;
    }
    const first = this.keys.filter((k) => k.type === 'char').slice(0, 2);
    if (first.length === 2) this.pitch = first[1].cx - first[0].cx;
    const dpr = window.devicePixelRatio || 1;
    this.canvas.width = Math.round(box.width * dpr);
    this.canvas.height = Math.round(box.height * dpr);
    this.ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
    if (this.layer === 'letters') {
      this.centers = new Map();
      for (const k of this.keys) if (k.type === 'char' && isLetter(k.ch)) this.centers.set(k.ch, [k.cx / this.pitch, k.cy / this.pitch]);
      this.on.layout?.(this.centers);
    }
  }

  // The key under a point: the one it is inside, or the nearest one if it landed in a gap.
  keyAt(x, y) {
    let best = null, bestD = Infinity;
    for (const k of this.keys) {
      if (x >= k.x0 && x <= k.x1 && y >= k.y0 && y <= k.y1) return k;
      const d = Math.hypot(Math.max(k.x0 - x, 0, x - k.x1), Math.max(k.y0 - y, 0, y - k.y1));
      if (d < bestD) { bestD = d; best = k; }
    }
    return bestD < this.pitch * 0.6 ? best : null;
  }

  // ---------------------------------------------------------------- pointers

  _pt(e) {
    const box = this.root.getBoundingClientRect();
    return { x: e.clientX - box.left, y: e.clientY - box.top };
  }

  _down(e) {
    if (e.pointerType === 'mouse' && e.button !== 0) return;
    e.preventDefault();
    const p = this._pt(e);
    const key = this.keyAt(p.x, p.y);
    if (!key) return;
    // A second finger landing finishes the first finger's key: fast two-thumb typing overlaps.
    for (const o of this.active.values()) {
      if (o.mode === 'swipe') return;
      if (o.mode === 'tap') this._tap(o);
    }
    try { this.root.setPointerCapture(e.pointerId); } catch { /* synthetic events */ }
    const st = { id: e.pointerId, key, x0: p.x, y0: p.y, x: p.x, y: p.y, mode: 'tap', pts: [[p.x, p.y]], timer: 0 };
    this.active.set(e.pointerId, st);
    key.el.classList.add('down');

    if (key.type === 'char') {
      this._showBalloon(key);
      if (VARIANTS[key.ch]) st.timer = setTimeout(() => this._openVariants(st), HOLD_MS);
    } else if (key.type === 'back') {
      this.on.backspace();
      st.mode = 'repeat';
      let n = 0;
      const again = () => {
        n++;
        if (n > 14) this.on.backspaceWord(); else this.on.backspace();
        st.timer = setTimeout(again, n > 14 ? 190 : 75);
      };
      st.timer = setTimeout(again, HOLD_MS);
    } else if (key.type === 'shift') {
      st.mode = 'done';
      this.on.shift();
    } else if (key.type === 'globe') {
      st.mode = 'done';
      this.on.globe?.();
    } else if (key.type === 'layer') {
      st.mode = 'done';
      this.active.delete(e.pointerId);
      this.setLayer(key.ch);
    }
  }

  _move(e) {
    const st = this.active.get(e.pointerId);
    if (!st) return;
    const p = this._pt(e);
    st.x = p.x; st.y = p.y;
    const key = st.key;

    if (st.mode === 'tap') {
      const far = Math.hypot(p.x - st.x0, p.y - st.y0);
      if (key.type === 'space') {
        if (Math.abs(p.x - st.x0) > 14) { st.mode = 'caret'; st.cx = p.x; this.root.classList.add('caret-mode'); }
      } else if (key.type === 'char') {
        const canSwipe = this.opts.swipe && this.layer === 'letters' && isLetter(key.ch);
        if (canSwipe && far > this.pitch * SWIPE_START) {
          st.mode = 'swipe';
          clearTimeout(st.timer);
          key.el.classList.remove('down');
          this.balloon.hidden = true;
          this.root.classList.add('swiping');
          st.lastProgress = 0;
        } else if (!canSwipe) {
          // slide to a neighbouring key before letting go
          const now = this.keyAt(p.x, p.y);
          if (now && now !== key && now.type === 'char') {
            clearTimeout(st.timer);
            key.el.classList.remove('down');
            st.key = now;
            now.el.classList.add('down');
            this._showBalloon(now);
          }
        }
      }
    }
    if (st.mode === 'swipe') {
      const events = e.getCoalescedEvents ? e.getCoalescedEvents() : [];
      const t = performance.now();
      for (const ce of events.length ? events : [e]) {
        const q = this._pt(ce);
        const last = st.pts[st.pts.length - 1];
        if (Math.hypot(q.x - last[0], q.y - last[1]) < 1.5) continue;
        st.pts.push([q.x, q.y]);
        this.trail.push({ x: q.x, y: q.y, t });
      }
      this._animateTrail();
      if (this.on.swipeProgress && t - st.lastProgress > 110 && st.pts.length > 6) {
        st.lastProgress = t;
        this.on.swipeProgress(this._normalised(st.pts));
      }
    } else if (st.mode === 'caret') {
      const steps = Math.trunc((p.x - st.cx) / 9);
      if (steps) { st.cx += steps * 9; this.on.caret(steps); }
    } else if (st.mode === 'hold') {
      this._pickVariant(st, p.x);
    }
  }

  _up(e) {
    const st = this.active.get(e.pointerId);
    if (!st) return;
    this.active.delete(e.pointerId);
    clearTimeout(st.timer);
    st.key.el.classList.remove('down');
    if (st.mode === 'tap') {
      this._tap(st);
    } else if (st.mode === 'swipe') {
      this.root.classList.remove('swiping');
      let len = 0;
      for (let i = 1; i < st.pts.length; i++) len += Math.hypot(st.pts[i][0] - st.pts[i - 1][0], st.pts[i][1] - st.pts[i - 1][1]);
      if (len < this.pitch * SWIPE_MIN) { st.mode = 'tap'; this._tap(st); } else this.on.swipe(this._normalised(st.pts));
    } else if (st.mode === 'hold') {
      this.variants.hidden = true;
      this.on.char(st.choice);
    } else if (st.mode === 'caret') {
      this.root.classList.remove('caret-mode');
    }
    if (!this.active.size) this.balloon.hidden = true;
  }

  _cancel(e) {
    const st = this.active.get(e.pointerId);
    if (!st) return;
    this.active.delete(e.pointerId);
    this._drop(st);
  }

  _cancelAll() {
    for (const st of this.active.values()) this._drop(st);
    this.active.clear();
  }

  _drop(st) {
    clearTimeout(st.timer);
    st.key.el.classList.remove('down');
    this.balloon.hidden = true;
    this.variants.hidden = true;
    this.root.classList.remove('swiping', 'caret-mode');
  }

  _tap(st) {
    st.mode = 'done';
    clearTimeout(st.timer);
    const key = st.key;
    key.el.classList.remove('down');
    this.balloon.hidden = true;
    if (key.type === 'char') this.on.char(this._shown(key.ch));
    else if (key.type === 'space') this.on.space();
    else if (key.type === 'enter') this.on.enter();
  }

  _normalised(pts) { return pts.map(([x, y]) => [x / this.pitch, y / this.pitch]); }

  // ---------------------------------------------------------------- pop-ups

  _showBalloon(key) {
    if (!this.opts.popups) return;
    const b = this.balloon;
    b.textContent = this._shown(key.ch);
    b.hidden = false;
    const w = Math.max(key.x1 - key.x0, 30) * 1.4;
    b.style.width = `${w}px`;
    b.style.left = `${Math.min(Math.max(key.cx - w / 2, 2), this.root.clientWidth - w - 2)}px`;
    b.style.top = `${key.y0 - (key.y1 - key.y0) * 1.25}px`;
    b.style.height = `${(key.y1 - key.y0) * 1.2}px`;
  }

  _openVariants(st) {
    const key = st.key;
    const list = [...VARIANTS[key.ch]].map((ch) => this._shown(ch));
    st.mode = 'hold';
    this.balloon.hidden = true;
    const v = this.variants;
    v.textContent = '';
    const cell = Math.max(key.x1 - key.x0, 32);
    st.options = list.map((ch) => {
      const o = el('span', 'kb-variant', ch);
      o.style.width = `${cell}px`;
      v.append(o);
      return { ch, el: o };
    });
    const w = cell * list.length + 8;
    const left = Math.min(Math.max(key.cx - cell / 2 - 4, 2), this.root.clientWidth - w - 2);
    v.style.left = `${left}px`;
    v.style.top = `${key.y0 - (key.y1 - key.y0) * 1.25}px`;
    v.style.height = `${(key.y1 - key.y0) * 1.15}px`;
    v.hidden = false;
    st.left = left + 4;
    st.cell = cell;
    this._pickVariant(st, st.x);
  }

  _pickVariant(st, x) {
    const i = Math.min(st.options.length - 1, Math.max(0, Math.floor((x - st.left) / st.cell)));
    st.options.forEach((o, k) => o.el.classList.toggle('on', k === i));
    st.choice = st.options[i].ch;
  }

  // ---------------------------------------------------------------- swipe trail

  _animateTrail() {
    if (this._raf || !this.opts.trail) { if (!this.opts.trail) this.trail = []; return; }
    const frame = () => {
      this._raf = 0;
      const now = performance.now();
      const c = this.ctx;
      c.clearRect(0, 0, this.canvas.width, this.canvas.height);
      while (this.trail.length && now - this.trail[0].t > TRAIL_MS) this.trail.shift();
      const swiping = [...this.active.values()].some((s) => s.mode === 'swipe');
      if (this.trail.length > 1) {
        c.lineCap = 'round';
        c.lineJoin = 'round';
        c.strokeStyle = getComputedStyle(this.root).getPropertyValue('--kb-accent').trim() || '#2f4bff';
        for (let i = 1; i < this.trail.length; i++) {
          const a = this.trail[i - 1], b = this.trail[i];
          const life = 1 - (now - b.t) / TRAIL_MS;
          c.globalAlpha = Math.max(0, life) * 0.85;
          c.lineWidth = 2 + 7 * life;
          c.beginPath();
          c.moveTo(a.x, a.y);
          c.lineTo(b.x, b.y);
          c.stroke();
        }
        c.globalAlpha = 1;
      }
      if (this.trail.length || swiping) this._raf = requestAnimationFrame(frame);
    };
    this._raf = requestAnimationFrame(frame);
  }
}
