# Handoff

Written 2026-12-20 at the end of a cloud session, for a session running on the owner's Mac.

## Goal

Turn the web prototype into a real keyboard the owner can install on their own iPhone.
They have a Mac with Xcode. A free Apple ID is enough for a personal build (it expires after 7 days).

## What exists and works

A web keyboard in `site/`, tested in headless Chromium only. It has never run on iOS.

- Tap typing, swipe typing, next-word prediction, careful autocorrect with one-delete undo.
- An editable memory (learned words, word pairs, blocked words, shortcuts) and visual options.
- Engine checks pass (`npm test`). Browser checks pass (`npm run test:browser`).
- Synthetic swipes, no sentence context: about 86% right first time, 95% in the top three.
  Machine-made gestures, so this shows the decoder works, not how it feels under a thumb.

The owner tried the web version on their phone and said it "looks great so far". No detailed
feedback on swipe accuracy or corrections yet.

It is also published as a private Claude artifact, from an earlier state of `site/` that does
not include the changes described next.

## What is half done

Groundwork for running the page inside an iOS keyboard extension, added without the owner
asking for it. Keep it or remove it depending on the decision below.

- `site/js/host.js`: `HostDoc`, a stand-in for the `<textarea>`. It keeps a local copy of the
  text before the caret and turns edits into messages (`edit`, `move`) for a Swift side.
- `site/js/app.js`: a `native` path, switched on when `window.webkit.messageHandlers.blunt`
  exists. Storage goes through messages (`save`) and `window.BLUNT_BOOT.store`. `startHost()`
  defines `window.bluntHost.sync(...)`, reports the page height, and sends `ready`.
- `site/js/keyboard.js`: optional globe key and a host-supplied return-key label.
- `site/css/app.css`: `.ios-host` rules (no header, no text area, panels replace the keys).
- `site/index.html`: forms that need typing are marked `needs-typing` and hidden in that mode.

The web version still passes its tests with these changes. The native path itself has never
been exercised: there is no mock host test and no Swift code.

Messages the page sends to Swift: `edit {seq, del, ins}`, `move {seq, by}`, `save {key, value}`,
`height {value}`, `globe`, `pull`, `ready`.
Swift is expected to call `bluntHost.sync({ack, before, after, selected, traits})`, where
`traits` is `{autocap, autocorrect, kind, returnKey, needsGlobe}`.

## Open decision: how to build the iOS keyboard

The owner has not chosen. Ask before building.

1. **Web view inside the extension.** A small Swift layer hosts `site/` in a `WKWebView`, serves
   the files through a custom URL scheme, and maps the messages above onto `textDocumentProxy`.
   Little new code and the tested engine is reused as is. Unknown: whether a web view renders
   in a keyboard extension without "Allow Full Access", and how fast it starts.
2. **Native Swift.** Port `engine.js` and `memory.js` to Swift and draw the keys in UIKit.
   The proper end state and no web-view doubts, but a full rewrite. `tools/eval.mjs` lists the
   behaviour the port has to reproduce.

A third route, `engine.js` in JavaScriptCore with native keys, risks the extension's memory
limit: the language pack is 2.1 MB of JSON before parsing.

## Known gaps

- English only. AZERTY exists as a layout; there is no French dictionary.
- No emoji key, no haptics, no key sounds.
- Memory is stored per browser (or per extension), with JSON copy and paste to move it.
- The Cornell Movie-Dialogs Corpus used for the word pairs is research-use data. Replace it
  before this is more than a personal prototype.
- Sources for the language pack are not in the repo. `README.md` says where they come from.

## Suggested first steps

1. Run `npm test` and `npm run test:browser` to confirm the starting point.
2. Ask the owner which route to take.
3. For either route, get an empty keyboard extension building and installed on the phone
   first, then add the keyboard to it.
