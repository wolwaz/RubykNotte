# Known Limitations

## Markdown Parsing

- **No fenced code blocks** — ` ``` ` fences and 4-space indented code are not treated as code. Content inside them is parsed as normal Markdown. Inline `` `code` `` *is* highlighted.
- **No link styling** — `[text](url)` is not highlighted; the `[]` and `()` are auto-paired but the text is plain.
- **No image syntax** — `![alt](url)` is not recognized.
- **No setext headers** — `===` and `---` underlines are not detected; only ATX (`#`) headers work. A lone `---` / `***` / `___` line is a horizontal rule, not a setext underline.
- **No multi-line bold/italic** — `**bold\nbold**` will not highlight across the newline because parsing is line-local.
- **Nested mixed emphasis** — `***bold+italic***` is supported. Nested mixes such as `**bold *italic* bold**` still depend on overlapping line-local regexes.
- **Blockquotes are single-line** — `>` lines are styled, but nested `>>` is not given extra depth and continuation without `>` is plain.

## Editor Behavior

- **Single tab only** — The notebook has one tab. Multiple files cannot be open simultaneously.
- **No multi-file auto-save** — One window keeps a single crash recovery (`recovery.md`, plus one previous `.bak`) and a `recovery.json` sidecar with the source path. New and Open do not rotate it. A second window does not write recovery while the first is running. There is no version history. File → Delete Recovery Backup… refuses while this window holds the lock, so the normal one-window session cannot delete those files from the menu. A failed background backup is a status-bar note (`Recovery not written`), not a dialog.
- **No file watching** — If the file changes on disk while open in the editor, no reload prompt is shown.
- **Undo granularity** — `autoseparators false` is used. Paste is one undo group. Format, replace, and line move each sit between one pair of separators. Consecutive character inserts may still be one step per keystroke. The headless suite covers the paste group; a real Tk window has not confirmed that one Ctrl+Z removes a whole paste.
- **No drag-and-drop** — Files cannot be dropped onto the window to open them.
- **Word wrap is hardcoded** — `wrap 'word'`; no option for no-wrap or char-wrap.

## Auto-Close Pairing

- **Marks are content-anchored (Tk default), not boundary-anchored** — If you cut text containing an auto-close mark and paste it elsewhere, the mark may not travel correctly. `reset_auto_close_tracking` is only called on new_file, open_file, and recovery restore.
- **No auto-close for `"` or `'`** — Only `*`, `` ` ``, `[]`, `()` are paired.
- **`*` and `` ` `` always scaffold** — Typing `*` always inserts a matching closer (so `**`, `***`, and ``` can be built). There is no “type closer to skip” path for those two characters; use Right-arrow skip instead. `[` / `(` still skip a tracked closer.
- **Max 10 tracked marks** — To prevent memory bloat, `@auto_close_marks` is capped at 10. Typing an 11th `[`/`(` pair silently unsets the oldest mark.

## Find & Replace

- **Replace All re-parses entire document** — On very large files, this causes a visible freeze. No chunked/batched replacement.
- **Find in a selection does not follow a later selection** — The range is the selection that was active when the dialog opened. The dialog is modal, so the selection cannot be changed until it closes.
- **Match count is "n of m"** — It counts matches in that range. It does not list them.
- **Regex uses Ruby Regexp** — Lookbehind/lookahead limitations of Ruby's regex engine apply. No PCRE-specific features.
- **No incremental search** — Find does not update as you type; you must press Return or click "Find Next".

## Header Navigation

- **Header popup is a TkListbox** — Typing jumps to the first heading with that prefix, using the typed character rather than the Tk keysym name, including a compound name such as `ecircumflexacute`. There is no fuzzy search and no second search field. A pause of about a second starts a new prefix. A long list still has to be scrolled if the prefix is empty. A real window has not confirmed every input method.
- **Popup closes on any outside click** — There is no "pin" option.
- **Header text truncated** if length exceeds 30 chars; result is 28 chars + "..." in the button label. Full text shows in the popup.

## Themes

- **Three themes, no per-format styles yet** — Sepia, Dark, and neutral Light. Heading, bold, italic, code, quote, strike, and horizontal-rule styles are still fixed by the theme. The note's font family is chosen on the settings page. Noto Sans is the default. If that family is not installed, Tk falls back silently to a default which may look different. Inline code uses Courier.
- **Settings file is JSON** — Theme, font family, zoom, spacing, and padding are stored in `~/.markdown_editor_backups/settings.json`. A corrupt file is ignored and defaults are used. Unknown theme names fall back to Sepia. A blank font family falls back to Noto Sans. The settings page is not required for startup.

## Platform

- **Tk required** — The tk Ruby gem must be installed. Not bundled with default Ruby since 2.x.
- **Emacs bindings disabled globally** — Ctrl-B, Ctrl-I, Ctrl-K, Ctrl-F, Ctrl-G, Ctrl-S, Ctrl-O, Ctrl-N, Ctrl-Q, and Ctrl-D are killed on all Text widgets. Ctrl-D was deleting a character when Ctrl+Shift+D did not match. Ctrl-H is still Tk's backspace. Ctrl-Up and Ctrl-Down are also killed on the Text class so they cannot fight line move.
- **No high-DPI awareness** — On Retina/4K displays, the editor may appear small. Use Ctrl+Plus to zoom.
- **No clipboard integration beyond Tk default** — No "Copy as HTML" or "Paste from Markdown" features.

## Performance

- **parse_entire_document is O(n)** — On a 10,000-line file, opening will cause a noticeable pause (~1–2 seconds). Theme switch reconfigures tags without a full re-parse.
- **Debounce is 300ms fixed** — Not configurable. Fast typists on slow machines may see lag.
- **Status bar updates on the debounced parse path** — Word counting scans the entire document. On very large files, this adds overhead after typing pauses.

## Missing Features (Not Bugs)

- No table syntax support
- No task list (`- [ ]`) support
- No footnote support
- No export to HTML/PDF
- No split view (editor + preview)
- No word count goal / progress bar
- No multi-file session restoration
- No diff/version history
