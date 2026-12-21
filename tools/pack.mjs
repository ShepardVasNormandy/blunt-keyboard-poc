// Turns a language JSON (see tools/build-data.mjs) into the binary pack the iOS keyboard maps into memory.
//
//   node tools/pack.mjs                      every site/data/*.json -> ios/BluntCore/Sources/BluntCore/Resources/*.pack
//   node tools/pack.mjs <in.json> <out.pack>
//
// Little-endian, every section 4-byte aligned. Text is UTF-16.
//   0   "BLUNTPK1"
//   8   language code, 8 bytes, zero padded
//   16  u32 word count, u32 file size
//   24  9 sections, each u32 byte offset, u32 element count:
//         records    24 bytes a word: u32 text, u32 folded, u32 cased (NONE if absent), u32 followers,
//                    u8 text length, u8 folded length, u8 cased length, u8 follower count, u16 zipf*100, u16 0
//         text       u16 pool. "folded" is the word without accents (œ is oe), followed by as many
//                    "marks": the original letter at each position. Plain words share one copy for all three.
//         followers  u32 each: word id << 8 | q
//         starters   the same, for the start of a sentence
//         sorted     u32 word ids in UTF-16 order of their text, for lookup
//         firsts     12 bytes a bucket: u32 folded first letter, u32 start, u32 count
//         firstIds   u32 word ids, most frequent first within a bucket
//         ends       12 bytes a bucket: u32 first << 8 | last letter of the swipe path, u32 start, u32 count
//         endIds     u32 word ids, most frequent first within a bucket
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const NONE = 0xffffffff;
const RECORD = 24;
const HEADER = 24 + 9 * 8;
const LIGATURES = { 'œ': 'oe', 'æ': 'ae', 'ß': 'ss' };

const need = (ok, message) => { if (!ok) throw new Error(message); };

function fold(word) {
  let base = '', marks = '';
  for (const ch of word) {
    const plain = LIGATURES[ch] || ch.normalize('NFD').replace(/[\u0300-\u036f]/g, '') || ch;
    base += plain;
    marks += plain.length === ch.length ? ch : ch + plain.slice(1);
  }
  return { base, marks };
}

function buckets(keys) {
  const map = new Map();
  keys.forEach((key, id) => {
    if (key === null) return;
    if (!map.has(key)) map.set(key, []);
    map.get(key).push(id);
  });
  const directory = [], ids = [];
  for (const key of [...map.keys()].sort((a, b) => a - b)) {
    directory.push(key, ids.length, map.get(key).length);
    for (const id of map.get(key)) ids.push(id);
  }
  return { directory, ids };
}

const u32 = (list) => Buffer.from(Uint32Array.from(list).buffer);

export function pack([meta, ...words]) {
  const n = words.length;
  need(/^[a-z-]{1,8}$/.test(meta.lang), `bad language code ${meta.lang}`);
  need(new Set(words.map((r) => r[0])).size === n, 'a word appears twice');

  const links = (list, where) => {
    need(list.length % 2 === 0 && list.length < 512, `bad follower list for ${where}`);
    return Array.from({ length: list.length / 2 }, (_, i) => {
      const id = list[2 * i], q = list[2 * i + 1];
      need(id >= 0 && id < n && q >= 0 && q < 256, `bad follower for ${where}`);
      return id * 256 + q;
    });
  };

  const records = Buffer.alloc(n * RECORD);
  const text = [], followers = [], firstKeys = [], endKeys = [];
  const add = (s) => {
    const at = text.length;
    for (let i = 0; i < s.length; i++) text.push(s.charCodeAt(i));
    return at;
  };
  words.forEach(([word, zipf, casedForm, next], id) => {
    need(word && word === word.normalize('NFC') && word === word.toLowerCase(), `"${word}" is not lowercase NFC`);
    const { base, marks } = fold(word);
    const cased = casedForm || '';
    need(base.length < 128 && cased.length < 256 && zipf >= 0 && zipf < 65536, `"${word}" does not fit the format`);
    const at = add(word);
    const after = links(next, word);
    let p = id * RECORD;
    for (const v of [at, base === word ? at : add(base + marks), cased ? add(cased) : NONE, followers.length]) p = records.writeUInt32LE(v, p);
    for (const v of [word.length, base.length, cased.length, after.length]) p = records.writeUInt8(v, p);
    records.writeUInt16LE(zipf, p);
    followers.push(...after);
    const letters = base.replace(/[^a-z]/g, '');
    firstKeys.push(base.charCodeAt(0));
    endKeys.push(letters.length < 2 ? null : letters.charCodeAt(0) * 256 + letters.charCodeAt(letters.length - 1));
  });

  const sorted = words.map((_, id) => id).sort((a, b) => (words[a][0] < words[b][0] ? -1 : 1));
  const firsts = buckets(firstKeys), ends = buckets(endKeys);
  const starters = links(meta.starters, 'the start of a sentence');
  const sections = [
    [records, n], [Buffer.from(Uint16Array.from(text).buffer), text.length],
    [u32(followers), followers.length], [u32(starters), starters.length], [u32(sorted), n],
    [u32(firsts.directory), firsts.directory.length / 3], [u32(firsts.ids), firsts.ids.length],
    [u32(ends.directory), ends.directory.length / 3], [u32(ends.ids), ends.ids.length],
  ];

  const header = Buffer.alloc(HEADER);
  header.write('BLUNTPK1', 0, 'ascii');
  header.write(meta.lang, 8, 'ascii');
  const parts = [header];
  let size = HEADER;
  sections.forEach(([body, count], i) => {
    header.writeUInt32LE(size, 24 + 8 * i);
    header.writeUInt32LE(count, 28 + 8 * i);
    const padding = Buffer.alloc((4 - (body.length % 4)) % 4);
    parts.push(body, padding);
    size += body.length + padding.length;
  });
  header.writeUInt32LE(n, 16);
  header.writeUInt32LE(size, 20);
  return Buffer.concat(parts);
}

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const [input, output] = process.argv.slice(2);
need(!input || output, 'usage: node tools/pack.mjs [<in.json> <out.pack>]');
const data = path.join(root, 'site/data');
const jobs = input
  ? [[input, output]]
  : fs.readdirSync(data).filter((f) => f.endsWith('.json'))
    .map((f) => [path.join(data, f), path.join(root, 'ios/BluntCore/Sources/BluntCore/Resources', f.replace(/\.json$/, '.pack'))]);
for (const [from, to] of jobs) {
  const bytes = pack(JSON.parse(fs.readFileSync(from, 'utf8')));
  fs.writeFileSync(to, bytes);
  console.log(`${path.relative(root, from)} -> ${path.relative(root, to)}  ${(bytes.length / 1e6).toFixed(2)} MB`);
}
