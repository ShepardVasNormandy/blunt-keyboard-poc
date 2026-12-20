// Builds site/data/en.json, the English language pack.
//
//   node tools/build-data.mjs <sources-dir> <node_modules-dir>
//
// Sources (not committed, see README):
//   wf_en.tsv        word<TAB>zipf     wordfreq top list (conversational + written English)
//   bigrams_en.txt   "w1 w2 count"     SymSpell bigram list (Google Books)
//   movie_lines.txt  Cornell Movie-Dialogs corpus, for conversational bigrams and contractions
//   dictionary-en + nspell (npm)       Hunspell en, used to tell words from typos and to get casing
//
// Output: one JSON array, one record per line.
//   line 0:  {meta}
//   line n:  ["word", zipf*100, casedFormOr0, [nextId, q, nextId, q, ...]]
//            q = round(-ln P(next | word) * 10)
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const [srcDir, modDir] = process.argv.slice(2);
if (!srcDir || !modDir) {
  console.error('usage: node tools/build-data.mjs <sources-dir> <node_modules-dir>');
  process.exit(1);
}
const require = createRequire(path.resolve(modDir, 'x.js'));
const nspell = require('nspell');
const aff = fs.readFileSync(path.join(modDir, 'dictionary-en/index.aff'));
const dic = fs.readFileSync(path.join(modDir, 'dictionary-en/index.dic'));
const us = nspell(aff, dic);
const gb = nspell(
  fs.readFileSync(path.join(modDir, 'dictionary-en-gb/index.aff')),
  fs.readFileSync(path.join(modDir, 'dictionary-en-gb/index.dic')),
);
const spell = { correct: (w) => us.correct(w) || gb.correct(w) }; // accept both spellings: colour and color

const TOKEN = /^[a-z]+(?:'[a-z]+)?$/;
const ONE_LETTER = new Set(['a', 'i', 'u', 'k']);
const TWO_LETTER_OK = new Set(['ur', 'ya', 'yo', 'eh', 'uh', 'um', 'hm', 'mm', 'tv', 'vs', 'ok', 'pm', 'uk', 'eu', 'dj', 'pc', 'ai', 'hr', 'id', 'ha', 'oh', 'ah']);

const SHORT_CASED_OK = new Set(('I TV UK USA EU UN BBC NFL NBA NHL PC DNA CEO CFO FBI CIA CNN DVD CD DJ HIV iOS PhD NYC GPS USB IBM BMW GIF URL ATM PDF VIP HBO MIT CPU GPU API BBQ SUV MRI MBA UFO LCD CSS PHP SQL FAQ AWS ICU AI Mr Dr ' +
  'Joe Ben Jim Kim Dan Tim Ann Ian Amy Leo Ron Roy Jon Ali Lou Eva Liz Zoe Eli Jan Feb Nov Oct Aug Sep Rio').split(' '));

// Chat shorthand that must never be "fixed" into a dictionary word (thx -> tux, hbu -> hub).
const SLANG = ('thx hbu sus omw wyd ikr rly fml gtg pls plz idk smh imo imho ngl af rn bc kk ty np ofc wtf stfu ffs lmao lmfao rofl tho cuz coz gg irl nvm jk ily tbf tbh ' +
  'afaik iirc ftw fwiw yolo bff omfg omg bruh bro sis fam lil nope yep yup yea yeah nah meh ugh hmm huh wow ooh aww haha hahaha hehe xoxo lol brb btw fyi asap diy ' +
  'gonna wanna gotta kinda sorta dunno lemme gimme tryna finna ya yo pic pics vid dm dms app apps wifi emoji selfie').split(' ');

// ---- 1. frequency list ----
const freq = new Map();
for (const line of fs.readFileSync(path.join(srcDir, 'wf_en.tsv'), 'utf8').split('\n')) {
  const [w, z] = line.split('\t');
  if (w && TOKEN.test(w)) freq.set(w, +z);
}
const slang = new Set(SLANG);
for (const w of slang) freq.set(w, Math.max(freq.get(w) || 0, 3.2));

// ---- 2. casing from Hunspell: forms that only exist with capitals ----
const cased = new Map();
for (const line of dic.toString('utf8').split('\n').slice(1)) {
  const form = line.split('/')[0].trim();
  if (!form || form === form.toLowerCase() || !/^[A-Za-z']+$/.test(form)) continue;
  const lower = form.toLowerCase();
  if (!freq.has(lower) || cased.has(lower)) continue;
  if (spell.correct(lower) || slang.has(lower)) continue; // also a normal lowercase word: leave the choice to the writer
  // Short forms are where automatic capitals go wrong (de -> DE, na -> Na, sam -> SAM): keep a known few.
  if (form.length <= 3 && !SHORT_CASED_OK.has(form)) continue;
  cased.set(lower, form);
}
cased.set('dec', 'Dec');
for (const [k, v] of [['i', 'I'], ["i'm", "I'm"], ["i'll", "I'll"], ["i've", "I've"], ["i'd", "I'd"]]) cased.set(k, v);

// ---- 3. choose the vocabulary ----
const valid = new Set(); // real lowercase words
for (const w of freq.keys()) if (spell.correct(w)) valid.add(w);

const LETTERS = "abcdefghijklmnopqrstuvwxyz'";
function hasMuchCommonerNeighbour(w, z) {
  const check = (c) => c !== w && valid.has(c) && freq.get(c) >= z + 1.3;
  for (let i = 0; i <= w.length; i++) {
    const a = w.slice(0, i), b = w.slice(i);
    if (b && check(a + b.slice(1))) return true;                        // extra letter
    if (b.length > 1 && check(a + b[1] + b[0] + b.slice(2))) return true; // swapped letters
    for (const c of LETTERS) {
      if (b && check(a + c + b.slice(1))) return true;                  // wrong letter
      if (check(a + c + b)) return true;                                // missing letter
    }
  }
  return false;
}

// dont, thats, youre: the apostrophe form is the word; the bare form is a typo the keyboard should fix
function isBareContraction(w, z) {
  for (let i = 1; i < w.length; i++) {
    const c = w.slice(0, i) + "'" + w.slice(i);
    if (freq.has(c) && freq.get(c) > z) return true;
  }
  return false;
}

const vocab = [];
let droppedTypos = 0;
for (const [w, z] of freq) {
  const real = valid.has(w), proper = cased.has(w);
  if (slang.has(w)) { vocab.push(w); continue; }
  if (w.length === 1) { if (ONE_LETTER.has(w)) vocab.push(w); continue; }
  if (w.length === 2 && !(real || proper || TWO_LETTER_OK.has(w))) continue;
  if (w.includes("'")) { if (z >= 3.0) vocab.push(w); continue; }
  if (real || proper) { vocab.push(w); continue; }
  if (isBareContraction(w, z)) { droppedTypos++; continue; }
  // slang, names, abbreviations, and misspellings that are common online
  if (z < 3.0) continue;
  if (z < 3.7 && hasMuchCommonerNeighbour(w, z)) { droppedTypos++; continue; }
  vocab.push(w);
}
vocab.sort((a, b) => freq.get(b) - freq.get(a));
const id = new Map(vocab.map((w, i) => [w, i]));
console.log(`vocab ${vocab.length} words, ${cased.size} cased forms, dropped ${droppedTypos} likely misspellings`);

// ---- 4. bigrams ----
// books: broad coverage, no contractions
const books = new Map(); // w1 -> Map(w2 -> count)
for (const line of fs.readFileSync(path.join(srcDir, 'bigrams_en.txt'), 'utf8').split('\n')) {
  const [a, b, c] = line.split(' ');
  if (!id.has(a) || !id.has(b)) continue;
  if (!books.has(a)) books.set(a, new Map());
  books.get(a).set(b, +c);
}
// film dialogue: conversational, has contractions and swearing
const talk = new Map();
const talkTotal = new Map();
const START = '<s>';
const bump = (m, a, b) => {
  if (!m.has(a)) m.set(a, new Map());
  const mm = m.get(a);
  mm.set(b, (mm.get(b) || 0) + 1);
};
for (const line of fs.readFileSync(path.join(srcDir, 'movie_lines.txt'), 'latin1').split('\n')) {
  const text = line.slice(line.lastIndexOf('+++$+++') + 8).toLowerCase().replace(/[\u2019`]/g, "'");
  for (const sentence of text.split(/[.!?;:\-"()]+/)) {
    const toks = sentence.match(/[a-z]+(?:'[a-z]+)?/g);
    if (!toks) continue;
    let prev = START;
    for (const t of toks) {
      talkTotal.set(prev, (talkTotal.get(prev) || 0) + 1);
      if (id.has(t)) bump(talk, prev, t);
      prev = id.has(t) ? t : null;
      if (prev === null) prev = '<unk>';
    }
  }
}

const TOP = 18, MIN_P = 0.0015, W_TALK = 0.65;
function followers(w) {
  const out = new Map();
  const b = books.get(w), t = talk.get(w);
  const tTotal = talkTotal.get(w) || 0;
  const useTalk = t && tTotal >= 20;
  let bTotal = 0;
  if (b) for (const c of b.values()) bTotal += c;
  const wt = useTalk ? (b ? W_TALK : 1) : 0;
  const wb = b ? 1 - wt : 0;
  // Google Books totals only cover the listed pairs, so damp them: the list is the head of the distribution
  if (b) for (const [n, c] of b) out.set(n, (out.get(n) || 0) + wb * 0.6 * c / bTotal);
  if (useTalk) for (const [n, c] of t) if (c >= 2) out.set(n, (out.get(n) || 0) + wt * c / tTotal);
  return [...out].filter(([, p]) => p >= MIN_P).sort((x, y) => y[1] - x[1]).slice(0, TOP);
}

let pairs = 0;
const lines = [];
const starters = followers(START).slice(0, 40).flatMap(([n, p]) => [id.get(n), Math.round(-Math.log(p) * 10)]);
lines.push(JSON.stringify({
  lang: 'en', version: 1, words: vocab.length, starters,
  sources: 'wordfreq (CC BY-SA 4.0), SymSpell bigrams (MIT), Cornell Movie-Dialogs Corpus, Hunspell en via dictionary-en',
}));
for (const w of vocab) {
  const f = followers(w).flatMap(([n, p]) => [id.get(n), Math.round(-Math.log(p) * 10)]);
  pairs += f.length / 2;
  lines.push(JSON.stringify([w, Math.round(freq.get(w) * 100), cased.get(w) || 0, f]));
}
const outFile = path.resolve('site/data/en.json');
fs.writeFileSync(outFile, '[\n' + lines.join(',\n') + '\n]\n');
console.log(`${pairs} bigrams, ${(fs.statSync(outFile).size / 1e6).toFixed(2)} MB -> ${outFile}`);

const show = (w) => console.log(`  ${w} -> ${followers(w).slice(0, 8).map(([n]) => n).join(' ')}`);
[START, 'i', "i'm", "don't", 'fuck', 'thank', 'going', 'what', 'the', 'see'].forEach(show);
for (const w of ['grey', 'colour', 'sam', 'de', 'ok', 'thats', 'cant', 'ill', 'its', "it's", 'teh', 'thier', 'dont', 'im', 'lol', 'gonna', 'ur', 'recieve', 'definately', 'alot', 'wich', 'paris', 'iphone', 'motherfucker', 'bollocks', 'tbh'])
  console.log(`  ${w}: ${id.has(w) ? 'in vocab' + (cased.get(w) ? ' as ' + cased.get(w) : '') : 'not in vocab'}`);
