# Blunt keyboard

A swipe-and-tap keyboard for iPhone, in English and French, written in Swift. It learns your words,
corrects carefully, and keeps everything on the phone. It started as a web prototype, which is still
in `site/` as the reference for the typing engine.

<p align="center"><img src="docs/images/swipe.png" width="420" alt="Swiping “keyboard”, with the trail over the keys and three readings of the swipe above them"></p>

## What it does

- Tap typing with careful autocorrect: one delete takes a correction back.
- Swipe typing, with a plain, rainbow or sparkly trail.
- Next-word suggestions, ranked from the words you have typed before.
- English (QWERTY), French (AZERTY), or both at once in EN+FR mode, switched with the language key.
  French knows its accents (ete → été), its elisions (cest → c'est, swiped in one stroke) and the space
  before ? ! : ;
- EN+FR follows a sentence that changes language half way: it weighs each language's suggestions by how
  French the last few words look, applies the rules of whichever language a word is in, never corrects
  a word that is real in either, and learns each word in the language it was typed in. Each mode has its
  own layout; EN+FR starts on QWERTY.
- A Memory panel that shows what it has learned and lets you remove any of it, block a word or add a shortcut.
- Three colourways, System, Carbon and Laser, each with a light and a dark version that follow the phone.
- Subtle haptics: a tap on each key, light ticks over the keys a swipe crosses, and a firmer one when the
  swiped word lands.
- Nothing is filtered. Swear words are ordinary words.

<p align="center"><img src="docs/images/colourways.png" width="760" alt="System, Carbon and Laser colourways, light above and dark below"></p>

<p align="center"><img src="docs/images/french.png" width="560" alt="The French AZERTY layout in System light and Laser dark"></p>

<p align="center"><img src="docs/images/panels.png" width="620" alt="The Options panel, the Memory panel, and holding a suggestion to stop it being suggested"></p>

## Privacy

Blunt asks for Full Access only so the keys can tap back with haptics. It has no network code and
no shared container. What it learns stays in the keyboard's own storage on the phone.

## Install it on your iPhone

You need a Mac with Xcode, and the phone in Developer Mode. A free Apple account is enough.

1. Create `ios/Config/Local.xcconfig` (git ignores it):

       BLUNT_BUNDLE_ID = com.<something-unique>.blunt
       DEVELOPMENT_TEAM = <your team id>
       BLUNT_DEVICE = <your phone's UDID>

2. Open `ios/Blunt.xcodeproj`, pick your phone and run the Blunt scheme, or point a `phone` branch at
   the commit you want and run `ios/reinstall.sh --force`.
3. On the phone: Settings, General, Keyboard, Keyboards, Add New Keyboard, Blunt. Tap Blunt and switch
   on Allow Full Access for haptics.

A free account signs the app for seven days. `ios/reinstall.sh --install-agent` checks once a day and,
when the signing has under three days left or `phone` has moved, rebuilds and reinstalls over Wi-Fi.
It does nothing when the phone is out of reach, and logs to `~/Library/Logs/blunt-reinstall.log`.
`--remove-agent` stops it.

## Tests

    cd ios/BluntCore && swift test   # engine, French rules, typing session, saving; parity with the JS engine
    ios/test.sh                      # builds the app, turns the keyboard on in its own simulator, runs the UI tests
    ios/test.sh --erase              # the same on a factory-fresh simulator
    cd ios/BluntCore && swift run -c release bench en+fr bilingual <english.txt> <fra_sentences.tsv>
                                     # EN+FR against EN and FR on English, French and mixed sentences
    npm test                         # the JS engine's checks and synthetic swipe benchmark

The UI tests drive the real keyboard in the simulator: taps, swipes, corrections, French accents,
options, haptics, and screenshots of every screen and colourway.

## Layout

    ios/BluntCore/                 Swift package, Foundation only: language packs, engine, memory, typing session
    ios/BluntCore/Sources/bench    speed, memory and swipe benchmarks, and EN+FR against EN and FR on real sentences
    ios/Keyboard/                  the keyboard extension: keys, suggestion row, trails, haptics, Options and Memory
    ios/App/                       the app: setup steps and a page to try the keyboard
    ios/UITests/                   UI tests and screenshots
    ios/test.sh                    runs the UI tests in a simulator of their own
    ios/reinstall.sh               keeps the app signed and installed on a phone
    site/                          the web prototype, the reference for the engine
    site/data/en.json, fr.json     language packs: 62,941 English words and 107,939 pairs; 72,595 French words and 228,723 pairs
    tools/build-data.mjs           builds the English pack
    tools/build-data-fr.mjs        builds the French pack
    tools/pack.mjs                 turns a JSON pack into the binary pack the app memory-maps
    tools/golden.mjs               runs the JS engine to write the Swift parity fixtures
    tools/eval.mjs                 JS engine tests and benchmark

## The web prototype

    npm run serve          # http://localhost:8765, open it on a phone or in a narrow window
    npm run test:browser   # end-to-end taps and swipes in headless Chromium

`test:browser` needs the server running in another terminal, and Playwright's browser installed once
(`npm install && npx playwright install chromium`). The web page is English only.

## How the engine decides

Everything is scored in natural-log probability and added up.

- Language model: word frequency, plus "what follows what" from books and film dialogue,
  plus the person's own words and pairs, mixed 75 / 25.
- Tap correction: weighted edit distance. A neighbouring key costs 2.2, swapped letters 2.5,
  a missing letter 3.0, a missing apostrophe 0.3, an unrelated key 6.0. Careful mode only
  replaces a non-word, one small slip away, with a clear lead over the runner-up.
- Swipe: each candidate word is a polyline through its key centres. Gesture and polyline are
  resampled to 40 points; the score is the language model minus 9 x the mean squared distance.
- EN+FR: each word before the caret adds how much likelier it is in French than in English, at most
  3 nats, to a running total that keeps 70% of itself per word and stays within ±4.5. That total is
  the log-odds the text is French. Both engines answer, each answer gains the log of its language's
  share, and a word both offer counts once with both chances added. The total reads the dictionaries
  only, never what was learned, so a word does not vouch for itself.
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

French:

    node tools/build-data-fr.mjs <sources-dir>

| File | From | Licence |
| --- | --- | --- |
| `large_fr.msgpack.gz` | `wordfreq` 3.1.1 (PyPI), `wordfreq/data/` in the wheel | code Apache-2.0, data CC BY-SA 4.0 |
| `fra_sentences.tsv` | Tatoeba, `exports/per_language/fra/fra_sentences.tsv.bz2`, export of 2026-12-19 | CC BY 2.0 FR |
| `sentence-collector.txt`, `wiki-1.fr.txt`, `wiki-2.fr.txt` | Common Voice, `server/data/fr` at commit `3acf94e` | CC0 1.0 |
| `node_modules/dictionary-fr` | npm 3.0.0, Hunspell French by Grammalecte | MPL-2.0 |
| `node_modules/nspell`, `node_modules/is-buffer` | npm 2.1.5 and 2.0.5, build only | MIT |

The French build also reads `site/data/en.json`, so rebuild French after changing English.

## Known limits

- The swipe benchmarks use machine-made gestures. They say the decoder works, not how well it works
  under a real thumb.
- A few French elisions still lose to a plain word without context: m'a → ma, l'a → la, t'es → très.
- The English word pairs come partly from the Cornell Movie-Dialogs Corpus, which is research-use data.
  Replace it before this is more than a personal keyboard.
- EN+FR runs both engines on every key, so a tap costs about twice what it does in one language.
- EN+FR's English benchmark sentences are this repository's own prose and macOS interface text, and
  its mixed sentences are halves of real sentences joined together, not text people wrote that way.
- No emoji key and no key sounds.
