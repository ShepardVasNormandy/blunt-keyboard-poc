// Runs the JavaScript engine and writes what the Swift port has to reproduce.   node tools/golden.mjs
//
// Memory is a list of steps both sides replay. Scores are rounded to 5 decimals, swipe points to 3,
// and the engine is given the rounded points. "constructor" and the like are left out: the JavaScript
// engine finds them on Object.prototype.
import fs from 'node:fs';
import { Engine, START } from '../site/js/engine.js';
import { Memory } from '../site/js/memory.js';
import { idealCenters } from '../site/js/layouts.js';

const records = JSON.parse(fs.readFileSync(new URL('../site/data/en.json', import.meta.url), 'utf8'));
const out = new URL('../ios/BluntCore/Tests/BluntCoreTests/Fixtures/golden.json', import.meta.url);

const STEPS = [
  ['keep', 'enzo', 'Enzo'], ['keep', 'brb'], ['seen', 'zorblax', 'ok'], ['seen', 'zorblax', 'ok'], ['seen', 'zorblax', 'the'],
  ['seen', 'enzoo', 'hi'], ['seen', 'once', null], ['seen', 'quizling', 'my'],
  ['seen', 'kindly', 'thank'], ['seen', 'kindly', 'thank'], ['seen', 'kindly', 'thank'], ['seen', 'heavens', 'thank'],
  ['seen', 'paris', 'in', 'paris'], ['keep', 'paris', 'paris'], ['seen', 'world', 'hello'], ['seen', 'world', 'hello'], ['seen', 'kitty', 'hello'],
  ['block', 'tomorrow'], ['block', 'which'], ['block', 'hello'], ['unblock', 'hello'], ['seen', 'gone', 'the'], ['unsee', 'gone', 'the'],
  ['seen', 'teh', 'the'], ['seen', 'teh', 'the'], ['forget', 'teh'],
];

function build(steps, layout) {
  const memory = new Memory();
  const engine = new Engine(records, memory);
  memory.onChange = () => engine.syncMemory();
  engine.setLayout(idealCenters(layout));
  for (const [op, word, arg, form] of steps) {
    if (op === 'keep') memory.keep(word, arg);
    if (op === 'seen') memory.seen(word, arg, form);
    if (op === 'unsee') memory.unsee(word, arg);
    if (op === 'block') memory.block(word);
    if (op === 'unblock') memory.unblock(word);
    if (op === 'forget') memory.forgetWord(word);
  }
  return engine;
}

function rng(seed) { // mulberry32
  return () => {
    seed |= 0; seed = (seed + 0x6d2b79f5) | 0;
    let t = Math.imul(seed ^ (seed >>> 15), 1 | seed);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
const r = rng(2026);
const gauss = () => Math.sqrt(-2 * Math.log(1 - r())) * Math.cos(2 * Math.PI * r());
const pick = (list) => list[Math.floor(r() * list.length)];
const round = (x, d) => Math.round(x * 10 ** d) / 10 ** d;

const plain = build([], 'qwerty');
const cumulative = [];
plain.puni.reduce((sum, p, i) => (cumulative[i] = sum + p ** 0.6), 0); // frequent words more often, but not only them
const anyWord = () => {
  const x = r() * cumulative[cumulative.length - 1];
  let lo = 0, hi = cumulative.length - 1;
  while (lo < hi) { const mid = (lo + hi) >> 1; if (cumulative[mid] < x) lo = mid + 1; else hi = mid; }
  return plain.words[lo];
};
const anyPrevious = () => {
  const x = r();
  if (x < 0.25) return null;
  if (x < 0.4) return START;
  return x < 0.5 ? pick(['thank', 'ok', 'hello', 'hi', 'my', 'zorblax', 'nosuchword']) : anyWord();
};

function slip(word, engine) {
  const i = Math.floor(r() * word.length), a = word.slice(0, i), b = word.slice(i);
  const near = [...engine.centers.keys()].filter((ch) => engine._near(b.charCodeAt(0), ch.charCodeAt(0)));
  switch (Math.floor(r() * 7)) {
    case 0: return a + b.slice(1);
    case 1: return a + b[0] + b;
    case 2: return b.length > 1 ? a + b[1] + b[0] + b.slice(2) : word;
    case 3: return near.length ? a + pick(near) + b.slice(1) : word;
    case 4: return a + pick([...'aeiou']) + b.slice(1);
    case 5: return word.replace(/'/g, '');
    default: return word.slice(0, Math.max(1, i));
  }
}

const HAND = ('teh thier recieve definately tomorow dont im cant thats wirld becuase helllo wich freind fuckign bullshti thr fuck lol ur u ok ty np xkcd iOS PoC McDonald h264 ' +
  'well its ill zzyzx qwfp k kk enz zorb zorblx paris quizlin Teh TEH TOMOROW caf\u00e9 don\u2019t dogs\' l\'homme enzoo brb').split(' ');

function swipe(word, centers, aim) {
  const pts = [];
  let last = '';
  for (const ch of word.replace(/[^a-z]/g, '')) {
    if (ch === last) continue;
    const [x, y] = centers.get(ch);
    pts.push([x + gauss() * aim, y + gauss() * aim]);
    last = ch;
  }
  if (pts.length < 2) return null;
  const dense = [];
  for (let i = 1; i < pts.length; i++) {
    const [ax, ay] = pts[i - 1], [bx, by] = pts[i];
    const steps = Math.max(1, Math.round(Math.hypot(bx - ax, by - ay) / 0.2));
    for (let s = 0; s < steps; s++) dense.push([ax + (bx - ax) * s / steps, ay + (by - ay) * s / steps]);
  }
  dense.push(pts[pts.length - 1]);
  return dense.map((_, i) => {
    const part = dense.slice(Math.max(0, i - 2), i + 3);
    return [0, 1].map((k) => round(part.reduce((s, p) => s + p[k], 0) / part.length + gauss() * 0.02, 3));
  });
}

const runs = [];
for (const layout of ['qwerty', 'azerty']) {
  for (const taught of [false, true]) {
    const engine = build(taught ? STEPS : [], layout);
    const run = { layout, steps: taught ? STEPS : [], decide: [], suggest: [], predict: [], cased: [], swipe: [] };
    const list = (items, value) => items.flatMap((s) => [s.word, round(value ? value(s) : s.score, 5)]);

    const typed = [...HAND, ...Array.from({ length: 160 }, () => slip(anyWord(), engine))];
    for (const t of typed) {
      const previous = anyPrevious();
      const c = engine.context(previous);
      const verdicts = ['off', 'careful', 'assertive'].map((mode) => engine.decide(t, c, mode));
      run.decide.push([t, previous, ...verdicts.flatMap((d) => [d.word, d.changed, d.why])]);
      run.suggest.push([t, previous, engine.suggest(t, c, 6).flatMap((s) => [s.word, s.kind, round(s.score, 5), round(s.cost, 4)])]);
    }
    for (const previous of [null, START, 'thank', 'ok', 'hello', 'in', 'nosuchword', ...Array.from({ length: 40 }, anyWord)]) {
      run.predict.push([previous, list(engine.predict(engine.context(previous), 6))]);
    }
    const names = [...engine.cased.keys()];
    for (const w of ['paris', 'i', "i'm", 'iphone', "paris's", 'the', 'enzo', "enzo's", ...Array.from({ length: 40 }, () => pick(names)), ...Array.from({ length: 20 }, anyWord)]) {
      run.cased.push([w, engine.casedForm(w)]);
    }
    const centers = idealCenters(layout);
    const swiped = ['hello', 'tomorrow', 'zorblax', 'enzo', 'world', 'which', ...Array.from({ length: 64 }, anyWord)];
    for (const w of swiped) {
      const points = swipe(w, centers, pick([0.2, 0.3, 0.4]));
      if (!points) continue;
      const previous = r() < 0.5 ? null : anyPrevious();
      run.swipe.push([w, previous, points.flat(), list(engine.decodeSwipe(points, engine.context(previous), 6))]);
    }
    runs.push(run);
  }
}
const json = '{"runs":[\n' + runs.map((run) => '{' + Object.entries(run).map(([k, v]) =>
  `${JSON.stringify(k)}:${Array.isArray(v) ? '[\n' + v.map((x) => JSON.stringify(x)).join(',\n') + '\n]' : JSON.stringify(v)}`).join(',\n') + '}').join(',\n') + ']}\n';
fs.writeFileSync(out, json);
for (const key of ['decide', 'suggest', 'predict', 'cased', 'swipe']) console.log(`${key}: ${runs.reduce((n, run) => n + run[key].length, 0)} cases`);
console.log(`${(json.length / 1e3).toFixed(0)} kB`);
