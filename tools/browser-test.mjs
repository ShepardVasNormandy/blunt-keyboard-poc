// Drives the real page in a phone-sized headless browser: taps, swipes, memory, options.
//   node tools/browser-test.mjs [url] [screenshot-dir]
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
let chromium;
try { ({ chromium } = require('playwright')); } catch { ({ chromium } = require('/opt/node22/lib/node_modules/playwright')); }

const url = process.argv[2] || 'http://localhost:8765/';
const shots = process.argv[3] || '';
let failures = 0;
const check = (name, got, want) => {
  const ok = got === want;
  if (!ok) failures++;
  console.log(`${ok ? '  ok ' : 'FAIL '} ${name}${ok ? '' : `  (got ${JSON.stringify(got)}, want ${JSON.stringify(want)})`}`);
};

const browser = await chromium.launch();
const ctx = await browser.newContext({ viewport: { width: 390, height: 760 }, deviceScaleFactor: shots ? 2 : 1, hasTouch: true, isMobile: true, colorScheme: process.env.SCHEME || 'light' });
const page = await ctx.newPage();
const errors = [];
page.on('console', (m) => { if (m.type() === 'error') errors.push(m.text()); });
page.on('pageerror', (e) => errors.push(String(e)));
await page.goto(url);
await page.waitForFunction(() => document.getElementById('tape-text').textContent.includes('words loaded'), null, { timeout: 20000 });

const text = () => page.evaluate(() => document.getElementById('draft').value);
const tape = () => page.evaluate(() => document.getElementById('tape-text').textContent);
const barLabels = () => page.evaluate(() => [...document.getElementById('bar').children].map((b) => b.textContent));
const keyPos = (label) => page.evaluate((label) => {
  const want = label.toLowerCase();
  for (const k of document.querySelectorAll('#kb .key')) {
    const cls = k.className;
    const name = cls.includes('key-space') ? 'space' : cls.includes('key-back') ? 'back' : cls.includes('key-shift') ? 'shift' : cls.includes('key-enter') ? 'return' : k.textContent.toLowerCase();
    if (name === want) { const r = k.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; }
  }
  return null;
}, label);
async function tap(label) {
  const p = await keyPos(label);
  if (!p) throw new Error(`no key ${label}`);
  await page.touchscreen.tap(p[0], p[1]);
}
async function type(str) { for (const ch of str) await tap(ch === ' ' ? 'space' : ch); }
async function swipe(word, wobble = 0) {
  const pts = [];
  for (const ch of word) { const p = await keyPos(ch); pts.push([p[0] + (Math.random() - 0.5) * wobble, p[1] + (Math.random() - 0.5) * wobble]); }
  await page.mouse.move(pts[0][0], pts[0][1]);
  await page.mouse.down();
  for (let i = 1; i < pts.length; i++) await page.mouse.move(pts[i][0], pts[i][1], { steps: 8 });
  await page.mouse.up();
}
async function clear() {
  await page.evaluate(() => { const t = document.getElementById('draft'); t.value = ''; t.dispatchEvent(new Event('input')); });
}

console.log('Tapping');
await type('teh ');
check('sentence capital + autocorrect', await text(), 'The ');
await tap('back');
check('one delete restores what was typed', await text(), 'Teh');
await tap('space');
check('and space keeps it', await text(), 'Teh ');
check('tape says it was kept', (await tape()).startsWith('Kept'), true);
await clear();
await type('i dont think its fucking paris. ok');
check('contractions, names, swearing, capital after full stop', await text(), "I don't think its fucking Paris. Ok");
await clear();
await type('well ');
await tap('shift');
await type('lol ');
check('real words and slang untouched, manual shift works', await text(), 'Well Lol ');
await clear();
await tap('shift');
await type('hello  ');
check('declined capital is respected; double space makes a full stop', await text(), 'hello. ');
await clear();

console.log('Suggestions');
await type('tomor');
check('completion offered', (await barLabels()).includes('Tomorrow'), true);
await page.locator('#bar button', { hasText: /^Tomorrow$/ }).dispatchEvent('pointerdown');
await page.locator('#bar button', { hasText: /^Tomorrow$/ }).dispatchEvent('pointerup');
check('picking a completion', await text(), 'Tomorrow ');
check('next-word predictions follow', (await barLabels()).filter(Boolean).length, 3);
await tap(',');
check('punctuation hugs the picked word', await text(), 'Tomorrow, ');
await clear();

console.log('Swiping');
await swipe('hello');
check('swipe hello', await text(), 'Hello ');
await swipe('world');
check('swipe world, auto space', await text(), 'Hello world ');
await tap('.');
check('full stop after a swipe', await text(), 'Hello world. ');
await swipe('fucking', 10);
await swipe('brilliant', 10);
check('rude words swipe too', await text(), 'Hello world. Fucking brilliant ');
await tap('back');
check('delete removes the swiped word', await text(), 'Hello world. Fucking ');
const alts = (await barLabels()).filter(Boolean);
console.log('     bar after delete:', alts.join(' | '));
await clear();
await swipe('their');
const first = await text();
const labels = (await barLabels()).filter(Boolean);
console.log(`     swiped their -> ${first.trim()}, alternatives: ${labels.join(' | ')}`);
if (shots) await page.screenshot({ path: `${shots}/write.png` });
await clear();

console.log('Memory');
await type('ok zorblax ');
await type('zorblax ');
check('unknown word typed twice is learned', (await tape()).includes('Learned'), true);
await type('zorb');
check('learned word is suggested', (await barLabels()).includes('zorblax'), true);
await page.click('#tab-memory');
check('memory view lists it', await page.evaluate(() => !!document.getElementById('mem-word-zorblax')), true);
if (shots) await page.screenshot({ path: `${shots}/memory.png` });
await page.click('#mem-words li button');
check('forget removes it', await page.evaluate(() => !!document.getElementById('mem-word-zorblax')), false);
await page.click('#tab-write');
await clear();
await type('zorb');
check('forgotten word is no longer suggested', (await barLabels()).includes('zorblax'), false);
await clear();
await type('tomor');
await page.locator('#bar button', { hasText: /^Tomorrow$/ }).dispatchEvent('pointerdown');
await page.waitForTimeout(650);
check('holding a suggestion opens the block dialog', await page.evaluate(() => !document.getElementById('sheet').hidden), true);
await page.click('#sheet-actions button');
check('blocked word leaves the bar', (await barLabels()).includes('Tomorrow'), false);
await clear();
await swipe('tomorrow');
check('blocked word cannot be swiped', (await text()).trim().toLowerCase() === 'tomorrow', false);
console.log('     swiping the blocked word gave:', JSON.stringify(await text()));
await page.click('#tab-memory');
await page.click('#mem-blocked li button');
await page.click('#tab-write');
await clear();
await type('in paris ');
check('name gets its capital', await text(), 'In Paris ');
await tap('back');
await tap('space');
await type('paris ');
check('declining the capital once is remembered', await text(), 'In paris paris ');
await page.click('#tab-memory');
await page.evaluate(() => [...document.querySelectorAll('#mem-usage li')].find((li) => li.textContent.startsWith('paris')).querySelector('button').click());
await page.click('#tab-write');
await type('paris ');
check('forgetting that choice brings the capital back', (await text()).endsWith('Paris '), true);
await clear();
await tap('123');
await type('42 ');
check('number layer returns to letters after space', await page.evaluate(() => document.getElementById('kb').dataset.layer), 'letters');
await clear();
await type('omw ');
check('shortcut expands', await text(), 'On my way ');
await clear();

console.log('Options');
await page.click('#tab-options');
await page.click('#opt-layout-azerty');
check('AZERTY first key', await page.evaluate(() => document.querySelector('#kb .key').textContent), 'A');
await page.click('#opt-colourway-laser');
await page.click('#opt-numberRow');
if (shots) await page.screenshot({ path: `${shots}/options.png` });
await page.click('#tab-write');
await swipe('bonjour');
await swipe('hello');
check('swipe on AZERTY with number row', (await text()).endsWith('hello '), true);
console.log('     azerty text:', JSON.stringify(await text()));
await page.reload();
await page.waitForFunction(() => document.getElementById('tape-text').textContent.includes('words loaded'));
check('options survive a reload', await page.evaluate(() => document.querySelector('#kb .kb-row:nth-child(2) .key').textContent.toLowerCase()), 'a');
check('draft survives a reload', (await text()).length > 0, true);

check('no console errors', errors.join(' | '), '');
await browser.close();
console.log(failures ? `\n${failures} check(s) failed` : '\nAll browser checks passed');
process.exit(failures ? 1 : 0);
