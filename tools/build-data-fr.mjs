// Builds site/data/fr.json, the French language pack. Same record format as en.json: see build-data.mjs.
//
//   node tools/build-data-fr.mjs <sources-dir>
//
// Sources (not committed, see README):
//   large_fr.msgpack.gz            wordfreq French list
//   fra_sentences.tsv              Tatoeba, conversational word pairs
//   sentence-collector.txt, wiki-1.fr.txt, wiki-2.fr.txt   Common Voice, wider coverage and casing
//   node_modules/{dictionary-fr,nspell,is-buffer}          Hunspell French, to tell words from typos
// Also reads site/data/en.json, to avoid capitalising English words that French text only has in titles.
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { createRequire } from 'node:module';

const [srcDir] = process.argv.slice(2);
if (!srcDir) {
  console.error('usage: node tools/build-data-fr.mjs <sources-dir>');
  process.exit(1);
}
const src = (...p) => path.resolve(srcDir, ...p);
const nspell = createRequire(src('x.js'))('nspell');
const aff = fs.readFileSync(src('node_modules/dictionary-fr/index.aff'));
const dic = fs.readFileSync(src('node_modules/dictionary-fr/index.dic'));
const spell = nspell(aff, dic);

const words = (s) => s.trim().split(/\s+/);

// Vowel elision: each of these is its own token and gives the context for the word after it.
const ELISIONS = words("l' d' j' qu' c' n' s' m' t' jusqu' lorsqu' puisqu' quoiqu'");
const ELISION = /^(?:jusqu|lorsqu|puisqu|quoiqu|qu|[ldjcnsmt])'/;
const FIXED_APOSTROPHE = new Set(words(`aujourd'hui quelqu'un quelqu'une presqu'île presqu'îles prud'homme prud'hommes prud'homal
  prud'homale p'tit p'tite p'tits p'tites y'a m'sieur rock'n'roll`));

// Chat shorthand and slang that must never be "fixed" into a dictionary word.
const SLANG = new Set(words(`mdr mdrr mdrrr ptdr ptdrr xptdr lol stp svp jsp tkt tqt bcp pk pkoi koi pcq psk cc slt bjr bsr biz bisous jtm jtd dsl
  dac ok oki okay ouais ouaip nan nope mouais bof beurk tg fdp ntm osef jpp askip oklm bg tmtc vrmt mtn ajd auj rdv tjr tjrs tt bb pb pbs
  qq qqn qqch qd pr ds tlm ptn aprem appart resto restau ciné apéro relou chelou zarbi meuf meufs keuf keufs keum reuf reum teuf wesh frérot
  boloss bogoss beauf kiffe kiffer kif seum daron daronne mec mecs nana pote potes taf taffer taffe bouffe bouffer thune flic clope hab
  jsuis chui chuis jsais jveux jpeux jvais msg tel sms mms tv dm insta snap fb vdm mdp pdp story like liker crush chill cringe selfie
  app apps mail mails email emails wifi emoji emojis dispo impec ouf grave perso promo info infos clim coloc cata sympa
  haha hahaha hehe hihi héhé hein heu euh hum hmm oups pff pfff ah oh eh hello bah ben bé ouille aïe hop tchao ciao coucou yo pd plz xd omg wtf ouep muscu déj gmail crypto cardio sup diff dispos persos`));

// Hunspell accepts these as rare words or verb forms, but people always mean the accented word.
const BARE_TYPOS = new Set(words(`voila forcement camera cameras scenario scenarios referendum moise moitie congres comite comites reforme
  reformes ether drome cafeteria foret forets carre carres age ages surs sure sures mure mures cranes cliche cliches perenne`));
const NOT_WORDS = new Set(words(`jusqu lorsqu puisqu quoiqu quelqu presqu entr aujourd hui prud jaime language connection traffic magasine`));
const LONE_LETTERS = new Set(words('a à y ô'));
// Two-letter entries worth having beyond the ones Hunspell knows.
const SHORT_OK = new Set(words('tv vs pc dj cv cd qi ii iv vi ix xi xx xv bd ue ia ip jo hd vf vo pv qg uv tp td rn ko mr dr lr ps km kg cm mm ml mg cl'));

// Names that are also English or French words, or that the corpora are too old or too formal to show.
const NAMES = new Map(words(`Marie Marc Julien Pascal Bob Dan Véronique Sabine Patrice Auguste Robin Lorraine Charlotte Tom Harry Christian Charlie
  Frank Victor Sam Ray Johnny Matt Jimmy Nick Jay Ken Nelson Potter Billy Grant Rick Brad Cooper Josh Chuck Ted Warren Dean Graham
  Rogers Carol Mason Wells Wright Fisher Duke Drew Foster Turner Baker Bobby Terry Bailey Jean Martin Max Jack Bill Peter Roger Tony Trump
  Google Twitter YouTube Facebook Instagram Microsoft Amazon Sony PlayStation Apple iPhone Windows Android Xbox Batman Galaxy Marvel Intel Shanghai Japon Oxford Jersey Tamise Rennes Cannes Marne Berne Jura Gaule Toscane
  Équateur Poutine USA Bible Coran Doris Kremlin Capitole Renault PSG BFM BFMTV RDC PCF LFI EELV LREM UMP RTL NRJ RMC Fnac LCI Daesh
  UEFA Snapchat Tinder LinkedIn WhatsApp TikTok Uber Netflix Spotify Deezer PayPal Vinted Leboncoin Doctolib Blablacar Airbnb Deliveroo
  Macron Mbappé Neymar Benzema Zemmour Bayrou Ukraine Covid Auchan Carrefour Leclerc Lidl Ikea Decathlon RATP CAF CPAM RSA`)
  .map((n) => [n.toLowerCase(), n]));
const LOWERCASE = new Set(words('doc chelem persique corona condom li oscars beaujolais java wall st ph big black bravo miss crétacé holocène miocène pliocène ordovicien caïmans bourbons'));

// Everyday messages, written for this project: the corpora are short of texting and small talk.
const CHAT = `coucou ça va. salut ça va. ça va et toi. ça va bien merci. oui ça va. ouais ça va. bonjour à tous. bonjour tout le monde. salut tout le monde.
  merci beaucoup. merci bcp. merci à toi. merci à vous. merci pour tout. merci d'avance. merci bien. bonne journée. bonne soirée. bonne nuit.
  bonne idée. bonne chance. bonne année. bonne fête. bonne route. bonne question. bonne nouvelle. bon courage. bon appétit. bon anniversaire.
  bon week-end. bon voyage. bon bah. bon ben. joyeux anniversaire. je t'aime. je t'appelle. je t'envoie. je t'ai dit. je sais pas. je sais. je suis là.
  je suis en route. je suis désolé. je pense que. je crois que. j'arrive. j'ai pas. j'ai faim. j'ai oublié. j'en sais rien. j'en ai marre. j'espère que.
  c'est bon. c'est pas grave. c'est quoi. c'est ça. c'est où. c'est vrai. c'est trop bien. c'est parti. t'es où. t'es sûr. t'as vu. t'as raison. t'inquiète pas.
  t'inquiète. tu fais quoi. tu es où. tu viens. tu veux. tu peux. tu vas bien. on se voit. on y va. on mange. on fait quoi. à demain. à plus. à tout à l'heure.
  à ce soir. à bientôt. d'accord. ok ça marche. ok merci. ok pas de souci. ok je. pas de souci. pas de problème. pas mal. pas encore. pas du tout. pas grave.
  ouais c'est. ouais je. ouais mais. ouais j'ai. nan mais. nan c'est. nan je. mdr c'est. mdr je. mdr t'es. mdr ouais. ptdr je. ptdr c'est. ptdr t'es.
  lol je. lol c'est. tkt pas. tkt je. tkt c'est. stp tu. svp je. jsp si. jsp moi. jsp trop. bisous à. bisous et. à tte. y'a pas. y'a un. y'a quoi. y'a rien.
  il y a. il faut que. il est où. putain c'est. putain je. putain j'ai. merde j'ai. merde je. fait chier. ça fait chier. ça me fait chier. va te faire foutre.
  ta gueule. s'il te plaît. s'il vous plaît. n'importe quoi. n'oublie pas. qu'est-ce que. qu'est-ce qu'il. est-ce que tu. tu as raison. slt ça va. cc ça va.
  bjr je. bsr je. bcp de. pk tu. pk pas. pcq je. pcq c'est. pcq j'ai. dsl je. dsl j'ai. de rien. avec plaisir. quoi de neuf. comme d'hab.
  meuf je. meuf c'est. mec je. mec c'est. trop bien. trop cool. trop chelou. un truc chelou. wesh ça va. wesh tu. osef de. jpp de. grave bien.`;

const english = new Map(JSON.parse(fs.readFileSync(path.resolve(import.meta.dirname, '../site/data/en.json'), 'utf8'))
  .slice(1).filter(([, , form]) => !form).map(([w, z]) => [w, z]));
const isEnglish = (w) => (english.get(w) ?? 0) >= 400;

const LETTERS = 'a-zàâäçéèêëîïôöùûüÿœæ';
const PLAIN = new RegExp(`^[${LETTERS}]+$`);
const deaccent = (s) => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/œ/g, 'oe').replace(/æ/g, 'ae');
const toZipf = (p) => Math.round(Math.log10(p * 1e9) * 100);
const fromZipf = (z) => 10 ** (z / 100 - 9);

// ---- 1. frequency list: a msgpack array of [header, words at 0 cB, words at -1 cB, ...] ----
function readWordfreq(file) {
  const b = zlib.gunzipSync(fs.readFileSync(file));
  let p = 0;
  const take = (n) => b.toString('utf8', p, (p += n));
  const uint = (n) => { const v = b.readUIntBE(p, n); p += n; return v; };
  const list = (n) => Array.from({ length: n }, value);
  function value() {
    const c = b[p++];
    if (c < 0x80) return c;
    if (c < 0x90) return list((c & 15) * 2);
    if (c < 0xa0) return list(c & 15);
    if (c < 0xc0) return take(c & 31);
    if (c === 0xd9) return take(uint(1));
    if (c === 0xda) return take(uint(2));
    if (c === 0xdc) return list(uint(2));
    if (c === 0xdd) return list(uint(4));
    throw new Error(`unexpected msgpack byte 0x${c.toString(16)}`);
  }
  const [, ...buckets] = value();
  return new Map(buckets.flatMap((ws, cB) => ws.map((w) => [w.normalize('NFC'), 900 - cB])));
}
const wf = readWordfreq(src('large_fr.msgpack.gz'));
const isWord = new Map();
const correct = (w) => {
  if (!isWord.has(w)) isWord.set(w, !NOT_WORDS.has(w) && !BARE_TYPOS.has(w) && spell.correct(w));
  return isWord.get(w);
};

const freq = new Map();
const addFreq = (w, z) => freq.set(w, freq.has(w) ? toZipf(fromZipf(freq.get(w)) + fromZipf(z)) : z);
for (const [w, z] of wf) {
  const elided = w.match(ELISION);
  if (FIXED_APOSTROPHE.has(w)) addFreq(w, z);
  else if (elided && elided[0].length > 2) addFreq(elided[0], z); // jusqu'à -> jusqu'
  else if (PLAIN.test(w)) {
    const ligature = w.replace(/oe/g, 'œ');
    addFreq(ligature !== w && !correct(w) && correct(ligature) ? ligature : w, z);
  }
}
for (const e of ELISIONS) addFreq(e, wf.get(e.slice(0, -1)) ?? 250);
for (const w of [...SLANG, ...FIXED_APOSTROPHE, ...NAMES.keys()]) freq.set(w, Math.max(freq.get(w) ?? 0, 320));

// ---- 2. corpora, as one flat list of token ids ----
const START = 0, BREAK = 1;
const surfaces = ['<s>', '<break>'];
const surfaceId = new Map();
const intern = (s) => {
  let i = surfaceId.get(s);
  if (i === undefined) { i = surfaces.length; surfaces.push(s); surfaceId.set(s, i); }
  return i;
};
const CHUNK = /[.!?…]+|[\p{L}\p{N}]+(?:['-][\p{L}\p{N}]+)*'?|[^\s\p{L}\p{N}]+/gu;

function tokenise(lines) {
  const out = [];
  for (const line of lines) {
    out.push(START);
    const text = line.normalize('NFC').replace(/[\u2019\u02bc`]/g, "'").replace(/\u2011/g, '-');
    for (let [t] of text.matchAll(CHUNK)) {
      if (/^[.!?…]/.test(t)) { out.push(START); continue; }
      if (!/^\p{L}/u.test(t)) { out.push(BREAK); continue; }
      for (let m; !FIXED_APOSTROPHE.has(t.toLowerCase()) && (m = t.toLowerCase().match(ELISION)); t = t.slice(m[0].length))
        out.push(intern(t.slice(0, m[0].length)));
      if (t) out.push(intern(t.replace(/'$/, '')));
    }
  }
  return Int32Array.from(out);
}
const readLines = (f) => fs.readFileSync(src(f), 'utf8').split('\n');
const talk = tokenise(readLines('fra_sentences.tsv').map((l) => l.split('\t')[2] ?? ''));
const chat = tokenise(CHAT.split('\n'));
const wide = [
  tokenise(readLines('sentence-collector.txt')),
  tokenise(readLines('wiki-1.fr.txt')),
  tokenise(readLines('wiki-2.fr.txt')),
];

const stats = new Map(); // lowercase word -> how often, and how it is capitalised inside a sentence
let talkTokens = 0, wideTokens = 0;
const lower = surfaces.map((s) => s.toLowerCase());
const statFor = (w) => {
  if (!stats.has(w)) stats.set(w, { talk: 0, wide: 0, small: 0, caps: new Map() });
  return stats.get(w);
};
function count(tokens, kind) {
  let n = 0;
  for (let i = 0; i < tokens.length; i++) {
    const t = tokens[i];
    if (t <= BREAK) continue;
    n++;
    const st = statFor(lower[t]), s = surfaces[t];
    st[kind]++;
    if (tokens[i - 1] === START || tokens[i - 1] === BREAK) continue;
    if (s === lower[t]) st.small++;
    else st.caps.set(s, (st.caps.get(s) ?? 0) + 1);
  }
  return n;
}
talkTokens += count(talk, 'talk');
for (const t of wide) wideTokens += count(t, 'wide');
const NONE = { talk: 0, wide: 0, small: 0, caps: new Map() };
const stat = (w) => stats.get(w) ?? NONE;
console.log(`${talkTokens} conversational tokens, ${wideTokens} wider tokens`);

// ---- 3. hyphenated words: wordfreq splits them, so the corpora supply the frequency ----
for (const [w, s] of stats) {
  if (!w.includes('-')) continue;
  const parts = w.split('-');
  if (!parts.every((p) => PLAIN.test(p) || FIXED_APOSTROPHE.has(p))) continue;
  const listed = correct(w), total = s.talk + s.wide;
  if (!(listed ? total >= 4 : s.talk >= 6 || s.wide >= 60)) continue;
  if (!listed && !parts.every((p) => correct(p) || p === 't' || s.small === 0)) continue;
  freq.set(w, toZipf((s.talk / talkTokens + s.wide / wideTokens) / 2));
}

// ---- 4. casing: words that are only ever written with capitals ----
const dicCase = new Map();
for (const line of dic.toString('utf8').split('\n').slice(1)) {
  const form = line.split(/[/\t ]/)[0].trim().normalize('NFC');
  const low = form.toLowerCase();
  if (form !== low && !dicCase.has(low)) dicCase.set(low, form);
}
const cased = new Map();
for (const w of freq.keys()) {
  if (SLANG.has(w) || w.endsWith("'")) continue;
  const { small, caps } = stat(w);
  let cap = 0, best = null;
  for (const [s, c] of caps) { cap += c; if (!best || c > caps.get(best) || (c === caps.get(best) && s < best)) best = s; }
  const share = cap / (cap + small || 1);
  if (NAMES.has(w)) { cased.set(w, NAMES.get(w)); continue; }
  if (LOWERCASE.has(w) || (isEnglish(w) && best !== w.toUpperCase())) continue;
  if (correct(w)) {
    if (cap >= 30 && share >= 0.93) cased.set(w, best);
  } else if (cap >= 5 && share >= 0.7) cased.set(w, best);
  else if (dicCase.has(w) && !(small >= 10 && share < 0.5)) cased.set(w, dicCase.get(w));
}

// ---- 5. choose the vocabulary ----
const spellings = new Map(); // bare letters -> the real words and names written with them
for (const w of freq.keys()) if (correct(w) || cased.has(w)) {
  const k = deaccent(w);
  spellings.set(k, [...(spellings.get(k) ?? []), w]);
}
// ete, meme, francais; also Etat, Ecole, Leo where État, école, Léo are the usual form.
// Between two spellings of a name the commoner wins, with a head start for Hunspell's own and for an accented capital.
const standing = (w) => freq.get(w) + (dicCase.has(w) ? 60 : 0) + (/^[éèêîôûâç]/.test(w) ? 30 : 0);
function isMisaccented(w, z) {
  return (spellings.get(deaccent(w)) ?? []).some((s) => {
    if (s === w) return false;
    if (!cased.has(w)) return true;
    if (cased.has(s)) return standing(s) > standing(w);
    return w === deaccent(w) && (s.slice(1) === w.slice(1) || freq.get(s) >= z);
  });
}
const ALPHABET = 'abcdefghijklmnopqrstuvwxyzàâçéèêëîïôùûœ';
function hasMuchCommonerNeighbour(w, z) {
  const check = (c) => c !== w && freq.get(c) >= z + 130 && correct(c);
  for (let i = 0; i <= w.length; i++) {
    const a = w.slice(0, i), b = w.slice(i);
    if (b && check(a + b.slice(1))) return true;
    if (b.length > 1 && check(a + b[1] + b[0] + b.slice(2))) return true;
    for (const c of ALPHABET) {
      if (b && check(a + c + b.slice(1))) return true;
      if (check(a + c + b)) return true;
    }
  }
  return false;
}
// jai, cest, quil, daccord: the elided form is the word, the bare form is a typo the keyboard should fix
function isBareElision(w) {
  const m = w.match(/^(?:jusqu|lorsqu|puisqu|qu|[ldjcnsmt])(?=[aeiouyhàâéèêîôûœ])/);
  if (!m) return false;
  return (spellings.get(deaccent(w.slice(m[0].length))) ?? []).some((s) => freq.get(s) >= 350);
}

const vocab = [];
let dropped = 0;
for (const [w, z] of freq) {
  if (SLANG.has(w) || NAMES.has(w) || FIXED_APOSTROPHE.has(w) || w.endsWith("'")) { vocab.push(w); continue; }
  if (w.includes('-')) { if (correct(w) || !isMisaccented(w, z)) vocab.push(w); continue; }
  if (w.length === 1) { if (LONE_LETTERS.has(w)) vocab.push(w); continue; }
  if (NOT_WORDS.has(w)) continue;
  const proper = cased.has(w);
  if (w.length === 2 && !SHORT_OK.has(w) && !(correct(w) && !proper && z >= 300 && /[aeiouyàâéèêîôùû]/.test(w))) continue;
  if (correct(w)) { if (z >= 200) vocab.push(w); continue; }
  if (z < 300) continue;
  if (isMisaccented(w, z)) { dropped++; continue; }
  if (!proper && !isEnglish(w) && isBareElision(w)) { dropped++; continue; }
  const s = stat(w), seen = (s.talk + s.wide) / (talkTokens + wideTokens);
  if (!proper && !isEnglish(w) && seen < 0.15 * fromZipf(z)) { dropped++; continue; }
  if (!proper && z < 370 && hasMuchCommonerNeighbour(w, z)) { dropped++; continue; }
  vocab.push(w);
}
vocab.sort((a, b) => freq.get(b) - freq.get(a) || (a < b ? -1 : 1));
const id = new Map(vocab.map((w, i) => [w, i]));
console.log(`vocab ${vocab.length} words, ${vocab.filter((w) => cased.has(w)).length} cased forms, dropped ${dropped} likely misspellings and stray foreign words`);

// ---- 6. word pairs ----
// For prediction a token is the vocabulary words it starts and ends with: an unlisted compound gives its outer parts.
const UNKNOWN = -1, SENTENCE = vocab.length;
const entry = lower.map((w) => id.get(w) ?? (w.includes('-') ? id.get(w.split('-')[0]) : undefined) ?? UNKNOWN);
const exit = lower.map((w) => id.get(w) ?? (w.includes('-') ? id.get(w.split('-').at(-1)) : undefined) ?? UNKNOWN);
exit[START] = SENTENCE;

// Tatoeba is full of Tom, Mary and Boston: names count only as much as they do in everyday French.
const damp = vocab.map((w) => {
  const rate = stat(w).talk / talkTokens;
  return cased.has(w) && rate > 0 ? Math.min(1, fromZipf(freq.get(w)) / rate) : 1;
});
function pairCounts(corpora, weight) {
  const next = Array.from({ length: vocab.length + 1 }, () => new Map()), total = new Float64Array(vocab.length + 1);
  for (const tokens of corpora) for (let i = 1; i < tokens.length; i++) {
    const a = exit[tokens[i - 1]], b = entry[tokens[i]];
    if (a === UNKNOWN || tokens[i] <= BREAK) continue;
    const w = b === UNKNOWN ? 1 : weight(b);
    total[a] += w;
    if (b !== UNKNOWN) next[a].set(b, (next[a].get(b) ?? 0) + w);
  }
  return { next, total };
}
const spoken = pairCounts([talk], (b) => damp[b]);
const written = pairCounts(wide, () => 1);
const texted = pairCounts([chat], () => 1);
const CHAT_WEIGHT = 40; // one line of CHAT counts as this many sentences of Tatoeba
for (let a = 0; a <= vocab.length; a++) {
  spoken.total[a] += CHAT_WEIGHT * texted.total[a];
  for (const [b, c] of texted.next[a]) spoken.next[a].set(b, (spoken.next[a].get(b) ?? 0) + CHAT_WEIGHT * c);
}

const TOP = 18, MIN_P = 0.0015, W_TALK = 0.85;
function followers(a, starting = false) {
  const st = spoken.total[a], wt = starting ? 0 : written.total[a];
  const talkShare = wt ? W_TALK * st / (st + 20) : 1;
  const p = new Map();
  const add = (b, v) => p.set(b, (p.get(b) ?? 0) + v);
  for (const [b, c] of spoken.next[a]) if (c >= 2 || (c > 0.5 && damp[b] < 1)) add(b, talkShare * c / st);
  for (const [b, c] of written.next[a]) if (wt && c >= 3) add(b, (1 - talkShare) * c / wt);
  return [...p].sort((x, y) => y[1] - x[1] || x[0] - y[0]).filter(([, v], i) => i < 6 || v >= MIN_P);
}
const pack = (list) => list.flatMap(([b, p]) => [b, Math.max(0, Math.round(-Math.log(p) * 10))]);

let pairs = 0;
const lines = [JSON.stringify({
  lang: 'fr', version: 1, words: vocab.length, starters: pack(followers(SENTENCE, true).slice(0, 20)),
  sources: 'wordfreq (CC BY-SA 4.0), Tatoeba (CC BY 2.0 FR), Common Voice sentences (CC0 1.0), Hunspell fr by Grammalecte via dictionary-fr (MPL 2.0)',
})];
vocab.forEach((w, i) => {
  const f = pack(followers(i).slice(0, TOP));
  pairs += f.length / 2;
  lines.push(JSON.stringify([w, freq.get(w), cased.get(w) ?? 0, f]));
});
const outFile = path.resolve(import.meta.dirname, '../site/data/fr.json');
fs.writeFileSync(outFile, '[\n' + lines.join(',\n') + '\n]\n');
console.log(`${pairs} bigrams, ${(fs.statSync(outFile).size / 1e6).toFixed(2)} MB -> ${outFile}`);

const show = (w, i = id.get(w)) => console.log(`  ${w} -> ${followers(i, i === SENTENCE).slice(0, 12).map(([b]) => vocab[b]).join(' ')}`);
show('<s>', SENTENCE);
for (const w of words("j' c' je merci bonne il qu' tu on ça est est-ce bon d' s' t' n' l' jusqu' aujourd'hui putain ouais mdr bonjour salut y a")) show(w);
