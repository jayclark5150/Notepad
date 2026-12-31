# Notepad (macOS)

A document editor for macOS. Open and edit plain text, Markdown, HTML, and Word documents in a distraction-free, centered writing environment with seamless live Markdown rendering.

![macOS](https://img.shields.io/badge/macOS-12.0%2B-blue) ![Architecture](https://img.shields.io/badge/arch-arm64-green) ![Version](https://img.shields.io/badge/version-2.6.0-orange)

## Features

### Document formats
- **Plain Text** (.txt) — full read/write
- **Markdown** (.md) — full read/write with seamless live rendering (WYSIWYM); embedded HTML blocks render in the preview
- **HTML** (.html / .htm) — edit the source; the preview renders the live page
- **Word Document** (.docx) — native rich-text editing; bold, italic, underline, strikethrough, alignment, and heading styles preserved on save
- **Legacy Word** (.doc) — opens as read-only text extraction; use Save As to save as .docx or .txt

### Editor
- **Multiple windows** — New (Cmd+N), New Window (Cmd+Shift+N), Open, and Open Recent each open a separate window; every window keeps its own file, edit/preview state, and find panel. Cmd+W closes just that window (prompting on unsaved changes); Quit prompts per unsaved window
- **Adaptive theme** — adapts automatically to macOS dark / light mode with custom colors
- **Custom text color** — pick your own editor text color (Format > Text Color…), persisted across launches; Format > Reset Text Color restores the theme default
- **Centered writing column** — adjustable column width (300–1200 px, default 720) with auto-centering margins
- **Seamless live Markdown rendering** — syntax markers hide as you write and reappear when the cursor returns; headings render at size, bold and italic apply in place, code spans use monospace — no mode switch needed
- **Image paste** — paste a screenshot or image (Cmd+V) into a `.md` file; saved as `assets/image-YYYYMMDD-HHmmss.png` next to the document with a `![](assets/…)` reference inserted at the cursor; renders in preview
- **Rendered preview** — full HTML preview via Cmd+\\ for a print-ready view
  - Click task-list boxes (`- [ ]` / `- [x]`) to tick them; the Markdown file is updated
  - Code blocks, and paragraphs that are only a `` `code` `` span, have a copy icon (top right)
  - Emoji shortcodes (`:joy:` → 😂, about 500 common GitHub names), `==highlight==`, subscript `H~2~O`, superscript `X^2^`
  - **Embedded HTML** — a block that opens with an HTML formatting tag (e.g. `<div align="center">…</div>`) renders instead of being shown as text. The markup is sanitised first: `<script>`, `<iframe>`, `on*` event handlers and `javascript:` URLs are stripped, so an untrusted file can't run code
  - Opening an `.html` / `.htm` file renders the full page in the preview (relative images, CSS and links resolve against the file's folder)
- **Formatting toolbar** — Bold, Italic, Underline, Strikethrough, alignment buttons, and Heading Style popup (DOCX mode only)
- **Format menu** — Bold / Italic / Underline / Strikethrough, text alignment (Left / Center / Right), Paragraph Style (Normal Text, Heading 1–6), Font family, Size (Bigger / Smaller plus 10–36 pt presets), Line Spacing, and Text Color
- **Typewriter mode** — cursor stays vertically centered as you type (View > Typewriter Mode or Cmd+Shift+T)
- **Focus mode** — dims everything except the paragraph you're editing (View > Focus Mode or Cmd+Shift+F); composes with Typewriter mode and never changes the document
- **Export** — File > Export to HTML, PDF, Word, ePub, or LaTeX. HTML and PDF are native (no external tools): HTML is a self-contained light-theme document, PDF is rendered at US Letter width. Word, ePub, and LaTeX use Pandoc and appear only when it's installed (`brew install pandoc`)
- **YAML front matter** — a leading `---`…`---` block in a `.md` file is dimmed in the editor, hidden from the preview, excluded from word counts, and its `title:` is used for the preview/export title
- **Full-screen support** — native macOS full-screen (green traffic-light button or View > Enter Full Screen)
- **Drag & drop** — drag any supported file onto the window to open it
- **Open Recent** — File > Open Recent submenu with full history
- Line number gutter (toggle with Cmd+Shift+L, off by default)
- Find & Replace with Find Next (⌘G), Find Previous (⌘⇧G), Use Selection for Find (⌘E), Jump to Selection (⌘J)
- Revert to Saved (File menu)
- Paste and Match Style (⌘⇧V)
- Text Transformations — Make Upper Case, Make Lower Case, Capitalize (Edit > Transformations)
- Spelling and Grammar submenu with per-document check, grammar toggle, and auto-correct
- Start Dictation and Emoji & Symbols (Edit menu)
- Font selection: Monospaced, Sans-Serif, Serif (via Preferences or Format > Show Fonts)
- Adjustable font size 8–72 pt (Cmd++ / Cmd+-)
- Adjustable line spacing (Tight / Normal / Relaxed / Double, Format > Line Spacing)
- Spelling & grammar check toggle (Edit menu, persisted across launches)
- Undo/Redo
- Unsaved-changes protection on close/quit/new/open
- UTF-8 with Latin-1 fallback for plain-text files
- Native file open/save dialogs
- Open files from Finder, Dock, or "Open With"
- Window size and position remembered across launches
- Status bar: format badge, word count, character count, estimated reading time, selection count, cursor line/column; optional word goal with progress

### Preferences (Cmd+,)
- Font family (Monospaced / Sans-Serif / Serif)
- Font size (8–72 pt)
- Typewriter mode toggle
- Spelling & grammar toggle
- Column width (300–1200 px slider)
- Focus mode toggle
- Word goal (0 = off)
- All settings persisted via NSUserDefaults

## Keyboard Shortcuts

| Action | Shortcut |
|---|---|
| New | Cmd+N |
| New Window | Cmd+Shift+N |
| Open | Cmd+O |
| Close | Cmd+W |
| Save | Cmd+S |
| Save As | Cmd+Shift+S |
| Print | Cmd+P |
| Minimize | Cmd+M |
| Enter Full Screen | Ctrl+Cmd+F |
| Hide Notepad | Cmd+H |
| Hide Others | Cmd+Option+H |
| Toggle Edit / Preview | Cmd+\\ |
| Preferences | Cmd+, |
| Paste and Match Style | Cmd+Shift+V |
| Find… | Cmd+F |
| Find Next | Cmd+G |
| Find Previous | Cmd+Shift+G |
| Use Selection for Find | Cmd+E |
| Jump to Selection | Cmd+J |
| Show Spelling and Grammar | Cmd+: |
| Check Document Now | Cmd+; |
| Emoji & Symbols | Ctrl+Cmd+Space |
| Show Fonts panel | Cmd+T |
| Show/Hide Toolbar | Cmd+Option+T |
| Bold | Cmd+B |
| Italic | Cmd+I |
| Underline | Cmd+U |
| Toggle line numbers | Cmd+Shift+L |
| Typewriter mode | Cmd+Shift+T |
| Focus mode | Cmd+Shift+F |
| Font bigger / smaller | Cmd++ / Cmd+- |
| Preview bigger / smaller | Cmd+Option+= / Cmd+Option+- |
| Preview actual size | Cmd+Option+0 |

### Markdown in the preview

| Write | Preview shows |
|---|---|
| `- [ ] task` / `- [x] done` | A checkbox you can click; the file is updated |
| `:joy:`, `:+1:`, `:tada:` | 😂 👍 🎉 (about 500 common GitHub names) |
| `==highlight==` | Highlighted text |
| `H~2~O` | Subscript |
| `X^2^` | Superscript |
| `~~text~~` | Strikethrough |
| A fenced code block, or a paragraph that is only `` `code` `` | Code block with a copy icon |

## How DOCX editing works

When you open a `.docx` file the app loads it as native rich text using `NSAttributedString` with `NSOfficeOpenXMLTextDocumentType`. You can edit bold, italic, underline, strikethrough, text alignment, and heading font sizes directly. When you save, the rich text is written back to a valid `.docx` file with all formatting preserved.

Complex formatting (tables, images, comments) is preserved on round-trip (the app doesn't alter what it doesn't edit). Dark mode automatically adjusts near-black DOCX text colors so they are readable.

## Install

Open Terminal and run:

```bash
brew install --cask jayclark5150/tap/notepad
```

Because the app is ad-hoc signed, Gatekeeper will block it on first launch. After install, run this once in Terminal:

```bash
xattr -cr /Applications/Notepad.app
```

Then open Notepad normally from `/Applications` or Spotlight.

## Build from source

Requires macOS 12.0+, Apple Silicon (arm64), and Xcode Command Line Tools (`xcode-select --install`).

Generate the app icon first (not stored in the repo):

```bash
./make_icon.sh   # builds Notepad.icns from icon_src.png
```

Then:

```bash
make          # Build Notepad.app
make run      # Build and launch
make install  # Build and copy to /Applications
make dmg      # Build Notepad.dmg (drag-to-Applications installer)
make clean    # Remove build artifacts
```

Building inside an iCloud-synced folder (Desktop or Documents) works: the
Makefile signs a copy in a temporary folder, because iCloud keeps re-adding
Finder attributes that `codesign` rejects.

To switch from the Homebrew install to your own build:

```bash
brew uninstall --cask --force notepad
make install
```

By default the app is ad-hoc signed (runs only on the build machine). For a distributable build:

```bash
make dmg SIGN_ID="Developer ID Application: Your Name (TEAMID)"
```

See `buildme.md` for notarization steps.

## Security

- Hardened Runtime enabled
- Code signed at build time
- Large file warning (100 MB+)
- POSIX permission preservation on save

## License

MIT — see [LICENSE](LICENSE).
