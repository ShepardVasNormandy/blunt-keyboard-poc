// The typing engine: language model, tap correction, swipe decoding. No DOM in here,
// so the same file runs in the page and in the node tests.
//
// Scores are natural-log probabilities ("nats"). A typing slip costs a few nats, a word's
// likelihood in context is worth a few nats, and the two are simply added.

export const START = '<s>'; // context marker: start of a sentence

// ---- tap correction costs, in nats ----
const COST = {
  nearKey: 2.2,      // hit the key next to the right one
  farKey: 6.0,       // hit some other key
  vowel: 3.5,        // a spelling slip rather than a finger slip: definately
  swap: 2.5,         // two letters in the wrong order
  missing: 3.0,      // left a letter out
  missingDouble: 1.8, // "tomorow"
  apostrophe: 0.3,   // "dont"
  extra: 3.5,        // an extra letter
  extraDouble: 2.0,  // "helllo"
  extraNear: 2.8,    // brushed a neighbouring key on the way
  firstLetter: 1.0,  // people rarely get the first letter wrong
  max: 7.5,          // give up beyond roughly two slips
};
const EXACT_BONUS = 4.0;       // what was typed is probably what was meant
const COMPLETE_BASE = 1.0;     // finishing a word for someone is a guess...
const COMPLETE_PER_LETTER = 0.35; // ...and a bigger one the more letters are missing

// ---- swipe decoding ----
const SW_N = 40;        // points each path is resampled to
const SW_REACH = 1.7;   // how far (key widths) the first and last point may be from the word's first and last key
export const TUNING = {
  shape: 9.0,  // nats per (key width)^2 of mean squared distance between gesture and word path
  ends: 2.5,   // extra weight on where the gesture starts and stops
  lm: 1.0,     // weight of the language model
};

// Valid words that people nearly always mean as the contraction.
const CONTRACTIONS = { cant: "can't", wont: "won't", im: "i'm", ive: "i've", id: null, ill: null };

const VOWEL = {};
for (const ch of 'aeiou') VOWEL[ch.charCodeAt(0)] = true;

const norm = (s) => s.toLowerCase().replace(/[\u2019\u2018`]/g, "'");
const deaccent = (s) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '');

class TopK {
  constructor(k) { this.k = k; this.items = []; }
  floor() { return this.items.length < this.k ? -Infinity : this.items[this.items.length - 1].score; }
  push(item) {
    const a = this.items;
    if (a.length >= this.k && item.score <= a[a.length - 1].score) return;
    let i = a.length;
    while (i > 0 && a[i - 1].score < item.score) i--;
    a.splice(i, 0, item);
    if (a.length > this.k) a.pop();
  }
}

export class Engine {
  // records: the parsed language pack (see tools/build-data.mjs). memory: a Memory.
  constructor(records, memory) {
    const meta = records[0];
    const n = records.length - 1;
    this.meta = meta;
    this.memory = memory;
    this.n = n;
    this.words = new Array(n);
    this.puni = new Float64Array(n);
    this.next = new Array(n);
    this.cased = new Map();
    this.index = new Map();
    for (let i = 0; i < n; i++) {
      const r = records[i + 1];
      this.words[i] = r[0];
      this.puni[i] = Math.pow(10, r[1] / 100 - 9);
      if (r[2]) this.cased.set(r[0], r[2]);
      this.next[i] = r[3].length ? r[3] : null;
      this.index.set(r[0], i);
    }
    this.starters = meta.starters;

    // tap correction: words by first letter
    const byFirst = new Map();
    for (let i = 0; i < n; i++) {
      const ch = this.words[i][0];
      if (!byFirst.has(ch)) byFirst.set(ch, []);
      byFirst.get(ch).push(i);
    }
    this.byFirst = byFirst;

    // swipe: words by first + last letter
    this.letters = new Array(n);
    const byEnds = new Map();
    for (let i = 0; i < n; i++) {
      const l = this.words[i].replace(/[^a-z]/g, '');
      this.letters[i] = l;
      if (l.length < 2) continue;
      const key = l[0] + l[l.length - 1];
      if (!byEnds.has(key)) byEnds.set(key, []);
      byEnds.get(key).push(i);
    }
    this.byEnds = byEnds;

    this._D = new Float32Array(48 * 52);
    this.userWords = [];
    this.setLayout(new Map());
    this.syncMemory();
  }

  // ---------------------------------------------------------------- vocabulary

  // Call after the memory changes: picks up words this person taught the keyboard.
  syncMemory() {
    this.userWords = [];
    for (const [word] of Object.entries(this.memory.d.words)) {
      if (this.index.has(word) || !this.memory.knows(word)) continue;
      this.userWords.push({ word, letters: deaccent(word).replace(/[^a-z]/g, '') });
    }
    this._userTpl = new Map();
  }

  inDictionary(word) { return this.index.has(word); }
  isKnown(word) { return this.index.has(word) || this.memory.knows(word); }

  // How a lowercase word should be written: the person's own form first, then the dictionary's.
  // Possessives follow their noun (paris's -> Paris's).
  casedForm(word) {
    const own = this.memory.form(word);
    if (own) return own;
    const c = this.cased.get(word);
    if (c) return c;
    if (word.endsWith("'s")) {
      const base = word.slice(0, -2);
      const b = this.memory.form(base) || this.cased.get(base);
      if (b) return b + "'s";
    }
    return word;
  }

  // ---------------------------------------------------------------- language model

  // Prepare the context once per keystroke. prev: the previous word (lowercase), START, or null.
  context(prev) {
    const c = { prev, bi: null, own: null };
    let f = null;
    if (prev === START) f = this.starters;
    else if (prev) {
      const id = this.index.get(prev);
      if (id !== undefined) f = this.next[id];
    }
    if (f) {
      c.bi = new Map();
      for (let i = 0; i < f.length; i += 2) c.bi.set(f[i], Math.exp(-f[i + 1] / 10));
    }
    if (prev && prev !== START) c.own = this.memory.after(prev);
    return c;
  }

  // ln P(word | context). id is the dictionary id, or -1 for a word only this person uses.
  logProb(word, id, c) {
    const uni = id >= 0 ? this.puni[id] : 1e-8;
    let p = c.bi ? 0.75 * (c.bi.get(id) || 0) + 0.25 * uni : uni;
    const m = this.memory;
    const mine = m.count(word) / Math.max(m.total, 150);
    const mineHere = c.own ? (c.own.map.get(word) || 0) / Math.max(c.own.total, 4) : mine;
    p = 0.75 * p + 0.25 * (0.5 * mine + 0.5 * mineHere);
    return Math.log(p + 1e-12);
  }

  // The likeliest next words.
  predict(c, limit = 3) {
    const top = new TopK(limit);
    const seen = new Set();
    const add = (id, word) => {
      if (seen.has(word) || this.memory.isBlocked(word) || word === c.prev) return;
      seen.add(word);
      top.push({ word, score: this.logProb(word, id, c), kind: 'prediction' });
    };
    if (c.bi) for (const id of c.bi.keys()) add(id, this.words[id]);
    if (c.own) for (const w of c.own.map.keys()) add(this.index.has(w) ? this.index.get(w) : -1, w);
    for (let id = 0; id < 40; id++) add(id, this.words[id]);
    return top.items;
  }

  // ---------------------------------------------------------------- layout

  // centers: Map(letter -> [x, y]) in key widths.
  setLayout(centers) {
    this.centers = centers;
    this.adj = new Uint8Array(128 * 128);
    for (const [a, [ax, ay]] of centers) {
      for (const [b, [bx, by]] of centers) {
        if (a !== b && Math.hypot(ax - bx, ay - by) < 1.5) this.adj[a.charCodeAt(0) * 128 + b.charCodeAt(0)] = 1;
      }
    }
    this._tpl = new Map();
    this._tplLen = new Float32Array(this.n).fill(-1);
    this._userTpl = new Map();
  }

  _near(a, b) { return a < 128 && b < 128 && this.adj[a * 128 + b] === 1; }

  // ---------------------------------------------------------------- tap correction

  // Weighted edit distance between what was typed (t) and a word (w).
  // Sets this._full (cost if t was meant as all of w) and this._prefix / this._prefixAt
  // (cost if t is the beginning of w, and how many letters of w it covers).
  _edit(t, w) {
    const m = t.length, n = w.length;
    const cols = Math.min(n, m + 3);
    const W = cols + 1;
    const D = this._D;
    D[0] = 0;
    for (let j = 1; j <= cols; j++) D[j] = D[j - 1] + this._missing(w, j - 1) + (j === 1 ? COST.firstLetter : 0);
    for (let i = 1; i <= m; i++) {
      const a = t.charCodeAt(i - 1);
      const extra = this._extra(t, i - 1);
      let rowMin = D[i * W] = D[(i - 1) * W] + extra + (i === 1 ? COST.firstLetter : 0);
      for (let j = 1; j <= cols; j++) {
        const b = w.charCodeAt(j - 1);
        let v = D[(i - 1) * W + j - 1];
        if (a !== b) v += (this._near(a, b) ? COST.nearKey : VOWEL[a] && VOWEL[b] ? COST.vowel : COST.farKey) + (i === 1 && j === 1 ? COST.firstLetter : 0);
        const e = D[(i - 1) * W + j] + extra;
        if (e < v) v = e;
        const s = D[i * W + j - 1] + this._missing(w, j - 1);
        if (s < v) v = s;
        if (i > 1 && j > 1 && a !== b && a === w.charCodeAt(j - 2) && t.charCodeAt(i - 2) === b) {
          const x = D[(i - 2) * W + j - 2] + COST.swap;
          if (x < v) v = x;
        }
        D[i * W + j] = v;
        if (v < rowMin) rowMin = v;
      }
      if (rowMin > COST.max) return false;
    }
    this._full = n <= m + 3 ? D[m * W + n] : Infinity;
    this._prefix = Infinity;
    for (let j = Math.max(1, m - 1); j <= cols && j < n; j++) {
      if (D[m * W + j] < this._prefix) { this._prefix = D[m * W + j]; this._prefixAt = j; }
    }
    return true;
  }

  _missing(w, j) {
    const ch = w.charCodeAt(j);
    if (ch === 39) return COST.apostrophe;
    if (j > 0 && w.charCodeAt(j - 1) === ch) return COST.missingDouble;
    return COST.missing;
  }

  _extra(t, i) {
    const ch = t.charCodeAt(i);
    if (i > 0 && t.charCodeAt(i - 1) === ch) return COST.extraDouble;
    if ((i > 0 && this._near(ch, t.charCodeAt(i - 1))) || (i + 1 < t.length && this._near(ch, t.charCodeAt(i + 1)))) return COST.extraNear;
    return COST.extra;
  }

  // Candidates for the word being typed, best first.
  // kind: 'exact' (it is a word), 'correction' (a word it could be a slip for), 'completion' (a longer word).
  suggest(typed, c, limit = 6) {
    const t = norm(typed);
    const m = t.length;
    if (!m || m > 40) return [];
    const top = new TopK(limit);
    const maxFix = Math.min(COST.max, 2.0 + 0.8 * m); // short words cannot absorb two slips
    const consider = (word, id) => {
      const n = word.length;
      if (n < m - 2 || this.memory.isBlocked(word)) return;
      let cost = 0, left = 0, kind;
      if (word.startsWith(t)) {
        left = n - m;
        kind = left ? 'completion' : 'exact';
      } else {
        if (m === 1 || !this._edit(t, word)) return;
        const asWhole = this._full;
        const asStart = m >= 3 && this._prefix <= COST.missing ? this._prefix + COMPLETE_BASE + COMPLETE_PER_LETTER * (n - this._prefixAt) : Infinity;
        if (asWhole <= maxFix && asWhole <= asStart) { cost = asWhole; kind = 'correction'; }
        else if (asStart < Infinity) { cost = this._prefix; left = n - this._prefixAt; kind = 'completion'; }
        else return;
      }
      let score = this.logProb(word, id, c) - cost;
      if (kind === 'exact') score += EXACT_BONUS;
      if (left) score -= COMPLETE_BASE + COMPLETE_PER_LETTER * left;
      if (score > top.floor()) top.push({ word, score, cost, kind });
    };

    const firsts = new Set([t[0]]);
    if (m > 1) {
      firsts.add(t[1]); // swapped or missing first letter
      const a = t.charCodeAt(0);
      for (const ch of this.centers.keys()) if (this._near(a, ch.charCodeAt(0))) firsts.add(ch);
    }
    for (const ch of firsts) {
      const ids = this.byFirst.get(ch);
      if (ids) for (let k = 0; k < ids.length; k++) consider(this.words[ids[k]], ids[k]);
    }
    for (const u of this.userWords) consider(u.word, -1);
    return top.items;
  }

  // What should happen to a finished word when space is pressed.
  //   mode: 'off' | 'careful' | 'assertive'
  // Returns { word, changed, why } where word is lowercase unless it was left alone.
  decide(typed, c, mode) {
    const keep = (why) => ({ word: typed, changed: false, why });
    const t = norm(typed);
    if (mode === 'off') return keep('autocorrect is off');
    if (t.length < 2) return keep('single letter');
    if (/\d/.test(t)) return keep('has a digit');
    if (/[A-Z\u00c0-\u00de]/.test(typed.slice(1)) && typed !== typed.toUpperCase()) return keep('you chose the capitals');
    if (this.memory.knows(t)) return keep('in your memory');

    const fixed = CONTRACTIONS[t];
    if (fixed && !this.memory.isBlocked(fixed)) return { word: fixed, changed: true, why: 'apostrophe' };

    const list = this.suggest(typed, c, 8);
    if (this.index.has(t)) {
      if (mode !== 'assertive') return keep('a real word');
      // Assertive: replace a real word only when another is overwhelmingly likelier here.
      const self = list.find((s) => s.kind === 'exact');
      const rival = list.find((s) => s.kind === 'correction');
      if (self && rival && rival.cost <= COST.swap && rival.score > self.score + 3) return { word: rival.word, changed: true, why: this._why(t, rival.word) + ', likelier here' };
      return keep('a real word');
    }

    const fixes = list.filter((s) => s.kind === 'correction');
    const best = fixes[0], second = fixes[1];
    if (!best) return keep('no close word');
    const why = this._why(t, best.word);
    if (why === 'apostrophe') return { word: best.word, changed: true, why };
    const lead = second ? best.score - second.score : Infinity;
    if (mode !== 'assertive') {
      // Short unknown tokens are usually abbreviations (ty, np, ofc): leave them unless the slip is obvious.
      if (t.length <= 2) return keep('too short to be sure');
      if (t.length === 3 && (best.cost > COST.swap || lead < 2.0 || this.puni[this.index.get(best.word)] < 1e-4)) return keep('too short to be sure');
      if (best.cost > 4.6) return keep('not sure enough');
      if (lead < 1.0) return keep(`could be ${best.word} or ${second.word}`);
    } else if (lead < 0.3) return keep(`could be ${best.word} or ${second.word}`);
    return { word: best.word, changed: true, why };
  }

  _why(t, w) {
    if (w.replace(/'/g, '') === t) return 'apostrophe';
    if (w.length === t.length) {
      return [...w].sort().join('') === [...t].sort().join('') ? 'swapped letters' : 'nearby key';
    }
    return w.length > t.length ? 'missing letter' : 'extra letter';
  }

  // ---------------------------------------------------------------- swipe decoding

  // Resample a polyline (flat [x0, y0, x1, y1, ...]) to SW_N evenly spaced points.
  // Returns the path length; the points go into `out`.
  static resample(flat, out) {
    const count = flat.length / 2;
    let total = 0;
    for (let i = 1; i < count; i++) total += Math.hypot(flat[2 * i] - flat[2 * i - 2], flat[2 * i + 1] - flat[2 * i - 1]);
    if (count === 1 || total === 0) {
      for (let k = 0; k < SW_N; k++) { out[2 * k] = flat[0]; out[2 * k + 1] = flat[1]; }
      return 0;
    }
    const step = total / (SW_N - 1);
    let seg = 1, walked = 0;
    let segLen = Math.hypot(flat[2] - flat[0], flat[3] - flat[1]);
    for (let k = 0; k < SW_N; k++) {
      const target = k * step;
      while (seg < count - 1 && walked + segLen < target) {
        walked += segLen;
        seg++;
        segLen = Math.hypot(flat[2 * seg] - flat[2 * seg - 2], flat[2 * seg + 1] - flat[2 * seg - 1]);
      }
      const f = segLen > 0 ? Math.min(1, (target - walked) / segLen) : 0;
      out[2 * k] = flat[2 * seg - 2] + f * (flat[2 * seg] - flat[2 * seg - 2]);
      out[2 * k + 1] = flat[2 * seg - 1] + f * (flat[2 * seg + 1] - flat[2 * seg - 1]);
    }
    return total;
  }

  // The ideal path for a word: straight lines through its keys. Returns { pts, len } or null.
  _template(letters) {
    const flat = [];
    let last = '';
    for (const ch of letters) {
      if (ch === last) continue;
      const p = this.centers.get(ch);
      if (!p) return null;
      flat.push(p[0], p[1]);
      last = ch;
    }
    if (flat.length < 2) return null;
    const pts = new Float32Array(SW_N * 2);
    const len = Engine.resample(flat, pts);
    return { pts, len };
  }

  _templateFor(id) {
    let tpl = this._tpl.get(id);
    if (tpl === undefined) {
      if (this._tpl.size > 12000) this._tpl.clear();
      tpl = this._template(this.letters[id]);
      this._tpl.set(id, tpl);
      this._tplLen[id] = tpl ? tpl.len : -2;
    }
    return tpl;
  }

  // points: [[x, y], ...] in key widths, in the same space as the layout centres.
  // Returns candidates best first: { word, score, shape }.
  decodeSwipe(points, c, limit = 6) {
    const flat = new Float32Array(points.length * 2);
    points.forEach((p, i) => { flat[2 * i] = p[0]; flat[2 * i + 1] = p[1]; });
    const g = new Float32Array(SW_N * 2);
    const len = Engine.resample(flat, g);
    if (len < 0.5) return [];

    const starts = [], ends = [];
    const ex = g[2 * SW_N - 2], ey = g[2 * SW_N - 1];
    for (const [ch, [x, y]] of this.centers) {
      if (Math.hypot(x - g[0], y - g[1]) < SW_REACH) starts.push(ch);
      if (Math.hypot(x - ex, y - ey) < SW_REACH) ends.push(ch);
    }

    const top = new TopK(limit);
    const SW_SHAPE = TUNING.shape, SW_ENDS = TUNING.ends;
    const consider = (word, id, tpl) => {
      if (!tpl || this.memory.isBlocked(word)) return;
      // People cut corners, so a gesture is usually a little shorter than the ideal path.
      if (len < 0.5 * tpl.len - 1.0 || len > 1.4 * tpl.len + 1.6) return;
      const lm = TUNING.lm * this.logProb(word, id, c);
      const t = tpl.pts;
      const d0 = (g[0] - t[0]) ** 2 + (g[1] - t[1]) ** 2;
      const d1 = (ex - t[2 * SW_N - 2]) ** 2 + (ey - t[2 * SW_N - 1]) ** 2;
      const budget = (lm - SW_ENDS * (d0 + d1) - top.floor()) * SW_N / SW_SHAPE; // stop summing once it cannot make the list
      if (budget <= 0) return;
      let sum = 0;
      for (let i = 0; i < 2 * SW_N; i += 2) {
        const dx = g[i] - t[i], dy = g[i + 1] - t[i + 1];
        sum += dx * dx + dy * dy;
        if (sum > budget) return;
      }
      const shape = sum / SW_N;
      top.push({ word, score: lm - SW_SHAPE * shape - SW_ENDS * (d0 + d1), shape });
    };

    for (const s of starts) {
      for (const e of ends) {
        const ids = this.byEnds.get(s + e);
        if (!ids) continue;
        for (let k = 0; k < ids.length; k++) {
          const id = ids[k];
          const known = this._tplLen[id];
          if (known === -2) continue;
          if (known >= 0 && (len < 0.5 * known - 1.0 || len > 1.4 * known + 1.6)) continue;
          consider(this.words[id], id, this._templateFor(id));
        }
      }
    }
    for (const u of this.userWords) {
      const l = u.letters;
      if (l.length < 2 || !starts.includes(l[0]) || !ends.includes(l[l.length - 1])) continue;
      if (!this._userTpl.has(u.word)) this._userTpl.set(u.word, this._template(l));
      consider(u.word, -1, this._userTpl.get(u.word));
    }
    return top.items;
  }
}

// Parse a language pack that was fetched as text.
export function parsePack(text) { return JSON.parse(text); }
