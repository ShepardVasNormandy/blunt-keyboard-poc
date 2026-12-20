// Engine tests and a synthetic swipe benchmark.   node tools/eval.mjs [--quick]
//
// The swipe benchmark draws machine-made gestures: aim at each key with some error, cut the
// corners, add jitter. It measures the decoder against that model of a finger, not against real
// people, so read the numbers as "the decoder is not broken", not as field accuracy.
import fs from 'node:fs';
import { Engine, START, TUNING } from '../site/js/engine.js';
import { Memory } from '../site/js/memory.js';
import { idealCenters } from '../site/js/layouts.js';

const records = JSON.parse(fs.readFileSync(new URL('../site/data/en.json', import.meta.url), 'utf8'));
let failures = 0;
const check = (name, got, want) => {
  const ok = got === want;
  if (!ok) failures++;
  console.log(`${ok ? '  ok ' : 'FAIL '} ${name}${ok ? '' : `  (got ${JSON.stringify(got)}, want ${JSON.stringify(want)})`}`);
};

function fresh(layout = 'qwerty') {
  const memory = new Memory();
  const engine = new Engine(records, memory);
  memory.onChange = () => engine.syncMemory();
  engine.setLayout(idealCenters(layout));
  return { engine, memory };
}

// ------------------------------------------------------------ autocorrect decisions
{
  console.log('\nAutocorrect, careful mode');
  const { engine, memory } = fresh();
  const none = engine.context(null);
  const fix = (typed, prev = null, mode = 'careful') => engine.decide(typed, prev ? engine.context(prev) : none, mode).word;
  // fixes it should make
  for (const [typed, want] of [
    ['teh', 'the'], ['thier', 'their'], ['recieve', 'receive'], ['definately', 'definitely'], ['tomorow', 'tomorrow'],
    ['dont', "don't"], ['im', "i'm"], ['cant', "can't"], ['thats', "that's"], ['wirld', 'world'], ['becuase', 'because'],
    ['helllo', 'hello'], ['wich', 'which'], ['freind', 'friend'], ['fuckign', 'fucking'], ['bullshti', 'bullshit'],
  ]) check(`${typed} -> ${want}`, fix(typed), want);
  // things it must leave alone
  for (const typed of [
    'fuck', 'shit', 'fucking', 'bollocks', 'wanker', 'motherfucker', 'lol', 'gonna', 'wanna', 'tbh', 'ur', 'u', 'ok', 'omg',
    'ty', 'np', 'ofc', 'hbu', 'xkcd', 'iOS', 'PoC', 'McDonald', 'h264', 'well', 'were', 'its', 'ill', 'hell', 'form', 'grey', 'colour',
    'zzyzx', 'qwfp', 'omw', 'wyd', 'ikr', 'rly', 'fml', 'gtg', 'thx', 'pls', 'plz', 'idk', 'smh', 'imo', 'ngl', 'af', 'rn', 'bc', 'k', 'kk',
    'hmm', 'ugh', 'meh', 'nah', 'yep', 'yup', 'yeah', 'haha', 'hahaha', 'lmao', 'wtf', 'stfu', 'ffs', 'bro', 'sis', 'fam', 'sus', 'yolo', 'btw', 'fyi',
  ]) check(`${typed} stays`, fix(typed), typed);

  console.log('\nAutocorrect, other modes and memory');
  check('off mode leaves teh', fix('teh', null, 'off'), 'teh');
  check('assertive fixes thr', fix('thr', null, 'assertive'), 'the');
  check('careful fixes an obvious 3-letter slip', fix('thr'), 'the');
  memory.keep('teh');
  check('kept word is never corrected', fix('teh'), 'teh');
  memory.forgetWord('teh');
  check('forgetting it brings the fix back', fix('teh'), 'the');
  memory.seen('enzoo', 'hi'); memory.seen('enzoo', 'hi');
  check('a word used twice is learned', engine.isKnown('enzoo'), true);
  check('learned word completes', engine.suggest('enz', none).some((s) => s.word === 'enzoo'), true);
  memory.block('the');
  check('blocked word is not suggested', engine.suggest('th', none).some((s) => s.word === 'the'), false);
  check('blocked word is not a correction', fix('teh') === 'the', false);
  memory.unblock('the');

  console.log('\nCasing');
  for (const [w, want] of [['paris', 'Paris'], ['i', 'I'], ["i'm", "I'm"], ['iphone', 'iPhone'], ['monday', 'Monday'], ["paris's", "Paris's"],
    ['the', 'the'], ['will', 'will'], ['mark', 'mark'], ['ok', 'ok'], ['sam', 'sam'], ['grey', 'grey'], ['may', 'may'], ['us', 'us'], ['it', 'it']])
    check(`${w} -> ${want}`, engine.casedForm(w), want);
  memory.keep('enzo', 'Enzo');
  check('own casing wins', engine.casedForm('enzo'), 'Enzo');

  console.log('\nPrediction');
  const show = (prev) => engine.predict(engine.context(prev), 5).map((s) => s.word).join(' ');
  for (const prev of [START, 'i', "i'm", 'thank', 'fuck', 'what', 'going', 'see']) console.log(`     ${prev} -> ${show(prev)}`);
  check('thank -> you', engine.predict(engine.context('thank'), 1)[0].word, 'you');
  memory.seen('kindly', 'thank'); memory.seen('kindly', 'thank'); memory.seen('kindly', 'thank');
  check('own pairs join the predictions', engine.predict(engine.context('thank'), 3).some((s) => s.word === 'kindly'), true);

  console.log('\nCompletion');
  for (const typed of ['tomor', 'beca', 'fuc', 'bulls', 'defin', 'tomro']) console.log(`     ${typed} -> ${engine.suggest(typed, none, 4).map((s) => `${s.word}${s.kind === 'exact' ? '*' : ''}`).join(' ')}`);
}

// ------------------------------------------------------------ swipe
function rng(seed) { // mulberry32
  return () => {
    seed |= 0; seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
function gauss(r) { return Math.sqrt(-2 * Math.log(1 - r())) * Math.cos(2 * Math.PI * r()); }

// A machine-made swipe for a word: noisy aim points, dense polyline, smoothed twice, jittered.
export function synthSwipe(word, centers, r, aim = 0.28) {
  const pts = [];
  let last = '';
  for (const ch of word.replace(/[^a-z]/g, '')) {
    if (ch === last) continue;
    const [x, y] = centers.get(ch);
    pts.push([x + gauss(r) * aim, y + gauss(r) * aim]);
    last = ch;
  }
  if (pts.length < 2) return null;
  let dense = [];
  for (let i = 1; i < pts.length; i++) {
    const [ax, ay] = pts[i - 1], [bx, by] = pts[i];
    const steps = Math.max(1, Math.round(Math.hypot(bx - ax, by - ay) / 0.08));
    for (let s = 0; s < steps; s++) dense.push([ax + (bx - ax) * s / steps, ay + (by - ay) * s / steps]);
  }
  dense.push(pts[pts.length - 1]);
  for (let pass = 0; pass < 2; pass++) {
    const h = 4;
    dense = dense.map((_, i) => {
      let sx = 0, sy = 0, n = 0;
      for (let k = Math.max(0, i - h); k <= Math.min(dense.length - 1, i + h); k++) { sx += dense[k][0]; sy += dense[k][1]; n++; }
      return [sx / n, sy / n];
    });
  }
  return dense.map(([x, y]) => [x + gauss(r) * 0.02, y + gauss(r) * 0.02]);
}

if (process.argv.includes('--sweep')) {
  const { engine } = fresh('qwerty');
  const centers = idealCenters('qwerty');
  const ids = [];
  { const r = rng(7); const cum = []; let tot = 0; for (let i = 0; i < engine.n; i++) { tot += engine.letters[i].length >= 2 ? engine.puni[i] : 0; cum.push(tot); }
    for (let k = 0; k < 1500; k++) { const x = r() * tot; let lo = 0, hi = engine.n - 1; while (lo < hi) { const mid = (lo + hi) >> 1; if (cum[mid] < x) lo = mid + 1; else hi = mid; } ids.push(lo); } }
  for (const shape of [5, 9, 14, 20, 30]) for (const ends of [0, 1.2, 3]) for (const lm of [0.6, 1.0, 1.4]) {
    Object.assign(TUNING, { shape, ends, lm });
    const res = [];
    for (const aim of [0.25, 0.4]) {
      const r = rng(99); let top1 = 0, n = 0;
      for (const id of ids) { const path = synthSwipe(engine.words[id], centers, r, aim); if (!path) continue; n++; const out = engine.decodeSwipe(path, engine.context(null), 1); if (out[0] && out[0].word === engine.words[id]) top1++; }
      res.push((100 * top1 / n).toFixed(1));
    }
    console.log(`shape ${shape} ends ${ends} lm ${lm}: ${res.join(' / ')}`);
  }
  process.exit(0);
}

{
  const quick = process.argv.includes('--quick');
  const trials = quick ? 400 : 2000;
  for (const layout of quick ? ['qwerty'] : ['qwerty', 'azerty']) {
    const { engine } = fresh(layout);
    const centers = idealCenters(layout);
    // draw words the way text does: by frequency
    const cum = new Float64Array(engine.n);
    let total = 0;
    for (let i = 0; i < engine.n; i++) { total += engine.letters[i].length >= 2 ? engine.puni[i] : 0; cum[i] = total; }
    const pick = (r) => {
      const x = r() * total;
      let lo = 0, hi = engine.n - 1;
      while (lo < hi) { const mid = (lo + hi) >> 1; if (cum[mid] < x) lo = mid + 1; else hi = mid; }
      return lo;
    };
    console.log(`\nSynthetic swipes, ${layout}, ${trials} words drawn by frequency, no context`);
    for (const aim of [0.2, 0.3, 0.4]) {
      const r = rng(42);
      let top1 = 0, top3 = 0, n = 0, ms = 0;
      const misses = [];
      for (let k = 0; k < trials; k++) {
        const id = pick(r);
        const word = engine.words[id];
        const path = synthSwipe(word, centers, r, aim);
        if (!path) continue;
        const t0 = performance.now();
        const out = engine.decodeSwipe(path, engine.context(null), 3);
        ms += performance.now() - t0;
        n++;
        const same = (w) => w.replace(/[^a-z]/g, '') === word.replace(/[^a-z]/g, '') || w === word;
        if (out[0] && out[0].word === word) top1++;
        else if (misses.length < 10) misses.push(`${word}>${out[0] ? out[0].word : '-'}`);
        if (out.some((o) => o.word === word)) top3++;
      }
      console.log(`     aim error ${aim} key widths: top-1 ${(100 * top1 / n).toFixed(1)}%  top-3 ${(100 * top3 / n).toFixed(1)}%  ${(ms / n).toFixed(2)} ms/swipe   misses: ${misses.join(' ')}`);
    }
  }
}

console.log(failures ? `\n${failures} check(s) failed` : '\nAll checks passed');
process.exit(failures ? 1 : 0);
