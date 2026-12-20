// The controller: owns the text, decides what each key press means, and draws the
// suggestion bar, the Memory view and the Options view.
import { Engine, START } from './engine.js';
import { Memory } from './memory.js';
import { Keyboard } from './keyboard.js';
import { COLOURWAYS } from './layouts.js';
import { HostDoc } from './host.js';

const $ = (id) => document.getElementById(id);
const app = $('app');

// Inside the iOS keyboard extension the page talks to Swift instead of owning a text field.
const native = !!window.webkit?.messageHandlers?.blunt;
const post = (message) => window.webkit.messageHandlers.blunt.postMessage(message);
const boot = window.BLUNT_BOOT || {};
let traits = {}; // what the host text field asks for: autocap, autocorrect, kind, returnKey, needsGlobe
const ta = native ? new HostDoc(post) : $('draft');
const bar = $('bar');

const STORE = { memory: 'blunt.memory.v1', settings: 'blunt.settings.v1', draft: 'blunt.draft.v1' };
const load = (key) => {
  try { return JSON.parse(native ? boot.store?.[key] ?? 'null' : localStorage.getItem(key)); } catch { return null; }
};
const save = (key, value) => {
  if (native) return post({ type: 'save', key, value: JSON.stringify(value) });
  try { localStorage.setItem(key, JSON.stringify(value)); } catch { /* private mode: carry on without saving */ }
};

const DEFAULTS = {
  layout: 'qwerty', colourway: 'stock', accent: '', keyHeight: 44, legend: 'system',
  numberRow: false, punctKeys: true, popups: true, swipe: true, trail: true,
  autocorrect: 'careful', autoCap: true, properNouns: true, doubleSpace: true, learn: true,
};
const LEGENDS = {
  system: '-apple-system, "SF Pro Text", "Segoe UI", Roboto, sans-serif',
  rounded: 'ui-rounded, "SF Pro Rounded", "Arial Rounded MT Bold", "Nunito", sans-serif',
  mono: '"IBM Plex Mono", ui-monospace, Menlo, monospace',
};
const AUTOCORRECT_HINTS = {
  off: 'Nothing is changed. Suggestions still appear above the keys.',
  careful: 'Fixes a word only when it is not a word, the fix is one small slip away, and there is one clear candidate. Real words and short abbreviations are left alone.',
  assertive: 'Also fixes two-slip typos, and swaps a real word for a much likelier one (form, from).',
};
const SEED_MEMORY = { shortcuts: { omw: 'on my way' } };

// Address bars, e-mail fields and fields that switch correction off get a keyboard that keeps its hands off.
const hostQuiet = () => native && (traits.autocorrect === false || traits.kind === 'email' || traits.kind === 'url');
const autocorrectMode = () => (hostQuiet() ? 'off' : settings.autocorrect);
const autoCapOn = () => settings.autoCap && !(native && (traits.autocap === 'none' || hostQuiet()));

const WORD_TAIL = /[\p{L}\p{N}][\p{L}\p{N}'\u2019]*$/u;
const norm = (s) => s.toLowerCase().replace(/[\u2019\u2018`]/g, "'");
const capitalise = (s) => s.charAt(0).toUpperCase() + s.slice(1);

let settings, memory, engine = null, kb;
const state = {
  view: 'write',
  shift: 'off', shiftAuto: false, shiftTapAt: 0, shiftQuietAt: -1,
  last: null,        // the last thing the keyboard inserted on its own, so one delete can take it back
  skip: null,        // a word the person just restored: leave it alone next time
  autoSpaceAt: -1,   // caret position right after a space the keyboard added
  lastKey: '',
  undo: null,
};

// ------------------------------------------------------------------ text helpers

const caret = () => ta.selectionStart;
const before = (pos = caret()) => ta.value.slice(0, pos);

function replace(start, end, text) { ta.setRangeText(text, start, end, 'end'); }
function insert(text) { ta.setRangeText(text, ta.selectionStart, ta.selectionEnd, 'end'); }

function wordBefore(pos = caret()) {
  const m = before(pos).match(WORD_TAIL);
  return m ? { text: m[0], start: pos - m[0].length, end: pos } : null;
}

// Addresses, handles, paths and anything with a dot or digit inside: never touched.
function isSpecial(w) {
  const lead = ta.value.slice(0, w.start).match(/\S*$/)[0];
  return /[@#/\\:_.\d]/.test(lead) || /\d/.test(w.text);
}

// The word that gives context to whatever starts at `start`.
function prevOf(start) {
  const s = ta.value.slice(Math.max(0, start - 80), start);
  if (!s.trim() || /\n[ \t]*$/.test(s)) return START;
  const t = s.replace(/[\s"'\u2019\u201d)\]]+$/u, '');
  if (!t || /[.!?\u2026]$/.test(t)) return START;
  const m = t.replace(/[,;:\u2013\u2014-]+$/, '').match(WORD_TAIL);
  return m ? norm(m[0]) : null;
}

function atSentenceStart() {
  const b = before();
  return !b.trim() || /\n[ \t]*$/.test(b) || /[.!?\u2026]["'\u201d\u2019)\]]*[ \t]+$/.test(b);
}

// Give a candidate the capitals of what the person typed: Tomorow -> Tomorrow, TEH -> THE.
function matchCase(typed, word) {
  if (typed.length > 1 && typed === typed.toUpperCase() && typed !== typed.toLowerCase()) return word.toUpperCase();
  if (typed[0] !== typed[0].toLowerCase()) return capitalise(word);
  return word;
}

// How a dictionary word is written on its own: your form, then names if that option is on.
function cased(lower) {
  if (!engine) return lower;
  const own = memory.form(lower);
  if (own) return own;
  if (settings.properNouns || lower === 'i' || lower.startsWith("i'")) return engine.casedForm(lower);
  return lower;
}

// A word about to be inserted whole (swipe, prediction): apply names, then the shift key.
function styled(lower) {
  const w = cased(lower);
  if (state.shift === 'lock') return w.toUpperCase();
  if (state.shift === 'once') return capitalise(w);
  return w;
}

// ------------------------------------------------------------------ the tape

function say(text, undo = null) {
  $('tape-text').textContent = text;
  state.undo = undo;
  $('tape-undo').hidden = !undo;
}

// ------------------------------------------------------------------ learning

function learn(lower, prev, written) {
  if (!settings.learn || hostQuiet() || !engine || !/\p{L}/u.test(lower) || lower.length > 30) return;
  const wasKnown = engine.isKnown(lower);
  // Capitals are learned only from the middle of a sentence, never from its first word,
  // and not from shouting.
  let form = null;
  if (written && written !== lower && prev !== START && engine.casedForm(lower) !== written) {
    if (written !== written.toUpperCase() || written.length <= 4) form = written;
  }
  memory.seen(lower, prev, form);
  if (!wasKnown && engine.isKnown(lower)) say(`Learned \u201c${memory.form(lower) || lower}\u201d. Edit or forget it in Memory.`);
}

// ------------------------------------------------------------------ finishing a tapped word

// Called when a word is ended by space, punctuation or return. May replace it.
function finishWord(w) {
  const raw = w.text;
  const lower = norm(raw);
  const prev = prevOf(w.start);
  const restored = state.skip && state.skip.start === w.start && state.skip.text === raw ? state.skip : null;
  state.skip = null;
  state.last = null;

  if (restored) {
    // Restoring a word and committing it again is an instruction: leave this one alone from now on.
    memory.keep(lower, restored.kind === 'case' || prev !== START ? raw : null);
    say(`Kept \u201c${raw}\u201d. It will not be changed again. Forget it in Memory to undo that.`);
    learn(lower, prev, raw);
    return;
  }

  let out = raw, kind = '', why = '';
  const shortcut = memory.shortcut(lower);
  if (shortcut !== null) {
    out = matchCase(raw, shortcut); kind = 'shortcut'; why = 'shortcut';
  } else if (engine && !isSpecial(w)) {
    const d = engine.decide(raw, engine.context(prev), autocorrectMode());
    if (d.changed) {
      out = matchCase(raw, cased(d.word)); kind = 'auto'; why = d.why;
    } else if (raw === lower && cased(lower) !== lower && !hostQuiet()) {
      out = cased(lower); kind = 'case'; why = memory.form(lower) ? 'your spelling' : 'name';
    }
  }

  if (out !== raw) {
    replace(w.start, w.end, out);
    state.last = { kind, from: w.start, start: w.start, text: out, original: raw, caret: caret(), prev, word: norm(out) };
    say(`${raw} \u2192 ${out} \u00b7 ${why}`, () => restoreLast());
  }
  if (kind !== 'shortcut') learn(norm(out), prev, out);
}

function lastIsLive() {
  const L = state.last;
  return !!L && ta.selectionStart === ta.selectionEnd && caret() === L.caret && ta.value.slice(L.start, L.start + L.text.length) === L.text;
}

// Take back the keyboard's last insertion: a correction goes back to what was typed,
// a swiped or picked word disappears.
function restoreLast() {
  const L = state.last;
  if (!lastIsLive()) return false;
  state.last = null;
  state.autoSpaceAt = -1;
  if (L.kind !== 'shortcut') memory.unsee(L.word, L.prev);
  if (L.original !== undefined) {
    replace(L.from, L.caret, L.original);
    if (L.kind === 'auto' || L.kind === 'case') {
      state.skip = { start: L.from, text: L.original, kind: L.kind };
      say(`Put \u201c${L.original}\u201d back. Press space to keep it for good.`);
    } else say('');
  } else {
    replace(L.from, L.caret, '');
    say('');
  }
  return true;
}

// ------------------------------------------------------------------ key handlers

function focusText() {
  if (native) return;
  if (document.activeElement !== ta && state.view === 'write') ta.focus({ preventScroll: true });
}

function onChar(ch) {
  focusText();
  const joinsWord = /[\p{L}\p{N}]/u.test(ch) || (/['\u2019]/.test(ch) && !!wordBefore());
  if (joinsWord) {
    insert(ch);
    state.last = null;
    state.autoSpaceAt = -1;
    if (state.shift === 'once') setShift('off');
  } else {
    const w = wordBefore();
    if (w) finishWord(w);
    const fixed = state.last;
    // Punctuation after a swiped or picked word goes before the space the keyboard added.
    let ate = false;
    if (state.autoSpaceAt === caret() && /[.,!?;:)\]}%\u201d]/.test(ch) && before().endsWith(' ')) {
      replace(caret() - 1, caret(), '');
      ate = true;
    }
    insert(ch);
    if (ate && /[.,!?;:]/.test(ch)) { insert(' '); state.autoSpaceAt = caret(); } else state.autoSpaceAt = -1;
    if (fixed && w) fixed.caret = caret(); // delete right after "teh." still restores teh
    else state.last = null;
  }
  state.lastKey = 'char';
  changed();
}

function onSpace() {
  focusText();
  const w = wordBefore();
  const pos = caret();
  if (w) {
    finishWord(w);
    insert(' ');
    if (state.last) state.last.caret = caret();
    state.autoSpaceAt = -1;
  } else if (state.autoSpaceAt === pos) {
    state.autoSpaceAt = -1; // the space is already there; the tap makes it a deliberate one
  } else if (settings.doubleSpace && state.lastKey === 'space' && /[\p{L}\p{N}"'\u2019)\]] $/u.test(before())) {
    replace(pos - 1, pos, '. ');
    state.last = null;
  } else {
    insert(' ');
    state.last = null;
  }
  state.lastKey = 'space';
  if (kb.layer !== 'letters') kb.setLayer('letters'); // back to letters after a number or symbol, as phones do
  changed();
}

function onEnter() {
  focusText();
  const w = wordBefore();
  if (w) finishWord(w);
  insert('\n');
  state.last = null;
  state.autoSpaceAt = -1;
  state.lastKey = 'enter';
  if (kb.layer !== 'letters') kb.setLayer('letters');
  changed();
}

function onBackspace() {
  focusText();
  if (ta.selectionStart !== ta.selectionEnd) insert('');
  else if (!restoreLast()) {
    const pos = caret();
    if (pos > 0) {
      const code = ta.value.charCodeAt(pos - 1);
      replace(pos - (code >= 0xdc00 && code <= 0xdfff && pos > 1 ? 2 : 1), pos, '');
    }
    state.last = null;
    state.autoSpaceAt = -1;
  }
  state.lastKey = 'back';
  changed();
}

function onBackspaceWord() {
  const m = before().match(/\S+\s*$/);
  if (m) replace(caret() - m[0].length, caret(), '');
  state.last = null;
  state.autoSpaceAt = -1;
  changed();
}

function onShift() {
  const now = performance.now();
  const doubleTap = state.lastKey === 'shift' && now - state.shiftTapAt < 350; // two taps in a row, nothing between
  state.shiftTapAt = now;
  state.lastKey = 'shift';
  if (state.shift === 'lock') setShift('off');
  else if (doubleTap) setShift('lock');
  else if (state.shift === 'once') {
    if (state.shiftAuto) state.shiftQuietAt = caret(); // "no capital here" is respected until the caret moves
    setShift('off');
  } else setShift('once');
  state.shiftAuto = false;
  refresh();
}

function setShift(s) {
  state.shift = s;
  kb.setShift(s);
}

// Capital at the start of a sentence, unless the person just switched it off right here.
function updateShift() {
  if (state.shift === 'lock') return;
  if (state.shiftQuietAt !== caret()) state.shiftQuietAt = -1;
  if (autoCapOn() && atSentenceStart() && state.shiftQuietAt === -1) {
    if (state.shift === 'off') { setShift('once'); state.shiftAuto = true; }
  } else if (state.shiftAuto && state.shift === 'once') {
    setShift('off');
    state.shiftAuto = false;
  }
}

function onCaret(steps) {
  if (native) { // the host moves its own caret and reports back
    ta.move(steps);
    state.last = null;
    state.autoSpaceAt = -1;
    return;
  }
  const pos = Math.min(ta.value.length, Math.max(0, caret() + steps));
  ta.selectionStart = ta.selectionEnd = pos;
  state.last = null;
  state.autoSpaceAt = -1;
  updateShift();
  refresh();
}

// ------------------------------------------------------------------ whole words: swipes and picks

function insertWord(lower, kind, alts, prev) {
  const from = ta.selectionStart;
  const b = before(from);
  const lead = b && !/[\s(\[{\u201c\u2018"'\-\u2013\u2014/]$/.test(b) ? ' ' : '';
  const text = styled(lower);
  insert(lead + text + ' ');
  state.last = { kind, from, start: from + lead.length, text, caret: caret(), prev, word: lower, alts };
  state.autoSpaceAt = caret();
  if (state.shift === 'once') setShift('off');
  learn(lower, prev, null);
}

function onSwipe(points) {
  focusText();
  if (!engine) return;
  const w = wordBefore();
  if (w) { finishWord(w); insert(' '); }
  const prev = prevOf(caret());
  const t0 = performance.now();
  const out = engine.decodeSwipe(points, engine.context(prev), 6);
  const ms = performance.now() - t0;
  if (!out.length) {
    say('No word matches that swipe.');
    refresh();
    return;
  }
  insertWord(out[0].word, 'swipe', out.slice(1), prev);
  say(`Swiped \u201c${state.last.text}\u201d \u00b7 ${ms.toFixed(0)} ms \u00b7 delete removes it`);
  state.lastKey = 'swipe';
  changed();
}

function onSwipeProgress(points) {
  if (!engine) return;
  const out = engine.decodeSwipe(points, engine.context(prevOf(caret())), 1);
  if (out.length) drawBar([null, { label: styled(out[0].word), ghost: true }, null]);
}

function pick(item) {
  focusText();
  if (item.kind === 'alt') {
    // swap the swiped word for another candidate
    const L = state.last;
    if (!lastIsLive()) return;
    const text = matchCase(L.text, cased(item.word));
    const tail = ta.value.slice(L.start + L.text.length, L.caret);
    replace(L.start, L.caret, text + tail);
    memory.unsee(L.word, L.prev);
    L.alts = [{ word: L.word }, ...L.alts.filter((a) => a.word !== item.word)];
    L.word = item.word; L.text = text; L.caret = caret();
    state.autoSpaceAt = caret();
    learn(item.word, L.prev, null);
    say(`Changed to \u201c${text}\u201d.`);
  } else if (item.kind === 'prediction') {
    insertWord(item.word, 'pick', null, prevOf(caret()));
  } else {
    const w = wordBefore();
    if (!w) return;
    const prev = prevOf(w.start);
    let text, lower;
    if (item.kind === 'verbatim') {
      text = w.text; lower = norm(text);
      if (engine && !engine.inDictionary(lower)) {
        memory.keep(lower, prev === START ? null : text);
        say(`Learned \u201c${text}\u201d. Edit or forget it in Memory.`);
      }
    } else if (item.kind === 'shortcut') {
      text = item.label; lower = null;
    } else {
      lower = item.word;
      text = matchCase(w.text, cased(lower));
    }
    replace(w.start, w.end, text + ' ');
    state.last = { kind: 'pick', from: w.start, start: w.start, text, original: w.text, caret: caret(), prev, word: lower || '' };
    state.autoSpaceAt = caret();
    state.skip = null;
    if (lower) learn(lower, prev, item.kind === 'verbatim' ? text : null);
    if (item.kind === 'shortcut') state.last.kind = 'shortcut';
  }
  state.lastKey = 'pick';
  changed();
}

// ------------------------------------------------------------------ suggestion bar

function refresh() {
  if (!engine) return drawBar([]);
  const L = lastIsLive() ? state.last : null;
  const w = wordBefore();
  const midWord = w && /[\p{L}\p{N}]/u.test(ta.value.charAt(caret()));
  let slots;

  if (L && L.kind === 'swipe' && L.alts && L.alts.length) {
    const a = L.alts.slice(0, 3).map((s) => ({ label: matchCase(L.text, cased(s.word)), word: s.word, kind: 'alt' }));
    slots = [a[1], a[0], a[2]];
  } else if (w && !midWord && ta.selectionStart === ta.selectionEnd) {
    const lower = norm(w.text);
    const c = engine.context(prevOf(w.start));
    const special = isSpecial(w);
    const used = new Set([lower]);
    const rest = [];
    let left = null, mid = null;
    const shortcut = memory.shortcut(lower);
    const restored = state.skip && state.skip.start === w.start && state.skip.text === w.text;
    const d = special || restored || shortcut !== null ? { changed: false } : engine.decide(w.text, c, autocorrectMode());
    if (shortcut !== null) {
      mid = { label: matchCase(w.text, shortcut), kind: 'shortcut', primary: true };
      left = { label: `\u201c${w.text}\u201d`, kind: 'verbatim' };
    } else if (d.changed) {
      left = { label: `\u201c${w.text}\u201d`, kind: 'verbatim' };
      mid = { label: matchCase(w.text, cased(d.word)), word: d.word, kind: 'correction', primary: true };
      used.add(d.word);
    } else if (!engine.isKnown(lower) && !special) {
      left = { label: `\u201c${w.text}\u201d`, kind: 'verbatim' };
    }
    if (!special) {
      for (const s of engine.suggest(w.text, c, 6)) {
        if (used.has(s.word)) continue;
        used.add(s.word);
        rest.push({ label: matchCase(w.text, cased(s.word)), word: s.word, kind: s.kind });
      }
    }
    if (!mid) mid = rest.shift();
    if (!left) left = rest.shift();
    slots = [left, mid, rest.shift()];
  } else if (!w) {
    const p = engine.predict(engine.context(prevOf(caret())), 3).map((s) => ({ label: styled(s.word), word: s.word, kind: 'prediction' }));
    slots = [p[1], p[0], p[2]];
  } else slots = [];
  drawBar(slots);
}

let barItems = [];
function drawBar(slots) {
  barItems = [0, 1, 2].map((i) => slots[i] || null);
  barItems.forEach((item, i) => {
    const b = bar.children[i];
    b.textContent = item ? item.label : '';
    b.disabled = !item || !!item.ghost;
    b.className = item ? `${item.primary ? 'primary' : ''} ${item.ghost ? 'ghost' : ''}`.trim() : '';
  });
}

function buildBar() {
  for (let i = 0; i < 3; i++) {
    const b = document.createElement('button');
    b.type = 'button';
    b.id = `suggestion-${i}`;
    let timer = 0, held = false;
    b.addEventListener('pointerdown', (e) => {
      e.preventDefault();
      held = false;
      const item = barItems[i];
      if (item && item.word && !item.ghost) timer = setTimeout(() => { held = true; offerBlock(item.word); }, 520);
    });
    b.addEventListener('pointerup', () => {
      clearTimeout(timer);
      const item = barItems[i];
      if (!held && item && !item.ghost) pick(item);
    });
    b.addEventListener('pointerleave', () => clearTimeout(timer));
    b.addEventListener('pointercancel', () => clearTimeout(timer));
    b.addEventListener('mousedown', (e) => e.preventDefault());
    b.addEventListener('touchstart', (e) => e.preventDefault(), { passive: false });
    b.addEventListener('keydown', (e) => { if ((e.key === 'Enter' || e.key === ' ') && barItems[i]) { e.preventDefault(); pick(barItems[i]); } });
    bar.append(b);
  }
}

// ------------------------------------------------------------------ small dialog

function sheet(title, actions) {
  $('sheet-title').textContent = title;
  const box = $('sheet-actions');
  box.textContent = '';
  for (const [label, run, cls] of [...actions, ['Cancel', () => {}]]) {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = label;
    if (cls) b.className = cls;
    b.addEventListener('click', () => { $('sheet').hidden = true; run(); });
    box.append(b);
  }
  $('sheet').hidden = false;
}

function offerBlock(word) {
  const actions = [[`Never suggest \u201c${word}\u201d`, () => { memory.block(word); say(`\u201c${word}\u201d will not be suggested again. Undo it in Memory.`); refresh(); }]];
  if (engine && !engine.inDictionary(word)) actions.push([`Forget \u201c${word}\u201d`, () => { memory.forgetWord(word); refresh(); }, 'danger']);
  sheet(`\u201c${word}\u201d`, actions);
}

// ------------------------------------------------------------------ after every edit

let draftTimer = 0;
function changed() {
  updateShift();
  refresh();
  if (native) return;
  if (ta.selectionStart === ta.value.length) ta.scrollTop = ta.scrollHeight;
  clearTimeout(draftTimer);
  draftTimer = setTimeout(() => save(STORE.draft, ta.value), 400);
}

// ------------------------------------------------------------------ Memory view

function row(list, parts, actions) {
  const li = document.createElement('li');
  for (const p of parts) li.append(p);
  for (const [label, run] of actions) {
    const b = document.createElement('button');
    b.type = 'button';
    b.textContent = label;
    b.addEventListener('click', () => { run(); renderMemory(); });
    li.append(b);
  }
  list.append(li);
}
const span = (cls, text) => { const s = document.createElement('span'); s.className = cls; s.textContent = text; return s; };
function fill(list, rows, emptyText) {
  list.textContent = '';
  if (!rows.length) { const li = document.createElement('li'); li.append(span('empty', emptyText)); list.append(li); }
  return rows;
}
const times = (n) => `\u00d7${n}`;

function renderMemory() {
  const d = memory.d;
  const inDict = (w) => !engine || engine.inDictionary(w);
  const words = Object.entries(d.words);
  const learned = words.filter(([w]) => !inDict(w)).sort((a, b) => b[1].t - a[1].t);
  const usage = words.filter(([w]) => inDict(w)).sort((a, b) => b[1].c - a[1].c).slice(0, 40);
  const pairs = Object.entries(d.pairs).sort((a, b) => b[1].c - a[1].c || b[1].t - a[1].t).slice(0, 100);
  const blocked = Object.keys(d.blocked).sort();
  const shortcuts = Object.entries(d.shortcuts).sort();
  $('mem-summary').textContent = `${learned.length} learned \u00b7 ${Object.keys(d.pairs).length} pairs \u00b7 ${blocked.length} blocked \u00b7 ${shortcuts.length} shortcuts`;

  let list = $('mem-words');
  for (const [w, e] of fill(list, learned, 'Nothing yet. Type a word it does not know.')) {
    const box = span('what', '');
    const input = document.createElement('input');
    input.type = 'text';
    input.value = e.f || w;
    input.id = `mem-word-${w}`;
    input.setAttribute('aria-label', `Spelling of ${w}`);
    input.autocapitalize = 'off';
    input.spellcheck = false;
    input.readOnly = native; // a keyboard cannot type into itself; edit spellings in the web version
    input.addEventListener('change', () => {
      const form = input.value.trim();
      if (!form) return renderMemory();
      if (norm(form) === w) memory.setForm(w, form);
      else { memory.forgetWord(w); memory.keep(norm(form), form); }
      renderMemory();
    });
    box.append(input);
    row(list, [box, span('count', memory.knows(w) ? times(e.c) : 'seen once')], [['Forget', () => memory.forgetWord(w)]]);
  }

  list = $('mem-pairs');
  for (const [key, e] of fill(list, pairs, 'Nothing yet. Pairs appear as you write sentences.')) {
    const [a, b] = key.split(' ');
    const what = span('what', a);
    what.append(span('arrow', '\u2192'), b);
    row(list, [what, span('count', times(e.c))], [['Forget', () => memory.forgetPair(key)]]);
  }

  list = $('mem-usage');
  for (const [w, e] of fill(list, usage, 'Nothing yet.')) {
    row(list, [span('what', e.f || w), span('count', times(e.c))], [['Forget', () => memory.forgetWord(w)]]);
  }

  list = $('mem-blocked');
  for (const w of fill(list, blocked, 'No blocked words. Nothing is filtered out by default, swearing included.')) {
    row(list, [span('what', w)], [['Allow', () => memory.unblock(w)]]);
  }

  list = $('mem-shortcuts');
  for (const [k, v] of fill(list, shortcuts, 'No shortcuts.')) {
    const what = span('what', k);
    what.append(span('arrow', '\u2192'), v);
    row(list, [what], [['Remove', () => memory.removeShortcut(k)]]);
  }
}

function wireMemory() {
  const submit = (formId, run) => $(formId).addEventListener('submit', (e) => { e.preventDefault(); run(); renderMemory(); });
  submit('add-word-form', () => {
    const form = $('add-word').value.trim();
    if (!form || /\s/.test(form)) return;
    memory.keep(norm(form), form);
    $('add-word').value = '';
  });
  submit('add-block-form', () => {
    const w = norm($('add-block').value.trim());
    if (!w) return;
    memory.block(w);
    $('add-block').value = '';
  });
  submit('add-shortcut-form', () => {
    const k = norm($('add-shortcut-key').value.trim()), v = $('add-shortcut-text').value.trim();
    if (!k || !v || /\s/.test(k)) return;
    memory.setShortcut(k, v);
    $('add-shortcut-key').value = $('add-shortcut-text').value = '';
  });
  const status = (t) => { $('mem-status').textContent = t; };
  $('mem-copy').addEventListener('click', async () => {
    const json = JSON.stringify(memory.toJSON());
    try { await navigator.clipboard.writeText(json); status('Copied. Paste it somewhere safe, or into this box on another device.'); }
    catch { $('mem-import').value = json; $('mem-import').select(); status('Copying was blocked. The JSON is in the box: select it and copy.'); }
  });
  let armed = 0;
  $('mem-wipe').addEventListener('click', () => {
    if (Date.now() - armed < 4000) {
      memory.wipe(); armed = 0; $('mem-wipe').textContent = 'Erase all memory'; status('Memory erased.'); renderMemory();
    } else {
      armed = Date.now(); $('mem-wipe').textContent = 'Tap again to erase everything';
      setTimeout(() => { $('mem-wipe').textContent = 'Erase all memory'; }, 4000);
    }
  });
  $('mem-import-form').addEventListener('submit', (e) => {
    e.preventDefault();
    try {
      const data = JSON.parse($('mem-import').value);
      if (!data || typeof data !== 'object' || !data.words) throw new Error('not a memory file');
      memory.load(data);
      memory.onChange();
      $('mem-import').value = '';
      status('Memory loaded.');
      renderMemory();
    } catch { status('That is not a memory JSON. Copy one from "Copy memory as JSON" and paste all of it.'); }
  });
}

// ------------------------------------------------------------------ Options view

function applySettings() {
  const cw = COLOURWAYS[settings.colourway] || COLOURWAYS.stock;
  const vars = { '--kb-board': cw.board, '--kb-key': cw.key, '--kb-ink': cw.ink, '--kb-mod': cw.mod, '--kb-mod-ink': cw.modInk, '--kb-accent': settings.accent || cw.accent };
  for (const [k, v] of Object.entries(vars)) { if (v) app.style.setProperty(k, v); else app.style.removeProperty(k); }
  app.style.setProperty('--key-h', `${settings.keyHeight}px`);
  app.style.setProperty('--legend', LEGENDS[settings.legend] || LEGENDS.system);
  kb.configure({
    layout: settings.layout, numberRow: settings.numberRow, punctKeys: settings.punctKeys, popups: settings.popups, swipe: settings.swipe, trail: settings.trail,
    globe: native && !!traits.needsGlobe, enterLabel: (native && traits.returnKey) || 'return',
  });
}

function drawOptions() {
  for (const seg of document.querySelectorAll('.seg')) {
    const key = seg.id.slice(4);
    for (const b of seg.children) b.setAttribute('aria-checked', String(b.dataset.value === settings[key]));
  }
  for (const b of $('opt-colourway').children) b.setAttribute('aria-checked', String(b.dataset.value === settings.colourway));
  for (const sw of document.querySelectorAll('.switch')) sw.checked = !!settings[sw.id.slice(4)];
  $('opt-keyheight').value = settings.keyHeight;
  $('out-keyheight').textContent = `${settings.keyHeight} px`;
  const shown = settings.accent || (COLOURWAYS[settings.colourway] || {}).accent || '#2f4bff';
  $('opt-accent').value = shown;
  $('autocorrect-hint').textContent = AUTOCORRECT_HINTS[settings.autocorrect];
}

function setOption(key, value) {
  settings[key] = value;
  save(STORE.settings, settings);
  applySettings();
  drawOptions();
  updateShift();
  refresh();
}

function wireOptions() {
  for (const seg of document.querySelectorAll('.seg')) {
    const key = seg.id.slice(4);
    for (const pair of seg.dataset.options.split(',')) {
      const [value, label] = pair.split(':');
      const b = document.createElement('button');
      b.type = 'button';
      b.id = `${seg.id}-${value}`;
      b.setAttribute('role', 'radio');
      b.dataset.value = value;
      b.textContent = label;
      b.addEventListener('click', () => setOption(key, value));
      seg.append(b);
    }
  }
  for (const [id, cw] of Object.entries(COLOURWAYS)) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'swatch';
    b.id = `opt-colourway-${id}`;
    b.setAttribute('role', 'radio');
    b.dataset.value = id;
    b.style.setProperty('--sw-board', cw.board || '#cfd3da');
    b.style.setProperty('--sw-key', cw.key || '#ffffff');
    b.style.setProperty('--sw-mod', cw.mod || '#a9afba');
    b.style.setProperty('--sw-accent', cw.accent || '#2f4bff');
    b.style.setProperty('--sw-ink', cw.ink || '#14171c');
    b.append(document.createElement('i'), document.createElement('i'), document.createElement('i'), span('', cw.name));
    b.addEventListener('click', () => { settings.accent = ''; setOption('colourway', id); });
    $('opt-colourway').append(b);
  }
  for (const sw of document.querySelectorAll('.switch')) sw.addEventListener('change', () => setOption(sw.id.slice(4), sw.checked));
  $('opt-keyheight').addEventListener('input', (e) => setOption('keyHeight', +e.target.value));
  $('opt-accent').addEventListener('input', (e) => setOption('accent', e.target.value));
  $('opt-accent-reset').addEventListener('click', () => setOption('accent', ''));
}

// ------------------------------------------------------------------ views

function showView(view) {
  state.view = view;
  app.dataset.view = view;
  for (const tab of document.querySelectorAll('.tabs button')) tab.setAttribute('aria-selected', String(tab.dataset.view === view));
  for (const v of ['write', 'memory', 'options']) $(`view-${v}`).hidden = v !== view;
  if (view === 'memory') renderMemory();
  if (view === 'options') drawOptions();
  requestAnimationFrame(() => kb.measure());
}

// ------------------------------------------------------------------ start

async function start(hot = {}) {
  settings = { ...DEFAULTS, ...(load(STORE.settings) || {}), ...(hot.settings || {}) };
  memory = new Memory(hot.memory || load(STORE.memory) || SEED_MEMORY);
  if (!native) {
    ta.value = typeof hot.draft === 'string' ? hot.draft : load(STORE.draft) || '';
    ta.selectionStart = ta.selectionEnd = ta.value.length;
  }

  let memTimer = 0;
  memory.onChange = () => {
    if (engine) engine.syncMemory();
    clearTimeout(memTimer);
    memTimer = setTimeout(() => save(STORE.memory, memory.toJSON()), 300);
  };

  buildBar();
  kb = new Keyboard($('kb'), {
    char: onChar, space: onSpace, enter: onEnter, backspace: onBackspace, backspaceWord: onBackspaceWord,
    shift: onShift, swipe: onSwipe, swipeProgress: onSwipeProgress, caret: onCaret,
    globe: () => post({ type: 'globe' }),
    layout: (centers) => { if (engine) engine.setLayout(centers); },
  });
  wireOptions();
  wireMemory();
  applySettings();
  for (const tab of document.querySelectorAll('.tabs button')) tab.addEventListener('click', () => showView(tab.dataset.view));
  $('tape-undo').addEventListener('click', () => { const u = state.undo; state.undo = null; $('tape-undo').hidden = true; if (u) { u(); changed(); } });
  $('sheet').addEventListener('click', (e) => { if (e.target === $('sheet')) $('sheet').hidden = true; });

  // a hardware keyboard, a paste or a tap in the text all move the goalposts
  ta.addEventListener('input', () => { state.last = null; state.autoSpaceAt = -1; changed(); });
  document.addEventListener('selectionchange', () => { if (document.activeElement === ta) { updateShift(); refresh(); } });

  showView(['write', 'memory', 'options'].includes(hot.view) ? hot.view : 'write');
  updateShift();
  if (native) startHost();
  window.claude?.hot?.snapshot?.(() => ({ settings, memory: memory.toJSON(), draft: ta.value, view: state.view }));

  try {
    const res = await fetch('data/en.json');
    if (!res.ok) throw new Error(String(res.status));
    const records = await res.json();
    engine = new Engine(records, memory);
    engine.setLayout(kb.centers);
    say(native ? '' : `${engine.n.toLocaleString('en')} words loaded. What the keyboard does to your text shows up here.`);
    refresh();
    if (state.view === 'memory') renderMemory();
  } catch (err) {
    say('The dictionary did not load, so there are no suggestions. Reload the page to try again.');
    console.error(err);
  }
}

// ------------------------------------------------------------------ inside the iOS keyboard extension

function startHost() {
  document.documentElement.classList.add('ios-host');
  $('tab-write').textContent = 'Keys';
  $('tape-menu').hidden = false;
  $('tape-menu').addEventListener('click', () => showView('options'));

  window.bluntHost = {
    // Swift calls this whenever the host app's text, caret or field type changes.
    sync(p) {
      const result = ta.sync(p);
      if (p.traits && JSON.stringify(p.traits) !== JSON.stringify(traits)) {
        const wasNumber = traits.kind === 'number';
        traits = p.traits;
        applySettings();
        if (traits.kind === 'number' && !wasNumber) kb.setLayer('numbers');
      }
      if (result === 'stale') return;
      if (typeof result === 'number') {
        // the host showed more of the text than we had: saved positions move along with it
        if (state.last) { state.last.from += result; state.last.start += result; state.last.caret += result; }
        if (state.skip) state.skip.start += result;
        if (state.autoSpaceAt >= 0) state.autoSpaceAt += result;
        if (state.shiftQuietAt >= 0) state.shiftQuietAt += result;
      } else if (result === 'external') {
        state.last = null;
        state.skip = null;
        state.autoSpaceAt = -1;
      }
      updateShift();
      refresh();
    },
  };

  // The extension's view is as tall as the page says it is.
  let lastHeight = 0;
  const report = () => {
    const h = Math.ceil(app.getBoundingClientRect().height);
    if (h && h !== lastHeight) { lastHeight = h; post({ type: 'height', value: h }); }
  };
  new ResizeObserver(report).observe(app);
  report();
  post({ type: 'ready' });
}

if (window.claude?.hot?.ready) window.claude.hot.ready((data) => start(data || {}));
else start(window.claude?.hot?.data ?? {});
