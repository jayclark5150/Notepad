# Writing & export features spec (2.4.0)

Four additions that build on existing code: native (Pandoc-free) export,
YAML front-matter handling, writing stats/goals, and a focus mode.

Checks: add a section to [`regression-checklist.md`](../regression-checklist.md)
per feature before release.

---

## 1. Native HTML / PDF export

Risk tier: **Low**. Read-only; produces a new file, never touches the source.

### Problem

Export already exists (`File ▸ Export`, `exportAsHTML:`…`exportAsLatex:`,
`main.mm:3272`), but every format shells out to Pandoc via
`exportWithExtension:` (`main.mm:3199`). With no Pandoc installed the two most
common formats (HTML, PDF) are unavailable even though the app can already
render print-ready HTML for the Cmd+\\ preview.

### Scope

In scope: a native path for **HTML** and **PDF** that reuses the preview's
`markdownToHTML:` output and the existing `WKWebView`.
Out of scope: Word, ePub, LaTeX (stay on Pandoc — no native equivalent);
`.docx`/`.doc` documents (export disabled in rich-text mode, as today at
`main.mm:1784`).

### Behaviour

- **Export as HTML…** — write a standalone `.html` file: the same HTML
  `markdownToHTML:` produces, wrapped in a full document with the preview CSS
  inlined in a `<style>` block (so the file is self-contained and portable).
  No network references. Images referenced as `assets/…` are rewritten to
  absolute `file://` paths, or optionally inlined as `data:` URIs (decide at
  implementation; absolute paths is the simpler default).
- **Export as PDF…** — render the same standalone HTML in an offscreen
  `WKWebView`, then use `createPDFWithConfiguration:` (macOS 11+) to produce the
  PDF. US Letter, 1-inch margins, print color scheme (always light background
  regardless of app theme).
- Both use an `NSSavePanel` with the correct `allowedContentTypes` and a
  default filename of `<stem>.<ext>`, matching the current Pandoc flow.

### Pandoc coexistence (decided: native default)

Native is the default for HTML/PDF: `exportAsHTML:` / `exportAsPDF:` use the
in-app renderer and no longer require Pandoc. Pandoc is still used for
Word/ePub/LaTeX only, and those items are enabled only when Pandoc is detected.
No "via Pandoc" HTML/PDF variant — the menu stays simple.

### Acceptance criteria

1. With Pandoc **not** installed, `File ▸ Export ▸ Export as HTML…` and
   `Export as PDF…` are enabled and produce valid files for a `.md` document.
2. The exported HTML opens standalone in a browser with correct styling and no
   missing-resource errors; task boxes render (static, not clickable).
3. The exported PDF paginates, uses a light background, and embeds referenced
   images.
4. Export is still disabled for `.docx`/`.doc` (rich-text) documents.
5. Word/ePub/LaTeX behave exactly as today.

---

## 2. YAML front-matter handling

Risk tier: **Low**. Display only in v1; never rewrites the block.

### Scope

In scope: detect a leading YAML front-matter block in `.md` documents and
surface `title`/`tags`; fold it in the WYSIWYM editor; strip it from the
rendered preview.
Out of scope: editing front-matter through UI; TOML (`+++`) front-matter;
non-Markdown formats.

### Behaviour

- A front-matter block is a `---` on line 1, any lines, then a closing `---` or
  `...`. Only recognized at the very top of the file.
- **Preview (`markdownToHTML:`):** the block is parsed out and not rendered as a
  horizontal rule or body text. If `title:` is present, it may be used as the
  preview's document title / `<title>` and the HTML/PDF export filename hint.
- **Editor:** render the block dimmed (secondary label color) so it reads as
  metadata, not prose. Do not hide it — the user still edits raw text.
- **Status bar:** when a block is present, word/char counts **exclude** the
  front-matter (it's metadata, not prose). See §3.
- Malformed YAML (no closing fence, or not at line 1) is treated as ordinary
  Markdown — `---` on line 1 followed by text is still a valid thematic break
  per CommonMark, so only treat it as front-matter when a closing fence exists.

### Acceptance criteria

1. A file beginning with a valid `---`…`---` block renders in preview with no
   stray rule and no metadata text in the body.
2. `title:` drives the preview/export title when present.
3. The block appears dimmed in the editor and remains fully editable.
4. A lone `---` with no closing fence renders as a normal horizontal rule
   (no false positive).
5. Word/char counts ignore the front-matter block.

---

## 3. Writing stats & goals

Risk tier: **Low**. Status bar + preferences only.

### Scope

Extend `updateStatusBar` (`main.mm:3125`) and add preferences. No new windows.

### Behaviour

- **Reading time** — add to the status bar: `~N min read` at 200 wpm, derived
  from the existing word count. Hidden for `.docx`/`.doc` (optional).
- **Word goal** — an optional target set in Preferences (0 = off, persisted via
  `NSUserDefaults`, new key `kWordGoalKey`). When set, the status bar shows
  `Words: 420 / 1000 (42%)`. When the goal is met, show a subtle ✓.
- **Selection count** — when text is selected, the status bar shows the selected
  word/char count instead of (or alongside) the document total, matching common
  editor behavior.
- Counts exclude any YAML front-matter (see §2).

### Acceptance criteria

1. Status bar shows reading time that tracks the word count.
2. Setting a word goal in Preferences shows `current / goal (percent)`; 0
   disables it; the value persists across launches.
3. Selecting text shows the selection's word/char count.
4. Removing the goal reverts the status bar to the plain count.

---

## 4. Focus mode

Risk tier: **Low**. Visual only; never changes document text.

### Scope

A sibling to Typewriter mode (`toggleTypewriterMode`, `scrollCursorToCenter`,
the `textDidChange:` hooks at `main.mm:1428`/`:1444`). Editor only; does not
affect the preview, `.docx`, or `.doc`.

### Behaviour

- **View ▸ Focus Mode** (proposed Cmd+Shift+F; confirm no conflict with the
  current Find bindings) and a Preferences toggle. Persist via `NSUserDefaults`
  (`kFocusModeKey`).
- When on, everything except the **current paragraph** (the block containing the
  insertion point) is dimmed to a low-contrast color. The current paragraph
  stays at full contrast.
- Implemented with `NSLayoutManager` temporary attributes
  (`setTemporaryAttributes:forCharacterRange:`) so document text/attributes are
  untouched and undo is unaffected.
- Recompute the focused range on selection change and on edit; debounce so
  typing stays smooth.
- Composes with Typewriter mode (both can be on). Turning Focus Mode off clears
  all temporary attributes.

### Acceptance criteria

1. Toggling Focus Mode dims all but the current paragraph; the setting persists.
2. Moving the caret / selection re-focuses the new paragraph.
3. Typing stays responsive (no visible lag) in a multi-thousand-word document.
4. Document text and attributes are unchanged (save produces an identical file);
   undo/redo unaffected.
5. Works alongside Typewriter mode and is a no-op in `.docx`/`.doc`.

---

## Residual risks / notes

- Native HTML/PDF uses the in-app Markdown renderer, which supports a subset of
  what Pandoc does; complex documents may differ from the Pandoc output. This is
  acceptable for the common case and is why Pandoc stays for the other formats.
- `createPDFWithConfiguration:` is async and requires the offscreen web view to
  finish loading first (`didFinishNavigation:`); keep a strong reference until
  the PDF callback fires.
- Not compiled or run on macOS by Claude — verify on device against
  `regression-checklist.md`.
</content>
</invoke>
