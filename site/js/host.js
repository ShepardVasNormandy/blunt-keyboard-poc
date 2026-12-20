// Stand-in for the text field when the keyboard runs inside the iOS keyboard extension.
//
// There, the text belongs to another app. The extension can only see a slice of the text around
// the caret, insert at the caret, and delete backwards. HostDoc offers the small part of the
// <textarea> interface that app.js uses, keeps its own copy of the text before the caret so
// typing never waits for the host, and turns edits into messages for the Swift side:
//
//   { type: 'edit', seq, del: <characters to delete backwards>, ins: <text to insert> }
//   { type: 'move', seq, by: <characters> }
//
// Swift answers with sync({ ack, before, after, selected }) whenever the host's text or caret
// changes. `ack` is the last seq it applied, so an answer that predates our latest edit is ignored.

const segmenter = typeof Intl !== 'undefined' && Intl.Segmenter ? new Intl.Segmenter(undefined, { granularity: 'grapheme' }) : null;
// deleteBackward() removes one user-visible character, which can be several UTF-16 units.
function characters(s) {
  if (!s) return 0;
  if (!segmenter) return Array.from(s).length;
  let n = 0;
  for (const _ of segmenter.segment(s)) n++; // eslint-disable-line no-unused-vars
  return n;
}

export class HostDoc {
  constructor(post) {
    this.post = post;
    this.before = '';
    this.sel = '';
    this.after = '';
    this.seq = 0;
    this.lastEditAt = 0;
    this.retried = false;
    this.scrollTop = 0;
    this.scrollHeight = 0;
  }

  get value() { return this.before + this.sel + this.after; }
  get selectionStart() { return this.before.length; }
  get selectionEnd() { return this.before.length + this.sel.length; }
  set selectionStart(_) { /* the caret moves through move() */ }
  set selectionEnd(_) { /* the caret moves through move() */ }
  focus() {}
  addEventListener() {}

  // Same contract as textarea.setRangeText(text, start, end, 'end'), for the edits a keyboard can make:
  // replace the selection, or replace text that ends at the caret.
  setRangeText(text, start, end) {
    const s = this.selectionStart, e = this.selectionEnd;
    let del = 0;
    if (start === s && end === e) {
      if (this.sel && !text) del = 1; // one delete removes a selection
    } else if (!this.sel && end === s && start < end) {
      del = characters(this.before.slice(start));
    } else return;
    this.before = this.before.slice(0, start) + text;
    this.sel = '';
    this.lastEditAt = performance.now();
    this.post({ type: 'edit', seq: ++this.seq, del, ins: text });
  }

  move(steps) {
    this.post({ type: 'move', seq: ++this.seq, by: steps });
  }

  // Returns 'stale' (ignore), 'same', 'external' (something else changed the text: drop any
  // undo state), or a number (the host showed more text than we knew: shift saved positions by it).
  sync(p) {
    if ((p.ack | 0) < this.seq) return 'stale';
    const c = p.before || '';
    const local = this.before;
    let result = 'same';
    if (c === local) {
      // in step
    } else if (local.endsWith(c) && (c !== '' || local.endsWith('\n'))) {
      // the host only reports the tail of the text: nothing to do
    } else if (local !== '' && c.endsWith(local)) {
      result = c.length - local.length;
      this.before = c;
    } else {
      // A mismatch right after our own edit is usually the host lagging behind. Ask once more.
      if (performance.now() - this.lastEditAt < 250 && !this.retried) {
        this.retried = true;
        setTimeout(() => this.post({ type: 'pull' }), 260);
        return 'stale';
      }
      this.before = c;
      result = 'external';
    }
    this.retried = false;
    this.after = p.after || '';
    this.sel = p.selected || '';
    return result;
  }
}
