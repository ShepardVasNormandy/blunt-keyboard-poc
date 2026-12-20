# Blunt keyboard PoC

> Picking this up? Read `HANDOFF.md` first.

A phone keyboard prototype that runs in a browser: tap typing, swipe typing, next-word
prediction, careful autocorrect, an editable learning memory and visual options. English only.

## Run it

    npm run serve          # http://localhost:8765, open it on a phone or in a narrow window
    npm test               # engine checks + synthetic swipe benchmark (add -- --quick for a short run)
    npm run test:browser   # end-to-end taps and swipes in headless Chromium

`test:browser` needs the server running in another terminal and Playwright installed
(`npm i -D playwright && npx playwright install chromium`).

## Layout

    site/index.html, css/app.css   the page
    site/js/engine.js              language model, tap correction, swipe decoder (no DOM, runs in node)
    site/js/memory.js              what it learns about one person; plain JSON
    site/js/keyboard.js            keys, touches, holds, swipe trail
    site/js/app.js                 text editing rules, suggestion bar, Memory and Options views
    site/js/layouts.js             QWERTY / AZERTY / QWERTZ, long-press variants, colourways
    site/js/host.js                stand-in for the text field when the page runs inside an iOS keyboard extension
    site/data/en.json              language pack: 62,941 words, 107,939 word pairs
    tools/build-data.mjs           builds the language pack
    tools/eval.mjs                 engine tests and benchmark

## How the engine decides

Everything is scored in natural-log probability and added up.

- Language model: word frequency, plus "what follows what" from books and film dialogue,
  plus the person's own words and pairs, mixed 75 / 25.
- Tap correction: weighted edit distance. A neighbouring key costs 2.2, swapped letters 2.5,
  a missing letter 3.0, a missing apostrophe 0.3, an unrelated key 6.0. Careful mode only
  replaces a non-word, one small slip away, with a clear lead over the runner-up.
- Swipe: each candidate word is a polyline through its key centres. Gesture and polyline are
  resampled to 40 points; the score is the language model minus 9 x the mean squared distance.
- Nothing is filtered. Swear words are ordinary words. A person can block any word they like.

## Rebuilding the language pack

    node tools/build-data.mjs <sources-dir> <node_modules-dir>

Sources, none of them stored here:

| File | From | Licence |
| --- | --- | --- |
| `wf_en.tsv` | `wordfreq` (PyPI), top 120k English words with Zipf frequency | code Apache-2.0, data CC BY-SA 4.0 |
| `bigrams_en.txt` | SymSpell `frequency_bigramdictionary_en_243_342.txt` | MIT |
| `movie_lines.txt` | Cornell Movie-Dialogs Corpus | research use; check before shipping anything |
| `dictionary-en`, `dictionary-en-gb`, `nspell` | npm | see each package |

The film corpus is the one to replace before this is more than a prototype.

## Known limits

- The swipe benchmark uses machine-made gestures. It says the decoder works, not how well it
  works under a real thumb.
- Memory lives in the browser's local storage. Copy it out as JSON to keep it.
- There is no iOS keyboard yet. See `HANDOFF.md` for where the port stands and what is undecided.
