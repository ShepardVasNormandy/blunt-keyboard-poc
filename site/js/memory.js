// Everything the keyboard learns about one person, as plain data they can read, edit and export.
//
//   words     { word: { c: uses, t: lastUsed, f?: "Form", k?: 1 } }   k = explicitly kept or added
//   pairs     { "prev next": { c, t } }
//   blocked   { word: 1 }            never suggest, never swipe to
//   shortcuts { "omw": "On my way!" }

const EMPTY = () => ({ v: 1, words: {}, pairs: {}, blocked: {}, shortcuts: {} });

export class Memory {
  constructor(data) {
    this.load(data);
    this.onChange = () => {};
  }

  load(data) {
    const d = EMPTY();
    if (data && typeof data === 'object') {
      for (const [w, e] of Object.entries(data.words || {})) {
        if (typeof w === 'string' && e && e.c > 0) d.words[w] = { c: +e.c | 0, t: +e.t || 0, ...(typeof e.f === 'string' ? { f: e.f } : {}), ...(e.k ? { k: 1 } : {}) };
      }
      for (const [p, e] of Object.entries(data.pairs || {})) {
        if (p.includes(' ') && e && e.c > 0) d.pairs[p] = { c: +e.c | 0, t: +e.t || 0 };
      }
      for (const w of Object.keys(data.blocked || {})) d.blocked[w] = 1;
      for (const [k, v] of Object.entries(data.shortcuts || {})) if (typeof v === 'string') d.shortcuts[k] = v;
    }
    this.d = d;
    this._reindex();
  }

  _reindex() {
    this.total = 0;
    for (const e of Object.values(this.d.words)) this.total += e.c;
    this._after = null;
  }

  _changed() {
    this._after = null;
    this.onChange();
  }

  toJSON() { return this.d; }

  // ---- reading ----
  count(word) { const e = this.d.words[word]; return e ? e.c : 0; }
  form(word) { const e = this.d.words[word]; return e && e.f ? e.f : null; }
  isBlocked(word) { return this.d.blocked[word] === 1; }
  shortcut(key) { return Object.hasOwn(this.d.shortcuts, key) ? this.d.shortcuts[key] : null; }

  // A word outside the dictionary counts as known once it was kept on purpose or used twice.
  knows(word) { const e = this.d.words[word]; return !!e && (e.k === 1 || e.c >= 2); }

  // Map(next -> count) for everything this person typed after `prev`.
  after(prev) {
    if (!this._after) {
      this._after = new Map();
      for (const [key, e] of Object.entries(this.d.pairs)) {
        const i = key.indexOf(' ');
        const a = key.slice(0, i), b = key.slice(i + 1);
        if (!this._after.has(a)) this._after.set(a, { map: new Map(), total: 0 });
        const slot = this._after.get(a);
        slot.map.set(b, e.c);
        slot.total += e.c;
      }
    }
    return this._after.get(prev) || null;
  }

  // ---- learning ----
  seen(word, prev, form) {
    const now = Date.now();
    const e = this.d.words[word] || (this.d.words[word] = { c: 0, t: now });
    e.c++; e.t = now; this.total++;
    if (form && form !== word) e.f = form;
    if (prev && prev !== '<s>') {
      const key = prev + ' ' + word;
      const p = this.d.pairs[key] || (this.d.pairs[key] = { c: 0, t: now });
      p.c++; p.t = now;
    }
    this._changed();
  }

  // Take back one `seen`, for a word that was deleted or replaced straight away.
  unsee(word, prev) {
    const e = this.d.words[word];
    if (e) {
      e.c--; this.total--;
      if (e.c <= 0 && !e.k) delete this.d.words[word];
    }
    if (prev) {
      const key = prev + ' ' + word;
      const p = this.d.pairs[key];
      if (p && --p.c <= 0) delete this.d.pairs[key];
    }
    this._changed();
  }

  keep(word, form) {
    const e = this.d.words[word] || (this.d.words[word] = { c: 0, t: Date.now() });
    if (e.c === 0) { e.c = 1; this.total++; }
    e.k = 1;
    if (form) e.f = form; // may equal the word: "keep paris lowercase" is a choice too
    delete this.d.blocked[word];
    this._changed();
  }

  setForm(word, form) {
    const e = this.d.words[word];
    if (!e) return;
    if (form && form !== word) e.f = form; else delete e.f;
    this._changed();
  }

  forgetWord(word) {
    const e = this.d.words[word];
    if (e) { this.total -= e.c; delete this.d.words[word]; }
    for (const key of Object.keys(this.d.pairs)) {
      const [a, b] = key.split(' ');
      if (a === word || b === word) delete this.d.pairs[key];
    }
    this._changed();
  }

  forgetPair(key) { delete this.d.pairs[key]; this._changed(); }
  block(word) { this.d.blocked[word] = 1; this._changed(); }
  unblock(word) { delete this.d.blocked[word]; this._changed(); }
  setShortcut(key, text) { this.d.shortcuts[key] = text; this._changed(); }
  removeShortcut(key) { delete this.d.shortcuts[key]; this._changed(); }
  wipe() { this.d = EMPTY(); this._reindex(); this._changed(); }
}
