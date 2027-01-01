# RubykNotte

**Disclaimer: this app is vibe-coded. Expect rough edges.**

A lightweight Markdown note editor written in pure Ruby + Tk.

**Current release: v0.6**

See [CHANGELOG.md](CHANGELOG.md) for full history.

## Goals

- Fast startup
- Low memory usage
- Comfortable writing
- Calm, comfortable screen
- Reliable, and easy to move through
- Pure Ruby
- Pure Tk
- No Electron
- Large document support (still aspirational)

## Requirements

- Ruby with the `tk` extension available
- Tk / ttk (Tile) installed on the system

## Run

```bash
ruby tknote.rb
```

## Features (v0.6)

### Core
- **Markdown highlighting** — H1–H6, bold (`**...**`), italic (`*...*`), bold+italic (`***...***`), inline code (`` `...` ``), strikethrough (`~~...~~`), blockquotes (`>`), horizontal rules (`---`, `***`, `___`)
- **Find / Replace** — forward and backward search, replace current, replace all; optional regex and match-case. A selection limits the search to that range. The dialog shows "n of m"
- **Themes** — Sepia, Dark, and neutral Light with centralized colors and widget styling
- **Settings** — one window for theme, font family, document font size, interface size, line spacing, and padding. Noto Sans is the default family. Interface size does not change the note or its zoom. A change applies immediately and is saved
- **Header navigation** — popup list of H1–H6 headings; click or Enter to jump. Typing jumps to the first heading with that prefix, including a letter Tk names instead of printing (`ecircumflexacute` as well as `abreve`)
- **Status bar** — word count, character count, estimated reading time, current heading, filename, Edit / Read-Only mode

### Editing
- Bold / Italic via toolbar or `Ctrl+B` / `Ctrl+I`
- H1–H6 insertion via toolbar (grouped)
- List continuation for `-`, `*`, `+`, and numbered lists on Enter
- Horizontal-rule shortcut: type `***` (auto-close scaffolds `***|***`) then Enter
- Auto-pairing for `*`, `` ` ``, `[]`, `()` (`*` / `` ` `` always scaffold so `**` / `***` / ``` work)
- Arrow-key skip over Markdown delimiters
- Move line up/down (`Ctrl+Up` / `Ctrl+Down`), duplicate line (`Ctrl+Shift+D`)
- Zoom (`Ctrl++` / `Ctrl+-` / `Ctrl+0`), line spacing, and text padding (persisted)
- Read-only toggle (shows pressed state)
- Undo / Redo on the toolbar
- Go to line (`Ctrl+G`)
- New / Open / Save / **Save As** / Quit with unsaved-changes prompts on New, Open, Recovery, and Quit
- Window title shows `filename — RubykNotte` (with `*` when dirty)
- Improved undo boundaries via `edit_separator` around formatting actions
- Paste is one undo step. Undo back to the last New, Open, or Save clears the dirty star and that file's recovery
- A moved selection stays on the moved lines. Duplicating the empty line at the end of the file adds one blank line

### Reliability
- Emergency crash recovery backups under `~/.markdown_editor_backups/`
- Atomic backup writes; latest `recovery.md` plus one previous `recovery.md.bak`
- Startup asks to restore a non-empty recovery. New and Open do not rotate it
- Recovery remembers the source file (`recovery.json`) so Save can write it back
- A successful save clears the current recovery. Undo back to the saved text does the same when that recovery belongs to the open file. A second window does not overwrite it
- A failed crash-recovery write shows "Recovery not written" in the status bar. It is not a dialog
- File → Delete Recovery Backup… removes the current recovery and the previous copy, and refuses while this window or another live window holds the lock
- Theme, zoom, line spacing, and padding stored in `~/.markdown_editor_backups/settings.json`
- **Open Recovery Backup…** shows Latest and Previous (name, time, size, first line) and does not rotate the chosen file
- Crash handler attempts an emergency save before exit

### Testing & CI
- GitHub Actions CI (Ruby syntax check + Minitest regression suite)
- Tests load application classes without starting the GUI

### Documentation
- Architecture, event flow, parser, TkText, testing guide, and limitations under `doc/`

### Not implemented yet
- Multi-tab editing (notebook removed from single-file chrome; can return later)
- Fenced code blocks, links, images, tables, task lists
- Periodic named autosave and long-term version history (recovery backups only)
- Settings page, per-format Markdown styles, and numeric spacing fields (spacing and padding are still View menu steps)
- Sidebar, focus mode, fullscreen, font family, typewriter scrolling

## Known issues

- Paste as one undo step is covered by the headless suite. A real Tk window has not confirmed one Ctrl+Z yet
- A heading prefix for `ế` (`ecircumflexacute`) or `ă` is covered without a window. A real Tk window has not confirmed the input method yet
- The settings page is covered without a window. A real Tk window has not confirmed that it opens yet
- Nested mixed emphasis inside other spans is still limited by the line-based parser
- Full GUI behavior still needs manual testing beyond CI

## License

See [LICENSE](LICENSE).
