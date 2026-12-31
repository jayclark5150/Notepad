# Changelog

## [2.6.0] - 2026-12-31
- **HTML documents** — `.html` / `.htm` files open as editable source and render as a live page in the preview (Cmd+\\). Relative images, stylesheets and links resolve against the document's folder. The status bar shows an `[HTML]` badge, and Save / Save As keep the format
- **Embedded HTML in Markdown** — a line that opens with an HTML formatting tag (e.g. `<div align="center">…</div>`) now begins a raw-HTML block that renders in the preview instead of being escaped to text, running to the next blank line. This restores GitHub-style use of inline HTML for layout (centered headers, line breaks, tables, etc.)
- **Security**: embedded HTML is sanitised before rendering, preserving the 2.3.4 hardening. Only an allow-list of formatting tags is kept; `<script>`, `<style>`, `<iframe>`, `<object>` and similar elements are removed with their contents, `on*` event handlers are stripped, and `javascript:` / `vbscript:` URLs are neutralised. A line opening with a non-formatting tag such as `<script>` is still escaped as plain text

## [2.5.0] - 2026-12-12
- **Multiple document windows**: New (Cmd+N), New Window (Cmd+Shift+N), Open (Cmd+O), and Open Recent now each open in their own window instead of replacing the current document. Every window has its own file, edit/preview state, find panel, and unsaved-changes handling; Cmd+W closes just that window (prompting if it has unsaved changes), and Quit prompts for each window that still has changes. Internally the single app delegate was split into a slim `AppDelegate` that owns the global menu and the set of open windows, and an `EditorWindowController` per document; menu commands route to the focused window through the responder chain.

## [2.4.0] - 2026-12-12
- **Fix (readability)**: a custom text color (Format > Text Color…) was applied in both light and dark mode, so a near-black color chosen in light mode made editor text invisible on the black dark-mode background (and a near-white color would vanish in light mode). The custom color is now kept only while it stays legible against the current background; otherwise the editor falls back to the appearance default (white in dark, black in light)
- **Export: native HTML and PDF** — "Export as HTML…" and "Export as PDF…" no longer require Pandoc. They render the Markdown with the built-in preview engine: HTML is written as a self-contained, light-theme document; PDF is captured from the rendered page (US Letter width) via WebKit's headless `createPDF` API. Word, ePub and LaTeX still use Pandoc and are enabled only when it is installed
- **YAML front matter** — a leading `---`…`---` (or `…`) block in a `.md` file is treated as metadata: it is dimmed in the editor, omitted from the rendered preview, excluded from word/character counts, and its `title:` is used for the preview/export title. A lone `---` with no closing fence stays a horizontal rule
- **Writing stats & goals** — the status bar now shows estimated reading time (200 wpm) and, while text is selected, the selection's word/character count. Set an optional word goal in Preferences to see `Words: 420 / 1000 (42%)` with a ✓ when reached (0 turns it off)
- **Focus Mode** (View ▸ Focus Mode, Cmd+Shift+F) — dims everything except the paragraph you are editing. Composes with Typewriter Mode; display-only, so it never changes the document

## [2.3.4] - 2026-12-07
- **Security**: the Markdown preview rejected `javascript:`/`vbscript:` links with a prefix check, but WebKit strips control characters from inside a scheme at navigation time, so a link like `java<tab>script:…` slipped through and could run script. URL handling is now a strict allowlist (`http`, `https`, `mailto`, plus relative paths and in-page anchors); everything else is neutralised
- **Security**: the preview now has a navigation delegate — web links open in your default browser instead of hijacking the preview pane, and any other navigation is blocked
- **Fix**: Replace All is now a single undoable edit (it previously changed the text without registering undo)

## [2.3.3] - 2026-11-13
- **Fix**: hidden Markdown markers no longer leave gaps. `**`, `*`, `~~`, backticks, `## `, `> ` and a link's `[` `](url)` were painted invisible but kept their full width, so `**brown**` showed as "  brown  ". Hidden markers now take almost no space and reappear at full size when the cursor enters them

## [2.3.2] - 2026-11-13
- **Fix (data loss)**: a Word document without its `.docx` extension opened as plain text full of zip bytes, and saving would have destroyed it. Notepad now checks a file's contents: Word files open as Word whatever their name, and other binary files (images, archives) are refused instead of being decoded as text
- **Fix**: Bold, Italic, Underline and Strikethrough (toolbar buttons, Format menu, Cmd+B / Cmd+I / Cmd+U) did nothing and were always greyed out: their actions had no handler on macOS. In Word documents they now toggle real formatting on the selection (or for the next typed text), with undo; in Markdown files Bold, Italic and Strikethrough add or remove `**`, `*` and `~~` around the selection (Underline is unavailable, as Markdown has none)
- **Build**: fix the two compiler warnings: the toolbar Heading Style popup now gets its 130 pt width from Auto Layout instead of the `NSToolbarItem` `minSize`/`maxSize` properties deprecated in macOS 12

## [2.3.1] - 2026-11-13
- **Build**: each build embeds the SHA-256 of `main.mm`; `make` refuses to sign, and the release check refuses to publish, an app binary that was not compiled from the current source (a stale binary with a new `Info.plist` was uploaded as 2.3.0)
- **Release check**: refuses to release unless the build folder is a clean git checkout at the release tag (catches an old `main.mm` restored by iCloud sync)
- Docs: build releases from a clone outside iCloud-synced folders

## [2.3.0] - 2026-11-13
- **Preview: clickable task lists**: tick or clear `- [ ]` / `- [x]` boxes in the preview; the Markdown is updated, the document is marked edited, and the change can be undone from the editor
- **Preview: copy icon** on code blocks replaces the "Copy" text button and shows a checkmark when copied
- **Preview: standalone code spans** (a paragraph that is only `` `code` ``, even across several lines) render as a code block with the copy icon, keeping line breaks
- **Preview: extended Markdown**: emoji shortcodes (`:joy:`), `==highlight==`, subscript `H~2~O`, superscript `X^2^`
- Task lists also accept `* [ ]` and `+ [ ]`
- Preview keeps its scroll position when it re-renders
- **Fix**: underscores, tildes or carets inside link and image URLs are no longer turned into formatting

## [2.2.2] - 2026-11-11
- **Fix (data loss)**: dragging a file onto the window now honors the unsaved-changes prompt instead of silently replacing your document
- **Fix**: Pandoc export now reflects your current edits — unsaved changes are saved first rather than exporting the last-saved version on disk
- **Security**: hardened the Markdown preview against HTML/script injection — quotes are now escaped and link/image URLs with `javascript:`, `vbscript:`, `data:`, or `file:` schemes are rejected
- **Perf**: live Markdown formatting is debounced, so fast typing in large documents no longer reformats the whole document on every keystroke
- **Encoding**: plain-text files now use automatic encoding detection (BOM/UTF-16) before falling back to UTF-8 and Latin-1
- Internal cleanup: removed dead conversion code and an unused export parameter

## [2.2.1] - 2026-11-08
- Fix code text in editor showing as gray — code content now uses body text color (pure black/white); monospace font distinguishes it from prose
- Raise syntax marker color from `tertiaryLabelColor` to `secondaryLabelColor` for better visibility against pure white/black backgrounds

## [2.2.0] - 2026-11-08
- **Pandoc export** — File › Export submenu with HTML, PDF, Word (.docx), ePub, and LaTeX; requires `brew install pandoc`
- **Fix**: Markdown preview was showing `#E8E6E3` instead of note content (misaligned format arguments)
- **Gutters**: editor and preview gutters capped at 48 px per side; text fills wide windows instead of leaving large empty margins
- **Colors**: editor and preview now use pure black-on-white (light) and white-on-black (dark)

## [2.1.1] - 2026-10-25
- Fix code text color in preview — inline code and fenced blocks now use the body text color instead of amber/brown, ensuring readability in both light and dark mode

## [2.1.0] - 2026-10-25
- **Image paste in Markdown** — paste a screenshot or image (Cmd+V) into a `.md` file; the image is saved as `assets/image-YYYYMMDD-HHmmss.png` next to the document and a `![](assets/…)` reference is inserted at the cursor; images render in the Markdown preview
- Remove app sandbox (was blocking asset folder creation next to the document)

## [2.0.1] - 2026-10-25
- Fix link handler ignoring `claimedInline`, causing links inside bold/code to become invisible
- Fix strikethrough not claiming its range, allowing links inside `~~…~~` to be double-processed
- Fix invisible markers carrying bold/italic font metrics, causing cursor navigation artifacts
- Fix `cursorLoc` defaulting to 0 on invalid selection, showing wrong marker state on initial load
- Fix `NSUnderlineStyleAttributeName` not cleared on reset, leaking underline from DOCX to plain-text
- Fix code fence markers becoming fully invisible (now always shown in dim color)
- Fix double formatting pass per keystroke (suppress selection-change reformat after text-change reformat)
- Fix potential re-entry cascade after heading font resize via async dispatch for selection-triggered formatting
- Perf: compile 6 inline regex patterns once via `dispatch_once` instead of on every call

## [2.0.0] - 2026-10-25
- **WYSIWYM live Markdown rendering** — syntax markers hide as you write and reappear when the cursor returns; no mode switch needed
- Headings render at scaled font size in place; `## ` prefix hides when cursor is off-line
- Bold, italic, bold+italic apply immediately as font traits; markers invisible until cursor enters span
- Inline code spans use monospace font in accent color; backticks hidden off-span
- Strikethrough renders with strikethrough attribute; `~~` markers hidden off-span
- Links show only the link text in accent color; full `[text](url)` syntax revealed on cursor entry
- Blockquotes hide `> ` prefix when cursor is off-line
- Code fences hide opening/closing markers off-line; content uses monospace
- Horizontal rules hidden when cursor is off-line
- Rendered HTML preview (Cmd+\\) retained for print-ready output

## [1.4.0] - 2026-10-22
- NSToolbar with Bold/Italic/Underline/Strikethrough, alignment buttons, and Heading Style popup
- Typewriter mode: cursor scrolls to vertical center on each keystroke (Cmd+Shift+T)
- Drag & drop files onto window to open
- Full-screen support (NSWindowCollectionBehaviorFullScreenPrimary)
- File > Open Recent submenu
- File > Print… (Cmd+P)
- Format menu: Strikethrough, Align Left/Center/Right, Show Fonts panel (Cmd+T)
- Edit menu: Check Spelling While Typing toggle (persisted)
- Preferences window (Cmd+,): font family, font size, typewriter, spell check
- Dark mode DOCX color fix

## [1.3.0] - 2026-10-01
- Dark/light theme with dynamic NSColor
- Open and edit .docx files via NSAttributedString + DOCX round-trip
- Open .doc (legacy Word) as read-only plain text
- Single-pane Edit/Preview toggle (Cmd+\); removes split-pane preview
- Centered 720px writing column with 24pt vertical padding
- Syntax highlighting with accent colors
- Status bar shows file format badge [TXT/MD/DOCX/DOC]

## [1.0.6] - 2026-09-01
- Bug fixes and stability improvements

## [1.0.4] - 2026-08-15
- Bug fixes

## [1.0.3] - 2026-08-01
- Initial public release
